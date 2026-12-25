import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/home/sentry_consent_dialog.dart';

void main() {
  test('automatic Sentry consent prompt is disabled for release builds', () {
    expect(SentryConsentDialog.shouldAutoShow(debugMode: false), isFalse);
  });

  test(
    'debug builds keep the prompt so existing dialog tests remain covered',
    () {
      expect(SentryConsentDialog.shouldAutoShow(debugMode: true), isTrue);
    },
  );
}
