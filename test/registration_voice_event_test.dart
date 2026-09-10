import 'package:dating_app/services/registration_voice_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'voice event parses typed patch values without exposing unknown data',
    () {
      final event = RegistrationVoiceEvent.fromJson({
        'type': 'form_patch',
        'base_revision': 3,
        'revision': 4,
        'changes': {'nickname': '小歌'},
        'rejected': [
          {'field': 'age', 'code': 'age_out_of_range'},
        ],
        'warnings': ['password_spoken'],
      });

      expect(event.type, 'form_patch');
      expect(event.baseRevision, 3);
      expect(event.revision, 4);
      expect(event.changes, {'nickname': '小歌'});
      expect(event.rejected.single['field'], 'age');
      expect(event.warnings, ['password_spoken']);
    },
  );
}
