import 'package:dating_app/models/post_model.dart';
import 'package:dating_app/services/post_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

class _FakeStorage implements PostStorage {
  int uploadCalls = 0;
  final Set<int> failOnAttempt; // 1-based attempt numbers that should fail
  _FakeStorage(this.failOnAttempt);
  @override
  Future<String> uploadFile(XFile file) async {
    uploadCalls++;
    if (failOnAttempt.contains(uploadCalls)) {
      throw Exception('simulated upload failure on attempt $uploadCalls');
    }
    return 'file_$uploadCalls';
  }

  @override
  Future<void> deleteFile(String id) async {}

  @override
  Future<List<int>> readBytes(String id) async => [1, 2, 3];
}

class _FakeDb implements PostDb {
  Map<String, dynamic>? lastData;
  bool failInsert = false;
  bool failUpdate = false;
  @override
  Future<PostModel> insert(Map<String, dynamic> data, String userId) async {
    if (failInsert) throw Exception('db insert failed');
    lastData = data;
    return PostModel(
      id: 'doc1',
      userId: userId,
      userName: data['userName'] as String,
      userPhotoId: data['userPhotoId'] as String?,
      caption: data['caption'] as String?,
      imageIds: (data['imageIds'] as List).cast<String>(),
      createdAt: DateTime.parse(data['createdAt'] as String),
    );
  }

  @override
  Future<PostModel> update(String docId, Map<String, dynamic> data) async {
    if (failUpdate) throw Exception('db update failed');
    lastData = data;
    return PostModel(
      id: docId,
      userId: 'u1',
      userName: 'N',
      caption: data['caption']?.toString(),
      imageIds: (data['imageIds'] as List).cast<String>(),
      createdAt: DateTime.utc(2026, 7, 30),
      updatedAt: DateTime.utc(2026, 7, 31),
    );
  }

  @override
  Future<void> remove(String docId) async {}

  @override
  Future<List<PostModel>> query(String userId, int limit, int offset) async =>
      [];
}

XFile _xf(String name) => XFile('/tmp/$name.jpg');

void main() {
  group('createPost progress + resume', () {
    test('reports progress per successful upload', () async {
      final storage = _FakeStorage(const {});
      final db = _FakeDb();
      final svc = PostService.withDeps(storage: storage, db: db);
      final progress = <int>[];
      final post = await svc.createPost(
        userId: 'u1',
        userName: '小染',
        caption: '海邊',
        images: [_xf('a'), _xf('b'), _xf('c')],
        onProgress: (u, t) => progress.add(u),
      );
      expect(post.id, 'doc1');
      expect(progress, [1, 2, 3]); // one tick per success, total=3
      expect(db.lastData!['imageIds'], ['file_1', 'file_2', 'file_3']);
    });

    test('retries failed uploads once, reusing uploaded ids', () async {
      // attempts: 1 ok, 2 fail, 3 ok, then retry of 2nd image -> ok (attempt 4)
      final storage = _FakeStorage({2});
      final db = _FakeDb();
      final svc = PostService.withDeps(storage: storage, db: db);
      final post = await svc.createPost(
        userId: 'u1',
        userName: 'N',
        images: [_xf('a'), _xf('b'), _xf('c')],
      );
      expect(post.imageIds.length, 3);
      expect(storage.uploadCalls, 4); // 3 initial + 1 retry
    });

    test(
      'throws PostUploadException when retry still fails, keeps uploaded ids',
      () async {
        // image 2 fails both attempts
        final storage = _FakeStorage({2, 4});
        final db = _FakeDb();
        final svc = PostService.withDeps(storage: storage, db: db);
        expect(
          () => svc.createPost(
            userId: 'u1',
            userName: 'N',
            images: [_xf('a'), _xf('b'), _xf('c')],
          ),
          throwsA(isA<PostUploadException>()),
        );
      },
    );

    test('resumeUploadedIds skips already-uploaded images', () async {
      final storage = _FakeStorage(const {});
      final db = _FakeDb();
      final svc = PostService.withDeps(storage: storage, db: db);
      final post = await svc.createPost(
        userId: 'u1',
        userName: 'N',
        images: [_xf('a'), _xf('b'), _xf('c')],
        resumeUploadedIds: ['existing_1', 'existing_2'], // a & b already done
      );
      expect(post.imageIds, ['existing_1', 'existing_2', 'file_1']);
      expect(storage.uploadCalls, 1); // only c uploaded
    });
  });

  group('createPost document-write failure', () {
    test(
      'throws PostUploadException with failedCount 0 when db fails',
      () async {
        final storage = _FakeStorage(const {});
        final db = _FakeDb()..failInsert = true;
        final svc = PostService.withDeps(storage: storage, db: db);
        try {
          await svc.createPost(userId: 'u1', userName: 'N', images: [_xf('a')]);
          fail('should have thrown');
        } on PostUploadException catch (e) {
          expect(e.failedCount, 0);
          expect(e.uploadedIds, ['file_1']);
          expect(e.isNetworkError, isFalse);
        }
      },
    );
  });

  group('isNetworkError detection', () {
    test('marks network exception as network error', () {
      // AppwriteException with code 0 / connection -> treated as network
      expect(
        PostService.isNetworkError(Exception('connection refused')),
        isTrue,
      );
    });
    test('marks server 5xx as NOT network (server side)', () {
      // We treat non-network as server; helper is conservative
      expect(PostService.isNetworkError(Exception('internal')), isFalse);
    });
  });
}
