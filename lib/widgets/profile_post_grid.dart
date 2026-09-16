import 'package:flutter/material.dart';

import '../models/post_model.dart';
import '../services/appwrite_config.dart';
import '../services/app_voice/app_voice_interaction.dart';
import 'cached_app_image.dart';

class ProfilePostGrid extends StatelessWidget {
  final List<PostModel> posts;
  final ValueChanged<PostModel> onPostTap;
  final bool showMultipleImageBadge;
  final Widget Function(PostModel post)? imageBuilder;
  final String Function(PostModel post)? voiceAnchorIdBuilder;

  const ProfilePostGrid({
    super.key,
    required this.posts,
    required this.onPostTap,
    this.showMultipleImageBadge = true,
    this.imageBuilder,
    this.voiceAnchorIdBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final rowCount = (posts.length + 1) ~/ 2;
    return GridView.builder(
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 4 / 5,
      ),
      itemCount: posts.length,
      itemBuilder: (context, index) {
        final post = posts[index];
        final row = index ~/ 2;
        final hasRightNeighbor = index.isEven && index + 1 < posts.length;
        final hasRowBelow = row + 1 < rowCount;
        final tile = GestureDetector(
          onTap: () => onPostTap(post),
          child: ColoredBox(
            color: Colors.white,
            child: Padding(
              padding: EdgeInsets.only(
                right: hasRightNeighbor ? 1 : 0,
                bottom: hasRowBelow ? 1 : 0,
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  imageBuilder?.call(post) ??
                      CachedAppImage(
                        id: post.imageIds.first,
                        bucket: AppwriteConfig.postsBucketId,
                        fit: BoxFit.cover,
                        width: double.infinity,
                        height: double.infinity,
                      ),
                  if (showMultipleImageBadge && post.imageIds.length > 1)
                    const Positioned(
                      top: 8,
                      right: 8,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(0x99000000),
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(5),
                          child: Icon(
                            Icons.collections_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
        final voiceAnchorId = voiceAnchorIdBuilder?.call(post).trim() ?? '';
        return voiceAnchorId.isEmpty
            ? tile
            : AppVoiceInteractionAnchor(
                anchorIds: <String>[voiceAnchorId],
                child: tile,
              );
      },
    );
  }
}
