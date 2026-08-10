import 'package:appwrite/models.dart';

class PostModel {
  final String id;
  final String userId;
  final String userName;
  final String? userPhotoId;
  final String? caption;
  final List<String> imageIds;
  final DateTime createdAt;

  const PostModel({
    required this.id,
    required this.userId,
    required this.userName,
    this.userPhotoId,
    this.caption,
    required this.imageIds,
    required this.createdAt,
  });

  factory PostModel.fromDocument(Document d) {
    final data = d.data;
    final rawImageIds = data['imageIds'] as List<dynamic>? ?? const [];
    return PostModel(
      id: d.$id,
      userId: data['userId']?.toString() ?? '',
      userName: data['userName']?.toString() ?? '',
      userPhotoId: _nullableString(data['userPhotoId']),
      caption: _nullableString(data['caption']),
      imageIds: rawImageIds.map((e) => e.toString()).toList(),
      createdAt: DateTime.parse(
        data['createdAt']?.toString() ?? DateTime.now().toUtc().toIso8601String(),
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'userName': userName,
        if (userPhotoId != null) 'userPhotoId': userPhotoId,
        if (caption != null) 'caption': caption,
        'imageIds': imageIds,
        'createdAt': createdAt.toUtc().toIso8601String(),
      };

  PostModel copyWith({List<String>? imageIds, String? caption}) => PostModel(
        id: id,
        userId: userId,
        userName: userName,
        userPhotoId: userPhotoId,
        caption: caption ?? this.caption,
        imageIds: imageIds ?? this.imageIds,
        createdAt: createdAt,
      );
}

String? _nullableString(dynamic v) =>
    v == null ? null : (v.toString().isEmpty ? null : v.toString());

class PostsPage {
  final List<PostModel> items;
  final bool hasMore;
  const PostsPage({required this.items, required this.hasMore});
}

class PostUploadException implements Exception {
  final List<String> uploadedIds;
  final int failedCount;
  final bool isNetworkError;
  PostUploadException({
    required this.uploadedIds,
    required this.failedCount,
    required this.isNetworkError,
  });
  @override
  String toString() =>
      'PostUploadException(uploaded=${uploadedIds.length}, failed=$failedCount, network=$isNetworkError)';
}