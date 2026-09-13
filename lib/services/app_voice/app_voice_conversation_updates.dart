import 'dart:async';

enum AppVoiceConversationSurface { publicAyue, privateAyue, matchHub }

class AppVoiceConversationUpdate {
  const AppVoiceConversationUpdate({
    required this.surface,
    required this.userId,
    this.otherUserId = '',
  });

  final AppVoiceConversationSurface surface;
  final String userId;
  final String otherUserId;
}

/// Signals an already visible conversation to refresh immediately after a
/// headless voice-agent turn commits messages through the same backend room.
class AppVoiceConversationUpdates {
  AppVoiceConversationUpdates._();

  static final AppVoiceConversationUpdates instance =
      AppVoiceConversationUpdates._();

  final StreamController<AppVoiceConversationUpdate> _updates =
      StreamController<AppVoiceConversationUpdate>.broadcast(sync: true);

  Stream<AppVoiceConversationUpdate> get stream => _updates.stream;

  void publishPublic(String userId) {
    _updates.add(
      AppVoiceConversationUpdate(
        surface: AppVoiceConversationSurface.publicAyue,
        userId: userId,
      ),
    );
  }

  void publishPrivate(String userId, String otherUserId) {
    _updates.add(
      AppVoiceConversationUpdate(
        surface: AppVoiceConversationSurface.privateAyue,
        userId: userId,
        otherUserId: otherUserId,
      ),
    );
  }

  void publishMatchHub(String userId) {
    _updates.add(
      AppVoiceConversationUpdate(
        surface: AppVoiceConversationSurface.matchHub,
        userId: userId,
      ),
    );
  }
}
