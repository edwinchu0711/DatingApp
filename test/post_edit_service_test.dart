import 'package:dating_app/models/post_model.dart';
import 'package:dating_app/services/post_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

class _EditStorage implements PostStorage {
  int uploads = 0;
  int? failUploadAt;
  final List<String> deleted = [];

  @override
  Future<String> uploadFile(XFile file) async {
    uploads++;
    if (uploads == failUploadAt) throw Exception('upload failed');
    return 'new-$uploads';
  }

  @override
  Future<void> deleteFile(String id) async => deleted.add(id);

  @override
  Future<List<int>> readBytes(String id) async => [];
}

class _EditDb implements PostDb {
  bool failUpdate = false;
  Map<String, dynamic>? updatedData;

  @override
  Future<PostModel> update(String docId, Map<String, dynamic> data) async {
    if (failUpdate) throw Exception('update failed');
    updatedData = data;
    return _original.copyWith(
      caption: data['caption']?.toString(),
      imageIds: (data['imageIds'] as List).cast<String>(),
      updatedAt: DateTime.utc(2026, 9, 6),
    );
  }

  @override
  Future<PostModel> insert(Map<String, dynamic> data, String userId) =>
      throw UnimplementedError();

  @override
  Future<void> remove(String docId) async {}

  @override
  Future<List<PostModel>> query(String userId, int limit, int offset) async =>
      [];
}

final _original = PostModel(
  id: 'post-1',
  userId: 'owner',
  userName: '小月',
  caption: '原文',
  imageIds: const ['old-1', 'old-2'],
  createdAt: DateTime.utc(2026, 9, 5),
);

void main() {
  testWidgets('updates ordered mixed media before deleting removed files', (
    tester,
  ) async {
    final storage = _EditStorage();
    final db = _EditDb();
    final service = PostService.withDeps(
      storage: storage,
      db: db,
      invalidateImage: (_) async {},
    );

    final updated = await service.updatePost(
      post: _original,
      caption: '新內容',
      media: [
        const PostMediaDraft.existing('old-2'),
        PostMediaDraft.picked(XFile('/tmp/new.jpg')),
      ],
    );

    expect(db.updatedData?['imageIds'], ['old-2', 'new-1']);
    expect(updated.caption, '新內容');
    expect(storage.deleted, contains('old-1'));
  });

  test('database failure cleans new uploads and preserves old files', () async {
    final storage = _EditStorage();
    final db = _EditDb()..failUpdate = true;
    final service = PostService.withDeps(
      storage: storage,
      db: db,
      invalidateImage: (_) async {},
    );

    await expectLater(
      service.updatePost(
        post: _original,
        caption: '新內容',
        media: [
          const PostMediaDraft.existing('old-1'),
          PostMediaDraft.picked(XFile('/tmp/new.jpg')),
        ],
      ),
      throwsException,
    );

    expect(storage.deleted, ['new-1']);
    expect(storage.deleted, isNot(contains('old-1')));
    expect(storage.deleted, isNot(contains('old-2')));
  });

  test('requires at least one image', () async {
    final service = PostService.withDeps(
      storage: _EditStorage(),
      db: _EditDb(),
      invalidateImage: (_) async {},
    );
    await expectLater(
      service.updatePost(post: _original, caption: null, media: const []),
      throwsArgumentError,
    );
  });
}
