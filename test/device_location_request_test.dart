import 'dart:convert';

import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/device_location_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'public Ayue sends precise location only in the current request',
    () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response.bytes(
          utf8.encode(
            '${jsonEncode({
              'type': 'final',
              'response': {'reply': '完成'},
            })}\n',
          ),
          200,
        );
      });
      final service = AyueV3ApiService(
        baseUrl: 'http://example.test',
        client: client,
      );
      final location = DeviceLocationSnapshot(
        latitude: 22.626,
        longitude: 120.286,
        accuracyM: 12,
        capturedAt: DateTime.utc(2026, 9, 5, 6),
        city: '高雄市',
        district: '鹽埕區',
        road: '大勇路',
      );

      await service
          .streamPublicMessage(
            userId: 'owner',
            message: '附近咖啡',
            deviceLocation: location,
          )
          .toList();
      final body = jsonDecode(captured.body) as Map<String, dynamic>;

      expect(body['device_location']['latitude'], 22.626);
      expect(body['device_location']['display_name'], '高雄市鹽埕區大勇路');
      expect(captured.headers['X-Ayue-Stream-Tokens'], 'v1');
    },
  );
}
