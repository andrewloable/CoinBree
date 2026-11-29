import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  testWidgets('app starts and shows its name', (tester) async {
    final s = (await tester.runAsync(testServices))!;
    await tester.pumpWidget(testApp(s));
    await tester.pump();
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.title, 'CoinBree');
    expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
    await closeApp(tester, s);
  });
}
