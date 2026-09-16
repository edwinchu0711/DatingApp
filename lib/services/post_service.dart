import 'dart:async';

import 'app_session.dart';
import 'image_cache_repository.dart';
import 'image_optimization_service.dart';
import 'package:appwrite/appwrite.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../models/post_model.dart';
import 'appwrite_config.dart';
import 'post_cache_repository.dart';

abstract class PostStorage {
  Future<String> uploadFile(XFile file);
  Future<void> deleteFile(String id);
  Future<List<int>> readBytes(String id);
}

abstract class PostDb {
  Future<PostModel> insert(Map<String, dynamic> data, String userId);
  Future<PostModel> update(String docId, Map<String, dynamic> data);
  Future<void> remove(String docId);
  Future<List<PostModel>> query(String userId, int limit, int offset);
}

class PostMediaDraft {
  final String? existingId;
  final XFile? newFile;

  const PostMediaDraft.existing(String id) : existingId = id, newFile = null;
  const PostMediaDraft.picked(XFile file) : existingId = null, newFile = file;

  bool get isExisting => existingId != null;
}

class PostService {
  final PostStorage _storage;
  final PostDb _db;
  final Future<void> Function(String id) _invalidateImage;
  final PostCacheRepository _cache;

  PostService()
    : _storage = _LivePostStorage(),
      _db = _LivePostDb(),
      _invalidateImage = _invalidatePostImage,
      _cache = PostCacheRepository.instance;

  PostService.withDeps({
    PostStorage? storage,
    PostDb? db,
    Future<void> Function(String id)? invalidateImage,
    PostCacheRepository? cache,
  }) : _storage = storage ?? _LivePostStorage(),
       _db = db ?? _LivePostDb(),
       _invalidateImage = invalidateImage ?? _invalidatePostImage,
       _cache = cache ?? PostCacheRepository.instance;

  static Future<void> _invalidatePostImage(String id) =>
      ImageCacheRepository.instance.invalidate(
        ImageCacheRepository.instance.resource(
          id,
          bucket: AppwriteConfig.postsBucketId,
        ),
      );

  static bool isNetworkError(Object e) {
    final s = e.toString().toLowerCase();
    return s.contains('connection') ||
        s.contains('socket') ||
        s.contains('network') ||
        s.contains('timeout') ||
        s.contains('handshake');
  }

  Future<PostsPage> listPosts({
    required String userId,
    int limit = 12,
    int offset = 0,
    bool forceRefresh = false,
  }) async {
    final ownerId = AppSession.instance.userId ?? userId;
    return _cache.load(
      subjectId: userId,
      ownerId: ownerId,
      limit: limit,
      offset: offset,
      forceRefresh: forceRefresh,
      fetch: () async {
        final items = await _db.query(userId, limit, offset);
        return PostsPage(items: items, hasMore: items.length >= limit);
      },
    );
  }

  Future<PostModel> createPost({
    required String userId,
    required String userName,
    String? userPhotoId,
    String? caption,
    required List<XFile> images,
    List<String>? resumeUploadedIds,
    void Function(int uploaded, int total)? onProgress,
  }) async {
    AppSession.instance.requireWrite();
    final uploadedIds = <String>[...(resumeUploadedIds ?? const [])];
    final startCount = uploadedIds.length;
    final total = images.length;
    final failed = <int>[];
    Object? lastUploadError;

    Future<void> uploadOne(int imgIndex) async {
      try {
        final id = await _storage.uploadFile(images[imgIndex]);
        uploadedIds.add(id);
      } catch (error) {
        failed.add(imgIndex);
        lastUploadError = error;
      }
      onProgress?.call(uploadedIds.length, total);
    }

    for (var i = startCount; i < total; i++) {
      await uploadOne(i);
    }

    // Retry failed once.
    if (failed.isNotEmpty) {
      final stillFailed = <int>[];
      Object? lastError;
      for (final idx in failed) {
        try {
          final id = await _storage.uploadFile(images[idx]);
          uploadedIds.add(id);
          onProgress?.call(uploadedIds.length, total);
        } catch (e) {
          stillFailed.add(idx);
          lastError = e;
          lastUploadError = e;
        }
      }
      if (stillFailed.isNotEmpty) {
        throw PostUploadException(
          uploadedIds: uploadedIds,
          failedCount: stillFailed.length,
          isNetworkError:
              lastError != null && PostService.isNetworkError(lastError),
          cause: lastUploadError,
        );
      }
    }

    // All images uploaded -> write document.
    try {
      final post = await _writeDocument(
        userId: userId,
        userName: userName,
        userPhotoId: userPhotoId,
        caption: caption,
        imageIds: uploadedIds,
      );
      final ownerId = AppSession.instance.userId ?? userId;
      final hadCachedFirstPage = _cache.hasSnapshot(userId, ownerId: ownerId);
      _cache.applyCreated(ownerId, post);
      if (hadCachedFirstPage) {
        unawaited(
          _cache.reconcile(
            ownerId: ownerId,
            subjectId: userId,
            fetch: () async {
              final items = await _db.query(userId, 12, 0);
              return PostsPage(items: items, hasMore: items.length >= 12);
            },
          ),
        );
      }
      return post;
    } catch (e) {
      throw PostUploadException(
        uploadedIds: uploadedIds,
        failedCount: 0,
        isNetworkError: false,
        cause: e,
      );
    }
  }

  Future<PostModel> createDocumentOnly({
    required String userId,
    required String userName,
    String? userPhotoId,
    String? caption,
    required List<String> imageIds,
  }) async {
    final post = await _writeDocument(
      userId: userId,
      userName: userName,
      userPhotoId: userPhotoId,
      caption: caption,
      imageIds: imageIds,
    );
    final ownerId = AppSession.instance.userId ?? userId;
    final hadCachedFirstPage = _cache.hasSnapshot(userId, ownerId: ownerId);
    _cache.applyCreated(ownerId, post);
    if (hadCachedFirstPage) {
      unawaited(
        _cache.reconcile(
          ownerId: ownerId,
          subjectId: userId,
          fetch: () async {
            final items = await _db.query(userId, 12, 0);
            return PostsPage(items: items, hasMore: items.length >= 12);
          },
        ),
      );
    }
    return post;
  }

  Future<PostModel> _writeDocument({
    required String userId,
    required String userName,
    String? userPhotoId,
    String? caption,
    required List<String> imageIds,
  }) async {
    final data = <String, dynamic>{
      'userId': userId,
      'userName': userName,
      'userPhotoId': ?userPhotoId,
      'caption': ?caption,
      'imageIds': imageIds,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };
    return _db.insert(data, userId);
  }

  Future<void> deletePost({
    required PostModel post,
    required String userId,
  }) async {
    AppSession.instance.requireWrite();
    await _db.remove(post.id);
    _cache.applyDeleted(AppSession.instance.userId ?? userId, post);
    for (final id in post.imageIds) {
      await _invalidateImage(id);
    }
    for (final id in post.imageIds) {
      try {
        await _storage.deleteFile(id);
      } catch (e) {
        debugPrint('post orphan file delete failed: $e');
      }
    }
  }

  Future<PostModel> updatePost({
    required PostModel post,
    required String? caption,
    required List<PostMediaDraft> media,
    void Function(int uploaded, int total)? onProgress,
  }) async {
    AppSession.instance.requireWrite();
    if (media.isEmpty || media.length > 5) {
      throw ArgumentError.value(
        media.length,
        'media',
        'must contain 1 to 5 images',
      );
    }

    final uploadedIds = <String>[];
    final orderedIds = <String>[];
    final seenExistingIds = <String>{};
    final newTotal = media.where((item) => !item.isExisting).length;
    var uploaded = 0;
    late PostModel updated;
    try {
      for (final item in media) {
        final existingId = item.existingId;
        if (existingId != null) {
          if (!post.imageIds.contains(existingId) ||
              !seenExistingIds.add(existingId)) {
            throw ArgumentError.value(
              existingId,
              'media',
              'unknown existing image',
            );
          }
          orderedIds.add(existingId);
          continue;
        }
        final file = item.newFile;
        if (file == null) throw ArgumentError('invalid post media item');
        final id = await _storage.uploadFile(file);
        uploadedIds.add(id);
        orderedIds.add(id);
        uploaded++;
        onProgress?.call(uploaded, newTotal);
      }

      final normalizedCaption = caption?.trim();
      updated = await _db.update(post.id, <String, dynamic>{
        'caption': normalizedCaption?.isEmpty == true
            ? ''
            : normalizedCaption ?? '',
        'imageIds': orderedIds,
      });
    } catch (_) {
      for (final id in uploadedIds) {
        try {
          await _storage.deleteFile(id);
        } catch (e) {
          debugPrint('post edit orphan cleanup failed: $e');
        }
      }
      rethrow;
    }

    final removedIds = post.imageIds
        .where((id) => !orderedIds.contains(id))
        .toList(growable: false);
    for (final id in removedIds) {
      try {
        await _invalidateImage(id);
      } catch (e) {
        debugPrint('post replaced image cache invalidation failed: $e');
      }
      try {
        await _storage.deleteFile(id);
      } catch (e) {
        debugPrint('post replaced file delete failed: $e');
      }
    }
    _cache.applyUpdated(AppSession.instance.userId ?? post.userId, updated);
    return updated;
  }

  Future<void> cleanupOrphans(List<String> fileIds) async {
    for (final id in fileIds) {
      try {
        await _storage.deleteFile(id);
      } catch (e) {
        debugPrint('post orphan cleanup failed: $e');
      }
    }
  }

  Future<List<int>> getImageBytes(String fileId) async {
    if (_storage is! _LivePostStorage) return _storage.readBytes(fileId);
    return ImageCacheRepository.instance.load(
      ImageCacheRepository.instance.resource(
        fileId,
        bucket: AppwriteConfig.postsBucketId,
      ),
    );
  }
}

class _LivePostStorage implements PostStorage {
  Storage? _client;

  Storage get _storage => _client ??= Storage(AppwriteConfig.getClient());

  @override
  Future<String> uploadFile(XFile file) async {
    final source = await file.readAsBytes();
    final filename = file.name.isNotEmpty
        ? file.name
        : 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final optimized = await ImageOptimizationService.instance.optimize(
      source,
      profile: ImageOptimizationProfile.content,
      filename: filename,
    );
    final f = await _storage.createFile(
      bucketId: AppwriteConfig.postsBucketId,
      fileId: ID.unique(),
      file: InputFile.fromBytes(
        bytes: optimized.bytes,
        filename: optimized.filename,
      ),
    );
    return f.$id;
  }

  @override
  Future<void> deleteFile(String id) async {
    await _storage.deleteFile(
      bucketId: AppwriteConfig.postsBucketId,
      fileId: id,
    );
  }

  @override
  Future<List<int>> readBytes(String id) async {
    final bytes = await _storage.getFileDownload(
      bucketId: AppwriteConfig.postsBucketId,
      fileId: id,
    );
    return bytes.toList();
  }
}

class _LivePostDb implements PostDb {
  Databases? _client;

  Databases get _db => _client ??= Databases(AppwriteConfig.getClient());

  @override
  Future<PostModel> insert(Map<String, dynamic> data, String userId) async {
    final doc = await _db.createDocument(
      databaseId: AppwriteConfig.databaseId,
      collectionId: AppwriteConfig.postsCollectionId,
      documentId: ID.unique(),
      data: data,
      permissions: [
        Permission.read(Role.any()),
        Permission.update(Role.user(userId)),
        Permission.delete(Role.user(userId)),
      ],
    );
    return PostModel.fromDocument(doc);
  }

  @override
  Future<PostModel> update(String docId, Map<String, dynamic> data) async {
    final doc = await _db.updateDocument(
      databaseId: AppwriteConfig.databaseId,
      collectionId: AppwriteConfig.postsCollectionId,
      documentId: docId,
      data: data,
    );
    return PostModel.fromDocument(doc);
  }

  @override
  Future<void> remove(String docId) async {
    await _db.deleteDocument(
      databaseId: AppwriteConfig.databaseId,
      collectionId: AppwriteConfig.postsCollectionId,
      documentId: docId,
    );
  }

  @override
  Future<List<PostModel>> query(String userId, int limit, int offset) async {
    final res = await _db.listDocuments(
      databaseId: AppwriteConfig.databaseId,
      collectionId: AppwriteConfig.postsCollectionId,
      queries: [
        Query.equal('userId', userId),
        Query.orderDesc('createdAt'),
        Query.limit(limit),
        Query.offset(offset),
      ],
    );
    return res.documents.map(PostModel.fromDocument).toList();
  }
}
