import AVFoundation
import Flutter
import Foundation
import Speech

/// Streams mono 16-bit little-endian PCM audio on iOS using the voice-chat
/// audio route so Gemini Live playback shares hardware echo cancellation with
/// microphone capture without interrupting active recording on barge-in.
final class AppVoicePcmPlayer {
  private let queue = DispatchQueue(label: "folks.app_voice.pcm")
  private let generationLock = NSLock()
  private var playbackGeneration: Int = 0

  private var engine: AVAudioEngine?
  private var playerNode: AVAudioPlayerNode?
  private var audioFormat: AVAudioFormat?

  private func nextGeneration() -> Int {
    generationLock.lock()
    defer { generationLock.unlock() }
    playbackGeneration += 1
    return playbackGeneration
  }

  private func currentGeneration() -> Int {
    generationLock.lock()
    defer { generationLock.unlock() }
    return playbackGeneration
  }

  func start(sampleRate: Int, speakerphone: Bool) {
    let generation = nextGeneration()
    queue.async { [weak self] in
      guard let self = self, generation == self.currentGeneration() else { return }
      self.teardownEngine()
      self.configureAudioSession(speakerphone: speakerphone)

      guard let format = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: Double(sampleRate),
        channels: 1,
        interleaved: false
      ) else {
        return
      }

      let newEngine = AVAudioEngine()
      let newPlayer = AVAudioPlayerNode()
      newEngine.attach(newPlayer)
      newEngine.connect(newPlayer, to: newEngine.mainMixerNode, format: format)
      newEngine.prepare()

      do {
        try newEngine.start()
      } catch {
        newEngine.stop()
        return
      }

      guard generation == self.currentGeneration() else {
        newPlayer.stop()
        newEngine.stop()
        return
      }

      newPlayer.play()
      self.engine = newEngine
      self.playerNode = newPlayer
      self.audioFormat = format
    }
  }

  func write(data: Data) {
    guard data.count >= 2 else { return }
    let generation = currentGeneration()
    queue.async { [weak self] in
      guard let self = self,
            generation == self.currentGeneration(),
            let engine = self.engine,
            let playerNode = self.playerNode,
            let format = self.audioFormat else {
        return
      }

      let frameCount = data.count / 2
      guard frameCount > 0,
            let buffer = AVAudioPCMBuffer(
              pcmFormat: format,
              frameCapacity: AVAudioFrameCount(frameCount)
            ),
            let floatChannel = buffer.floatChannelData?[0] else {
        return
      }

      buffer.frameLength = AVAudioFrameCount(frameCount)
      data.withUnsafeBytes { rawBuffer in
        let bytes = rawBuffer.bindMemory(to: UInt8.self)
        for index in 0..<frameCount {
          let offset = index * 2
          let raw = UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
          let sample = Int16(bitPattern: raw)
          floatChannel[index] = Float(sample) / 32768.0
        }
      }

      if !engine.isRunning {
        do {
          try engine.start()
        } catch {
          return
        }
      }
      if !playerNode.isPlaying {
        playerNode.play()
      }
      playerNode.scheduleBuffer(buffer, completionHandler: nil)
    }
  }

  func finish() {
    let generation = currentGeneration()
    queue.async { [weak self] in
      guard let self = self, generation == self.currentGeneration() else { return }
      self.teardownEngine()
    }
  }

  func stop() {
    _ = nextGeneration()
    queue.async { [weak self] in
      self?.teardownEngine()
    }
  }

  private func teardownEngine() {
    if let player = playerNode {
      player.stop()
    }
    if let eng = engine {
      eng.stop()
      eng.reset()
    }
    playerNode = nil
    engine = nil
    audioFormat = nil
  }

  private func configureAudioSession(speakerphone: Bool) {
    let session = AVAudioSession.sharedInstance()
    let options: AVAudioSession.CategoryOptions = speakerphone
      ? [.defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP]
      : [.allowBluetooth]
    do {
      try session.setCategory(.playAndRecord, mode: .voiceChat, options: options)
      try session.setActive(true)
      let hasExternalOutput = session.currentRoute.outputs.contains { port in
        switch port.portType {
        case .bluetoothHFP, .bluetoothA2DP, .bluetoothLE, .headphones, .headsetMic, .usbAudio, .carAudio, .airPlay:
          return true
        default:
          return false
        }
      }
      if !hasExternalOutput {
        try session.overrideOutputAudioPort(speakerphone ? .speaker : .none)
      }
    } catch {
      // Keep running even if the audio session is temporarily owned by recording.
    }
  }
}

/// Offline status TTS and on-device speech recognition for iOS, matching
/// Android's `VoiceStatusAudio.kt` contract on `folks/app_voice_status`.
final class AppVoiceStatusAudio: NSObject {
  private let synthesizer = AVSpeechSynthesizer()
  private var audioEngine: AVAudioEngine?
  private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
  private var recognitionTask: SFSpeechRecognitionTask?
  private var listenResult: FlutterResult?
  private var generation: Int = 0

  func speak(text: String, locale: String, result: @escaping FlutterResult) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        result(false)
        return
      }
      self.stopInternal()
      guard let voice = self.resolveVoice(for: locale) else {
        result(false)
        return
      }
      let session = AVAudioSession.sharedInstance()
      try? session.setCategory(
        .playAndRecord,
        mode: .default,
        options: [.defaultToSpeaker, .allowBluetooth, .duckOthers]
      )
      try? session.setActive(true)

      let utterance = AVSpeechUtterance(string: String(text.prefix(1200)))
      utterance.voice = voice
      self.synthesizer.speak(utterance)
      result(true)
    }
  }

  func listen(locale: String, result: @escaping FlutterResult) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        result(nil)
        return
      }
      self.stopInternal()

      guard SFSpeechRecognizer.authorizationStatus() == .authorized,
            AVAudioSession.sharedInstance().recordPermission == .granted else {
        result(nil)
        return
      }

      guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)),
            recognizer.isAvailable,
            recognizer.supportsOnDeviceRecognition else {
        result(nil)
        return
      }

      let token = self.generation
      self.listenResult = result

      let session = AVAudioSession.sharedInstance()
      do {
        try session.setCategory(
          .playAndRecord,
          mode: .measurement,
          options: [.defaultToSpeaker, .allowBluetooth]
        )
        try session.setActive(true)
      } catch {
        self.finishListen(text: nil, token: token)
        return
      }

      let engine = AVAudioEngine()
      let request = SFSpeechAudioBufferRecognitionRequest()
      request.requiresOnDeviceRecognition = true
      request.shouldReportPartialResults = false

      let inputNode = engine.inputNode
      let recordingFormat = inputNode.outputFormat(forBus: 0)
      inputNode.removeTap(onBus: 0)
      inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
        request.append(buffer)
      }

      self.audioEngine = engine
      self.recognitionRequest = request

      self.recognitionTask = recognizer.recognitionTask(with: request) { [weak self] response, error in
        guard let self = self else { return }
        if let response = response, response.isFinal {
          let transcript = response.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
          self.finishListen(text: transcript.isEmpty ? nil : transcript, token: token)
        } else if error != nil {
          self.finishListen(text: nil, token: token)
        }
      }

      engine.prepare()
      do {
        try engine.start()
      } catch {
        self.finishListen(text: nil, token: token)
      }
    }
  }

  func stop() {
    DispatchQueue.main.async { [weak self] in
      self?.stopInternal()
    }
  }

  private func resolveVoice(for locale: String) -> AVSpeechSynthesisVoice? {
    if let exact = AVSpeechSynthesisVoice(language: locale) {
      return exact
    }
    let languagePrefix = locale.split(separator: "-").first.map(String.init)?.lowercased() ?? locale.lowercased()
    return AVSpeechSynthesisVoice.speechVoices().first { voice in
      voice.language.lowercased().hasPrefix(languagePrefix)
    }
  }

  private func finishListen(text: String?, token: Int) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, token == self.generation else { return }
      let callback = self.listenResult
      self.listenResult = nil
      self.teardownRecognition()
      callback?(text)
    }
  }

  private func teardownRecognition() {
    if let engine = audioEngine {
      engine.stop()
      engine.inputNode.removeTap(onBus: 0)
    }
    recognitionRequest?.endAudio()
    recognitionTask?.cancel()
    audioEngine = nil
    recognitionRequest = nil
    recognitionTask = nil
  }

  private func stopInternal() {
    generation += 1
    if synthesizer.isSpeaking {
      synthesizer.stopSpeaking(at: .immediate)
    }
    teardownRecognition()
    if let callback = listenResult {
      listenResult = nil
      callback(nil)
    }
  }
}
