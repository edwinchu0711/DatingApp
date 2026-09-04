import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/widgets/chat_choice_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> choice({String state = 'pending', String? selected}) => {
  'id': 'dismiss-choice',
  'state': state,
  'selected': selected,
  'expires_at': DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch / 1000,
  'cancel_label': '保留提案',
  'confirm_label': '確認放棄',
};

void main() {
  test('server labels survive decoding and history serialization', () {
    final parsed = AyueChatChoice.tryParse(choice())!;
    expect(parsed.confirmLabel, '確認放棄');
    expect(parsed.cancelLabel, '保留提案');
    expect(AyueChatChoice.tryParse(parsed.toJson())!.cancelLabel, '保留提案');
    final legacy = AyueChatChoice.tryParse({'id': 'legacy', 'state': 'pending'})!;
    expect(legacy.confirmLabel, '確認');
    expect(legacy.cancelLabel, '取消');
    expect(legacy.toJson().containsKey('confirm_label'), isFalse);
    final malformed = AyueChatChoice.tryParse({
      ...choice(), 'confirm_label': List.filled(30, '字').join(), 'cancel_label': {'not': 'text'},
    })!;
    expect(malformed.confirmLabel, '確認');
    expect(malformed.cancelLabel, '取消');
  });

  testWidgets('keep proposal sends cancel, abandon sends confirm, terminal labels stay explicit', (tester) async {
    final actions = <String>[];
    Widget host(Map<String, dynamic> data) => MaterialApp(home: Scaffold(body: Center(
      child: SizedBox(width: 160, child: ChatChoiceControls(
        rawChoice: data,
        onSelected: (id, action) async => actions.add('$id:$action'),
      )),
    )));
    await tester.pumpWidget(host(choice()));
    expect(find.text('保留提案'), findsOneWidget);
    expect(find.text('確認放棄'), findsOneWidget);
    expect(find.text('取消'), findsNothing);
    await tester.tap(find.text('保留提案'));
    await tester.pump();
    expect(actions, ['dismiss-choice:cancel']);
    await tester.tap(find.text('確認放棄'));
    await tester.pump();
    expect(actions.last, 'dismiss-choice:confirm');

    await tester.pumpWidget(host(choice(state: 'cancelled', selected: 'cancel')));
    expect(find.text('已選擇：保留提案'), findsOneWidget);
    expect(find.text('已選擇：取消'), findsNothing);
    await tester.pumpWidget(host(choice(state: 'confirmed', selected: 'confirm')));
    expect(find.text('已選擇：確認放棄'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
