import 'package:integration_test/integration_test.dart';
import '../test/voice_date_planner_test.dart' as planning;
import 'voice_status_native_test.dart' as status;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  planning.main();
  status.main();
}
