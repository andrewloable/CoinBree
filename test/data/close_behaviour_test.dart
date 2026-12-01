import 'package:coinbree/data/close_behaviour.dart';
import 'package:flutter_test/flutter_test.dart';

CloseAction decide({
  bool isDesktop = true,
  bool linked = true,
  bool keepRunning = true,
  bool explained = true,
  bool hasTray = true,
}) => decideOnClose(
  isDesktop: isDesktop,
  linked: linked,
  keepRunning: keepRunning,
  explained: explained,
  hasTray: hasTray,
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

  group('desktopHasTray', () {
    bool tray(String os, [Map<String, String> env = const {}]) =>
        desktopHasTray(operatingSystem: os, environment: env);

    test('macOS and Windows have a tray', () {
      expect(tray('macos'), isTrue);
      expect(tray('windows'), isTrue);
    });

    test('Linux with GNOME has none', () {
      for (final d in ['ubuntu:GNOME', 'GNOME', 'gnome']) {
        expect(tray('linux', {'XDG_CURRENT_DESKTOP': d}), isFalse, reason: d);
      }
    });

    test('Linux with KDE, XFCE or an unset variable has one', () {
      expect(tray('linux', {'XDG_CURRENT_DESKTOP': 'KDE'}), isTrue);
      expect(tray('linux', {'XDG_CURRENT_DESKTOP': 'XFCE'}), isTrue);
      expect(tray('linux'), isTrue);
    });

    test('COINBREE_TRAY=1 says there is one, even on GNOME', () {
      expect(
        tray('linux', {'XDG_CURRENT_DESKTOP': 'GNOME', 'COINBREE_TRAY': '1'}),
        isTrue,
      );
      expect(
        tray('linux', {'XDG_CURRENT_DESKTOP': 'GNOME', 'COINBREE_TRAY': '0'}),
        isFalse,
      );
    });

    test('an unknown system has none', () {
      expect(tray('fuchsia'), isFalse);
      expect(tray('android'), isFalse);
    });
  });

  test('a linked desktop with no tray hides and says so, every time', () {
    for (final explained in [true, false]) {
      expect(
        decide(hasTray: false, explained: explained),
        CloseAction.hideAndSay,
      );
    }
  });

  test('a linked desktop with a tray behaves as before', () {
    expect(decide(explained: false), CloseAction.explainThenHide);
    expect(decide(), CloseAction.hide);
  });

  test('quitting is unchanged with or without a tray', () {
    for (final hasTray in [true, false]) {
      expect(decide(linked: false, hasTray: hasTray), CloseAction.quit);
      expect(decide(isDesktop: false, hasTray: hasTray), CloseAction.quit);
      expect(decide(keepRunning: false, hasTray: hasTray), CloseAction.quit);
    }
  });
}
