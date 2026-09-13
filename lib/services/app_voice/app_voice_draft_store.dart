import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppVoicePostDraft {
  final String caption;
  final List<XFile> images;

  const AppVoicePostDraft({required this.caption, required this.images});
}

class AppVoicePostDraftStore {
  static const String _keyPrefix = 'app_voice_post_draft_v1';

  static String _key(String userId) => '$_keyPrefix:$userId';

  static Future<Directory> _directory(String userId) async {
    final root = await getApplicationSupportDirectory();
    final safeId = userId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final directory = Directory('${root.path}/app_voice_drafts/$safeId');
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  static Future<AppVoicePostDraft?> load(String userId) async {
    if (kIsWeb) return null;
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_key(userId));
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final paths = (json['images'] as List? ?? const <dynamic>[])
          .map((item) => item.toString())
          .where((path) => File(path).existsSync())
          .take(5)
          .map(XFile.new)
          .toList(growable: false);
      return AppVoicePostDraft(
        caption: json['caption']?.toString() ?? '',
        images: paths,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<List<XFile>> save({
    required String userId,
    required String caption,
    required List<XFile> images,
  }) async {
    if (kIsWeb) return images;
    final directory = await _directory(userId);
    final saved = <XFile>[];
    for (var index = 0; index < images.length && index < 5; index++) {
      final source = File(images[index].path);
      if (!await source.exists()) continue;
      if (source.parent.path == directory.path) {
        saved.add(images[index]);
        continue;
      }
      final extension = source.path.contains('.')
          ? source.path.substring(source.path.lastIndexOf('.'))
          : '.jpg';
      final destination = File('${directory.path}/draft_$index$extension');
      await source.copy(destination.path);
      saved.add(XFile(destination.path));
    }
    final keep = saved.map((item) => item.path).toSet();
    await for (final entity in directory.list()) {
      if (entity is File && !keep.contains(entity.path)) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _key(userId),
      jsonEncode(<String, dynamic>{
        'caption': caption,
        'images': saved.map((item) => item.path).toList(),
      }),
    );
    return saved;
  }

  static Future<void> clear(String userId) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_key(userId));
    if (kIsWeb) return;
    try {
      final directory = await _directory(userId);
      if (await directory.exists()) await directory.delete(recursive: true);
    } catch (_) {}
  }
}
