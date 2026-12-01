import 'package:coinbree/data/close_behaviour.dart';
import 'package:flutter_test/flutter_test.dart';

CloseAction decide({
  bool isDesktop = true,
  bool linked = true,
  bool keepRunning = true,
  bool explained = true,
}) => decideOnClose(
  isDesktop: isDesktop,
  linked: linked,
  keepRunning: keepRunning,
  explained: explained,
);

void main() {
  test('a phone always quits', () {
    for (final linked in [true, false]) {
      for (final explained in [true, false]) {
        expect(
          decide(isDesktop: false, linked: linked, explained: explained),
          CloseAction.quit,
        );
      }
    }
  });

  test('an unlinked desktop quits', () {
    expect(decide(linked: false), CloseAction.quit);
    expect(decide(linked: false, explained: false), CloseAction.quit);
  });

  test('a linked desktop with the setting off quits', () {
    expect(decide(keepRunning: false, explained: false), CloseAction.quit);
  });

  test('the first close on a linked desktop explains, then hides', () {
    expect(decide(explained: false), CloseAction.explainThenHide);
  });

  test('later closes hide', () {
    expect(decide(), CloseAction.hide);
  });
}
