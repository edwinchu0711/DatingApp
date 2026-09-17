import 'dart:async';

import 'package:appwrite/models.dart' as models;
import 'package:flutter/material.dart';

import '../services/app_session.dart';
import '../services/auth_service.dart';
import '../services/profile_cache_repository.dart';
import 'cached_app_image.dart';
import 'custom_widgets/avatar_widgets.dart';

/// Resolves a profile photo from the account-scoped profile cache and updates
/// when that profile is refreshed or edited elsewhere in the app.
class ProfileAwareAvatar extends StatefulWidget {
  const ProfileAwareAvatar({
    super.key,
    required this.userId,
    this.fallbackPhotoId,
    this.profileLoader,
    this.size = 56,
    this.fallbackIcon = Icons.person,
    this.useOtterMascot = true,
  });

  final String userId;
  final String? fallbackPhotoId;
  final Future<models.Document> Function(String userId)? profileLoader;
  final double size;
  final IconData fallbackIcon;
  final bool useOtterMascot;

  @override
  State<ProfileAwareAvatar> createState() => _ProfileAwareAvatarState();
}

class _ProfileAwareAvatarState extends State<ProfileAwareAvatar> {
  late String? _photoId = _normalize(widget.fallbackPhotoId);
  late int _sessionEpoch = AppSession.instance.epoch;
  int _loadRevision = 0;
  StreamSubscription<ProfileUpdate>? _subscription;

  @override
  void initState() {
    super.initState();
    _subscribe();
    unawaited(_loadLatestProfile());
  }

  @override
  void didUpdateWidget(covariant ProfileAwareAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      _subscription?.cancel();
      _photoId = _normalize(widget.fallbackPhotoId);
      _sessionEpoch = AppSession.instance.epoch;
      _loadRevision++;
      _subscribe();
      unawaited(_loadLatestProfile());
    } else if (oldWidget.fallbackPhotoId != widget.fallbackPhotoId &&
        _photoId == null) {
      setState(() => _photoId = _normalize(widget.fallbackPhotoId));
    }
  }

  void _subscribe() {
    _subscription = AuthService.profileUpdates.listen((update) {
      if (!mounted ||
          update.owner != AppSession.instance.userId ||
          update.epoch != _sessionEpoch ||
          update.userId != widget.userId) {
        return;
      }
      _loadRevision++;
      final next = _normalize(update.document.data['photo_id']);
      if (next != _photoId) setState(() => _photoId = next);
    });
  }

  Future<void> _loadLatestProfile() async {
    final loader = widget.profileLoader;
    if (loader == null) return;
    final epoch = AppSession.instance.epoch;
    final revision = ++_loadRevision;
    try {
      final profile = await loader(widget.userId);
      if (!mounted ||
          epoch != AppSession.instance.epoch ||
          revision != _loadRevision ||
          AppSession.instance.userId == null) {
        return;
      }
      final next = _normalize(profile.data['photo_id']);
      if (next != _photoId) setState(() => _photoId = next);
    } catch (_) {
      // The denormalized photo id remains a useful offline fallback.
    }
  }

  static String? _normalize(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photoId = _photoId;
    return GlowAvatar(
      size: widget.size,
      fallbackIcon: widget.fallbackIcon,
      useOtterMascot: widget.useOtterMascot,
      image: photoId == null ? null : AppImageProvider(photoId),
    );
  }
}
