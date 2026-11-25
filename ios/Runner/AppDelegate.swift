import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let voicePcmPlayer = AppVoicePcmPlayer()
  private let voiceStatusAudio = AppVoiceStatusAudio()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()

    let pcmChannel = FlutterMethodChannel(
      name: "folks/app_voice_pcm",
      binaryMessenger: messenger
    )
    pcmChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "start":
        let args = call.arguments as? [String: Any]
        let sampleRate = (args?["sampleRate"] as? Int) ?? 24000
        let speakerphone = (args?["speakerphone"] as? Bool) ?? true
        guard (8000...48000).contains(sampleRate) else {
          result(FlutterError(code: "invalid_sample_rate", message: nil, details: nil))
          return
        }
        self.voicePcmPlayer.start(sampleRate: sampleRate, speakerphone: speakerphone)
        result(nil)
      case "write":
        guard let typedData = call.arguments as? FlutterStandardTypedData else {
          result(FlutterError(code: "invalid_pcm", message: nil, details: nil))
          return
        }
        self.voicePcmPlayer.write(data: typedData.data)
        result(nil)
      case "finish":
        self.voicePcmPlayer.finish()
        result(nil)
      case "stop":
        self.voicePcmPlayer.stop()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let statusChannel = FlutterMethodChannel(
      name: "folks/app_voice_status",
      binaryMessenger: messenger
    )
    statusChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      let args = call.arguments as? [String: Any]
      switch call.method {
      case "speak":
        let text = (args?["text"] as? String) ?? ""
        let locale = (args?["locale"] as? String) ?? "zh-TW"
        self.voiceStatusAudio.speak(text: text, locale: locale, result: result)
      case "listen":
        let locale = (args?["locale"] as? String) ?? "zh-TW"
        self.voiceStatusAudio.listen(locale: locale, result: result)
      case "stop":
        self.voiceStatusAudio.stop()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
