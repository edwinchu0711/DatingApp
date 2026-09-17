import 'package:dating_app/widgets/contact_selection_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(
  Map<String, dynamic> selection, {
  Future<void> Function(String, String)? onSelected,
}) {
  return MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: 420,
        child: ContactSelectionCard(
          rawSelection: selection,
          onSelected: onSelected,
        ),
      ),
    ),
  );
}

Map<String, dynamic> _selection({String state = 'pending', bool more = true}) =>
    {
      'id': 'selection-1',
      'state': state,
      'expires_at': DateTime.now().millisecondsSinceEpoch / 1000 + 900,
      'has_more': more,
      'candidates': [
        {'action_id': 'candidate-1', 'display_name': 'Sideup Sunny'},
        {'action_id': 'candidate-2', 'display_name': 'Sunny Chen'},
      ],
    };

void main() {
  testWidgets('selecting a candidate emits identity confirmation only', (
    tester,
  ) async {
    final actions = <String>[];
    await tester.pumpWidget(
      _app(
        _selection(),
        onSelected: (id, action) async => actions.add('$id:$action'),
      ),
    );

    expect(find.text('Sideup Sunny'), findsOneWidget);
    expect(find.text('Sunny Chen'), findsOneWidget);
    expect(find.text('是這位'), findsNWidgets(2));
    await tester.tap(find.text('是這位').first);
    await tester.pump();
    expect(actions, ['candidate-1:confirm']);
  });

  testWidgets('more and none use the selection record action', (tester) async {
    final actions = <String>[];
    await tester.pumpWidget(
      _app(
        _selection(),
        onSelected: (id, action) async => actions.add('$id:$action'),
      ),
    );

    await tester.tap(find.text('查看更多'));
    await tester.tap(find.text('都不是'));
    await tester.pump();
    expect(actions, ['selection-1:more', 'selection-1:cancel']);
  });

  testWidgets('resolved cards display status and disable actions', (
    tester,
  ) async {
    final actions = <String>[];
    await tester.pumpWidget(
      _app(
        _selection(state: 'selected'),
        onSelected: (id, action) async => actions.add('$id:$action'),
      ),
    );

    expect(find.text('已確認人選'), findsOneWidget);
    expect(find.text('查看更多'), findsNothing);
    expect(find.text('都不是'), findsNothing);
    await tester.tap(find.text('是這位').first, warnIfMissed: false);
    expect(actions, isEmpty);
  });

  testWidgets('pending card disables itself when its ttl elapses', (
    tester,
  ) async {
    final selection = _selection(more: false);
    selection['expires_at'] =
        DateTime.now().millisecondsSinceEpoch / 1000 + 0.05;
    await tester.pumpWidget(_app(selection, onSelected: (_, _) async {}));
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('這張人選卡已逾期'), findsOneWidget);
    final button = tester.widget<FilledButton>(find.byType(FilledButton).first);
    expect(button.onPressed, isNull);
  });
}
