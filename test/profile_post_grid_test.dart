import 'package:dating_app/models/post_model.dart';
import 'package:dating_app/widgets/profile_post_grid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PostModel _post(String id) => PostModel(
  id: id,
  userId: 'owner',
  userName: '小月',
  imageIds: ['image-$id'],
  createdAt: DateTime.utc(2026, 9, 5),
);

void main() {
  testWidgets('uses a full-width two-column 4:5 grid with white separators', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfilePostGrid(
            posts: [_post('1'), _post('2'), _post('3')],
            onPostTap: (_) {},
            imageBuilder: (post) =>
                ColoredBox(key: ValueKey(post.id), color: Colors.black),
          ),
        ),
      ),
    );

    final grid = tester.widget<GridView>(find.byType(GridView));
    final delegate =
        grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(delegate.crossAxisCount, 2);
    expect(delegate.childAspectRatio, 4 / 5);
    expect(grid.padding, EdgeInsets.zero);
    expect(tester.getTopLeft(find.byKey(const ValueKey('1'))).dx, 0);
    expect(tester.getTopRight(find.byKey(const ValueKey('2'))).dx, 400);

    final firstPadding = tester.widget<Padding>(
      find
          .ancestor(
            of: find.byKey(const ValueKey('1')),
            matching: find.byType(Padding),
          )
          .first,
    );
    expect(firstPadding.padding, const EdgeInsets.only(right: 1, bottom: 1));
  });
}
