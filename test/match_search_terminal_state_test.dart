import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('terminal status overrides a stale 65 percent checkpoint', () {
    for (final status in [
      'failed',
      'no_candidates',
      'cancelled',
      'stale',
      'completed',
    ]) {
      final result = AyueMatchStatus.fromJson({
        'search': {
          'status': status,
          'step': '',
          'progress_percent': 65,
          'cancellable': false,
        },
        'status_snapshot': {'state': status, 'is_terminal': true},
      });
      expect(result.search.isRunning, isFalse);
      expect(result.search.cancellable, isFalse);
      expect(result.statusSnapshot['is_terminal'], isTrue);
    }
  });

  test(
    'batch evaluations remain one active search until its terminal result',
    () {
      for (final step in [
        'vector_search',
        'candidate_qualification',
        'matchmaker_request',
        'matchmaker_response',
      ]) {
        final state = AyueMatchSearchState.fromJson({
          'status': 'running',
          'step': step,
          'progress_percent': 65,
          'cancellable': true,
        });
        expect(state.isRunning, isTrue);
        expect(state.cancellable, isTrue);
      }
    },
  );
}
