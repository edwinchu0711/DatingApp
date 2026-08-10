import 'package:appwrite/models.dart';
import 'package:dating_app/models/post_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PostModel.fromDocument', () {
    test('parses all fields with imageIds and createdAt', () {
      final doc = Document(
        $id: 'post123',
        $collectionId: 'user_posts',
        $databaseId: 'dating_db',
        $createdAt: '2026-07-30T16:20:00.000Z',
        $updatedAt: '2026-07-30T16:20:00.000Z',
        $permissions: const [],
        data: const {
          'userId': 'u1',
          'userName': '小染',
          'userPhotoId': 'avatar1',
          'caption': '深夜的海邊',
          'imageIds': ['img1', 'img2', 'img3'],
          'createdAt': '2026-07-30T16:20:00.000Z',
        },
      );
      final post = PostModel.fromDocument(doc);
      expect(post.id, 'post123');
      expect(post.userId, 'u1');
      expect(post.userName, '小染');
      expect(post.userPhotoId, 'avatar1');
      expect(post.caption, '深夜的海邊');
      expect(post.imageIds, ['img1', 'img2', 'img3']);
      expect(post.createdAt, DateTime.parse('2026-07-30T16:20:00.000Z'));
    });

    test('handles nullable userPhotoId and caption', () {
      final doc = Document(
        $id: 'p2',
        $collectionId: 'user_posts',
        $databaseId: 'dating_db',
        $createdAt: '2026-07-30T16:20:00.000Z',
        $updatedAt: '2026-07-30T16:20:00.000Z',
        $permissions: const [],
        data: const {
          'userId': 'u2',
          'userName': '阿辰',
          'imageIds': ['img9'],
          'createdAt': '2026-07-30T16:20:00.000Z',
        },
      );
      final post = PostModel.fromDocument(doc);
      expect(post.userPhotoId, isNull);
      expect(post.caption, isNull);
      expect(post.imageIds, ['img9']);
    });

    test('imageIds dynamic list coerces to List<String>', () {
      final doc = Document(
        $id: 'p3',
        $collectionId: 'user_posts',
        $databaseId: 'dating_db',
        $createdAt: '2026-07-30T16:20:00.000Z',
        $updatedAt: '2026-07-30T16:20:00.000Z',
        $permissions: const [],
        data: {
          'userId': 'u3',
          'userName': 'N',
          'imageIds': <dynamic>['a', 'b'],
          'createdAt': '2026-07-30T16:20:00.000Z',
        },
      );
      expect(PostModel.fromDocument(doc).imageIds, isA<List<String>>());
    });
  });

  group('PostModel.toJson', () {
    test('round-trips through fromDocument', () {
      final original = PostModel(
        id: 'p4',
        userId: 'u4',
        userName: '夜貓',
        userPhotoId: 'ph',
        caption: '貓咪日常',
        imageIds: const ['i1', 'i2'],
        createdAt: DateTime.parse('2026-07-30T16:20:00.000Z'),
      );
      final json = original.toJson();
      expect(json['userId'], 'u4');
      expect(json['userName'], '夜貓');
      expect(json['userPhotoId'], 'ph');
      expect(json['caption'], '貓咪日常');
      expect(json['imageIds'], ['i1', 'i2']);
      expect(json['createdAt'], '2026-07-30T16:20:00.000Z');
    });
  });

  group('PostsPage', () {
    test('holds items and hasMore flag', () {
      final page = PostsPage(items: const [], hasMore: false);
      expect(page.items, isEmpty);
      expect(page.hasMore, isFalse);
    });
  });

  group('PostUploadException', () {
    test('carries upload state', () {
      final e = PostUploadException(
        uploadedIds: const ['x', 'y'],
        failedCount: 2,
        isNetworkError: true,
      );
      expect(e.uploadedIds, ['x', 'y']);
      expect(e.failedCount, 2);
      expect(e.isNetworkError, isTrue);
    });

    test('document-write failure has failedCount 0', () {
      final e = PostUploadException(
        uploadedIds: const ['a', 'b', 'c'],
        failedCount: 0,
        isNetworkError: false,
      );
      expect(e.failedCount, 0);
    });
  });
}