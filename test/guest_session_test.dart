import 'package:flutter_test/flutter_test.dart';
import 'support/guest_checks.dart' as checks;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  checks.registerGuestChecks();
  for (final entry in checks.guestChecks.entries) {
    test(entry.key, entry.value);
  }
}
