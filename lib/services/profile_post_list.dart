import '../models/post_model.dart';

/// A view owns its mutable list; repository snapshots deliberately stay immutable.
/// Sorting or editing the rendered list must never mutate a shared cache result.
List<PostModel> copyPostsNewestFirst(Iterable<PostModel> posts) =>
    List<PostModel>.of(posts)
      ..sort((left, right) => right.createdAt.compareTo(left.createdAt));
