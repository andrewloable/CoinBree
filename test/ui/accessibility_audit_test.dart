// Every screen in light and dark on a 390 × 844 phone, with real fonts:
// tap targets of 48 × 48 (Android) and 44 × 44 (iOS), a label for every
// tappable thing, and text contrast to WCAG AA.
import 'package:flutter_test/flutter_test.dart';

import '../support/test_app.dart';
import 'support/real_fonts.dart';
import 'support/screens.dart';

void main() {
  for (final screen in auditScreens) {
    for (final dark in [false, true]) {
      testWidgets('${screen.name} in ${dark ? 'dark' : 'light'}', (
        tester,
      ) async {
        if (!(await tester.runAsync(loadRealFonts) ?? false)) return;
        final handle = tester.ensureSemantics();
        final s = await openAuditScreen(tester, screen, dark: dark);
        try {
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        } finally {
          await closeApp(tester, s);
          handle.dispose();
        }
      });
    }
  }
}
