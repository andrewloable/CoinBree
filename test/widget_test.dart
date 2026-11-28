import 'package:coinbree/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('app starts and shows its name', (tester) async {
    await tester.pumpWidget(const CoinBreeApp());
    expect(find.text('CoinBree'), findsOneWidget);
  });
}
