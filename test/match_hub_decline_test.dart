import 'dart:convert';

import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'match_hub_inbox_test.dart' as fixtures;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final choice in ['先不拒絕', '只婉拒，不記錄', '記錄原因並婉拒']) {
    testWidgets('Hub decline asks for optional reasons: $choice', (tester) async {
      final calls = <Map<String, dynamic>>[];
      final card = {
        ...fixtures.invitation('person'),
        'decline_reason_options': ['個性：外向健談'],
      };
      final api = AyueV3ApiService(client: MockClient((request) async {
        if (request.method == 'POST') {
          calls.add(jsonDecode(request.body) as Map<String, dynamic>);
          return fixtures.response({'status': 'success', 'new_status': 'declined', 'revision': 1});
        }
        if (request.url.path.endsWith('/status')) {
          return fixtures.response({'hub_room_id': 'ai_room::owner::match_hub', 'hub_cards': [card]});
        }
        return fixtures.response({'messages': []});
      }));
      await fixtures.showHub(tester, api);
      await tester.ensureVisible(find.text('先不用'));
      await tester.tap(find.text('先不用'));
      // The card intentionally stays busy while its modal is open.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('要記住這次婉拒的原因嗎？'), findsOneWidget);
      expect(calls, isEmpty);
      if (choice == '記錄原因並婉拒') {
        await tester.tap(find.byType(CheckboxListTile));
        await tester.pump();
      }
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
      if (choice == '先不拒絕') {
        expect(calls, isEmpty);
      } else {
        expect(calls, hasLength(1));
        expect(calls.single['action'], 'decline');
        expect(calls.single['explicit_reasons'] ?? [], choice == '記錄原因並婉拒' ? ['個性：外向健談'] : []);
        expect(calls.single['expected_revision'], 0);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      api.dispose();
    });
  }
}
