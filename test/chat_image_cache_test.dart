import 'dart:io';
import 'dart:typed_data';

import 'package:dating_app/services/chat_image_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    ChatImageCacheService.clearSharedCache();
    tempDir = Directory.systemTemp.createTempSync('chat_image_cache_test');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('first read downloads and stores the file', () async {
    final cache = ChatImageCacheService(
      cacheDir: tempDir,
      downloader: (_) async => Uint8List.fromList([1, 2, 3]),
    );

    final bytes = await cache.getImageBytes('file-1');

    expect(bytes, [1, 2, 3]);
    final cached = File(
      '${tempDir.path}/original-v2_69c77a4800264a720b8a_file-1',
    );
    expect(cached.existsSync(), isTrue);
    expect(cached.readAsBytesSync(), [1, 2, 3]);
  });

  test('fresh cache hit does not hit storage again', () async {
    var downloadCount = 0;
    final cache = ChatImageCacheService(
      cacheDir: tempDir,
      downloader: (_) async {
        downloadCount += 1;
        return Uint8List.fromList([1, 2, 3]);
      },
    );

    await cache.getImageBytes('file-1');
    await cache.getImageBytes('file-1');

    expect(downloadCount, 1);
  });

  test('expired entry is deleted and re-downloaded after restart', () async {
    var downloadCount = 0;
    final cache = ChatImageCacheService(
      cacheDir: tempDir,
      downloader: (_) async {
        downloadCount += 1;
        return Uint8List.fromList([1, 2, 3]);
      },
    );

    await cache.getImageBytes('file-1');
    final cached = File(
      '${tempDir.path}/original-v2_69c77a4800264a720b8a_file-1',
    );
    final old = DateTime.now().subtract(
      ChatImageCacheService.maxAge + const Duration(hours: 1),
    );
    cached.setLastModifiedSync(old);
    ChatImageCacheService.clearSharedCache();

    final bytes = await cache.getImageBytes('file-1');

    expect(bytes, [1, 2, 3]);
    expect(downloadCount, 2);
  });

  test('cleanupExpired removes only stale files', () async {
    final cache = ChatImageCacheService(
      cacheDir: tempDir,
      downloader: (_) async => Uint8List.fromList([1, 2, 3]),
    );

    await cache.getImageBytes('fresh');
    final stale = File('${tempDir.path}/original-v2_69c77a4800264a720b8a_stale')
      ..writeAsBytesSync([9]);
    stale.setLastModifiedSync(
      DateTime.now().subtract(
        ChatImageCacheService.maxAge + const Duration(days: 1),
      ),
    );

    final removed = await cache.cleanupExpired();

    expect(removed, 1);
    expect(stale.existsSync(), isFalse);
    expect(
      File(
        '${tempDir.path}/original-v2_69c77a4800264a720b8a_fresh',
      ).existsSync(),
      isTrue,
    );
  });

  test('concurrent reads of the same file download only once', () async {
    var downloadCount = 0;
    final cache = ChatImageCacheService(
      cacheDir: tempDir,
      downloader: (_) async {
        downloadCount += 1;
        return Uint8List.fromList([1, 2, 3]);
      },
    );

    final results = await Future.wait([
      cache.getImageBytes('file-1'),
      cache.getImageBytes('file-1'),
      cache.getImageBytes('file-1'),
    ]);

    expect(results, [
      [1, 2, 3],
      [1, 2, 3],
      [1, 2, 3],
    ]);
    expect(downloadCount, 1);
  });
}
