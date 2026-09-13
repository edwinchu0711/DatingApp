import 'dart:convert';

import 'package:dating_app/widgets/custom_widgets.dart';
import 'package:dating_app/widgets/relationship_date_coordination_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  for (final (mobile, later) in [(false, false), (true, false), (true, true)]) {
    testWidgets(
      'date time menu updates both fields and submitted form mobile=$mobile later=$later',
      (tester) async {
        tester.view.physicalSize = mobile
            ? const Size(390, 844)
            : const Size(1000, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final updates = <Map<String, dynamic>>[];
        await http.runWithClient(
          () async {
            await tester.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  body: RelationshipDateCoordinationCard(
                    currentUserId: 'owner',
                    otherUserId: 'other',
                    metadata: const {
                      'coordination_id': 'date-test',
                      'status': 'active',
                      'revision': 3,
                      'form': {
                        'date': '2026-10-10',
                        'start_time': '19:00',
                        'end_time': '20:00',
                        'activity': '散步',
                      },
                    },
                    description: '測試約會',
                    onChanged: () async {},
                  ),
                ),
              ),
            );
            await tester.tap(find.text('編輯安排'));
            await tester.pumpAndSettle();
            final fields = find.byType(OtterDropdownField<int>);
            await tester.tap(fields.first);
            await tester.pumpAndSettle();
            final menu = find.byType(ListView).last;
            final separators = find.descendant(
              of: menu,
              matching: find.byType(Divider),
            );
            expect(separators, findsWidgets);
            for (final divider in tester.widgetList<Divider>(separators)) {
              expect(divider.indent, 14);
              expect(divider.endIndent, 14);
            }
            final clipContainers = tester
                .widgetList<Container>(
                  find.ancestor(of: menu, matching: find.byType(Container)),
                )
                .where((container) => container.clipBehavior == Clip.antiAlias);
            expect(clipContainers, isNotEmpty);
            final startLabel = later ? '20:30' : '00:30';
            final endLabel = later ? '22:00' : '01:00';
            await tester.scrollUntilVisible(
              find.text(startLabel),
              160,
              scrollable: find.byType(Scrollable).last,
            );
            await tester.tap(find.text(startLabel));
            await tester.pumpAndSettle();
            expect(
              tester.widget<OtterDropdownField<int>>(fields.first).value,
              later ? 1230 : 30,
            );
            final displayedStart = find.descendant(
              of: fields.first,
              matching: find.text(startLabel),
            );
            expect(displayedStart, findsOneWidget);
            expect(tester.getSize(displayedStart).width, greaterThan(30));
            if (later) {
              expect(
                tester.widget<OtterDropdownField<int>>(fields.last).value,
                1290,
              );
            }
            await tester.tap(fields.last);
            await tester.pumpAndSettle();
            await tester.scrollUntilVisible(
              find.text(endLabel),
              160,
              scrollable: find.byType(Scrollable).last,
            );
            await tester.tap(find.text(endLabel));
            await tester.pumpAndSettle();
            expect(
              tester.widget<OtterDropdownField<int>>(fields.last).value,
              later ? 1320 : 60,
            );
            final displayedEnd = find.descendant(
              of: fields.last,
              matching: find.text(endLabel),
            );
            expect(displayedEnd, findsOneWidget);
            expect(tester.getSize(displayedEnd).width, greaterThan(30));
            expect(updates, isEmpty);
            await tester.tap(find.text('儲存'));
            await tester.pumpAndSettle();
            expect(updates, hasLength(1));
            expect(updates.single['form']['start_time'], startLabel);
            expect(updates.single['form']['end_time'], endLabel);
            expect(updates.single['revision'], 3);
            await tester.pumpWidget(const SizedBox.shrink());
          },
          () => MockClient((request) async {
            if (request.url.path.endsWith('/date/update')) {
              updates.add(jsonDecode(request.body) as Map<String, dynamic>);
            }
            return http.Response(
              '{"status":"success"}',
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
        );
      },
    );
  }
}
