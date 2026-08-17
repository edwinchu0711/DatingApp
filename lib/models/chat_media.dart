import '../services/appwrite_config.dart';

class ChatMedia {
  final Uri uri;
  final String altText;
  final int? width;
  final int? height;
  final String? appwriteFileId;

  const ChatMedia({
    required this.uri,
    this.altText = '',
    this.width,
    this.height,
    this.appwriteFileId,
  });

  static ChatMedia? fromMessage({
    required String messageType,
    required dynamic metadata,
  }) {
    final normalizedType = messageType.toLowerCase();
    if (normalizedType == 'image') {
      return _fromImageMetadata(metadata);
    }
    if (normalizedType != 'gif' || metadata is! Map) return null;
    final rawMedia = metadata['media'];
    if (rawMedia is! Map) return null;
    if (rawMedia['provider']?.toString().toLowerCase() != 'giphy') return null;

    final preview = _safeGiphyUri(rawMedia['preview_url']);
    final original = _safeGiphyUri(rawMedia['url']);
    final uri = preview ?? original;
    if (uri == null) return null;

    return ChatMedia(
      uri: uri,
      altText: rawMedia['alt_text']?.toString().trim() ?? '',
      width: _positiveInt(rawMedia['width']),
      height: _positiveInt(rawMedia['height']),
    );
  }

  static ChatMedia? _fromImageMetadata(dynamic metadata) {
    final fileId = metadata is Map
        ? (metadata['file_id']?.toString() ?? metadata['fileId']?.toString())
        : null;
    if (fileId == null || fileId.isEmpty) return null;
    final uri = Uri.parse(
      '${AppwriteConfig.endpoint}/storage/buckets/'
      '${AppwriteConfig.chatAttachmentsBucketId}/files/$fileId/view'
      '?project=${AppwriteConfig.projectId}',
    );
    return ChatMedia(
      uri: uri,
      altText: '聊天圖片',
      appwriteFileId: fileId,
    );
  }

  static Uri? _safeGiphyUri(dynamic value) {
    final uri = Uri.tryParse(value?.toString().trim() ?? '');
    if (uri == null || uri.scheme != 'https' || !uri.hasAuthority) return null;
    final host = uri.host.toLowerCase();
    if (host != 'giphy.com' && !host.endsWith('.giphy.com')) return null;
    return uri;
  }

  static int? _positiveInt(dynamic value) {
    final parsed = value is num
        ? value.toInt()
        : int.tryParse(value?.toString() ?? '');
    return parsed != null && parsed > 0 ? parsed : null;
  }
}
