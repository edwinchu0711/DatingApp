import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:dating_app/services/cache/cache_store_io.dart';

void main() {
  test(
    'long URLs and shared prefixes round trip on disk after restart',
    () async {
      final dir = await Directory.systemTemp.createTemp('folks-cache-test');
      try {
        final store = FileCacheStore(directory: dir);
        final short = 'x' * 120;
        final long = '${'x' * 120}${'signed-image-query-' * 80}';
        await store.write(short, Uint8List.fromList([1]));
        await store.write(long, Uint8List.fromList([2]));
        final restarted = FileCacheStore(directory: dir);
        expect(await restarted.read(short), [1]);
        expect(await restarted.read(long), [2]);
        expect(await restarted.keys(), unorderedEquals([short, long]));
        await restarted.remove(long);
        expect(await restarted.keys(), [short]);
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
}
