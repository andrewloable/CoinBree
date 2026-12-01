enum CloseAction { quit, hide, explainThenHide, hideAndSay }

/// What closing the window does. A linked desktop keeps running in the menu
/// bar so the other devices can sync with it; the first time, it says so.
/// With no tray to find it in, it says so every time.
CloseAction decideOnClose({
  required bool isDesktop,
  required bool linked,
  required bool keepRunning,
  required bool explained,
  required bool hasTray,
}) {
  if (!isDesktop || !linked || !keepRunning) return CloseAction.quit;
  if (!hasTray) return CloseAction.hideAndSay;
  return explained ? CloseAction.hide : CloseAction.explainThenHide;
}

/// Whether the desktop draws tray icons. The app cannot ask, so stock GNOME
/// (which draws none) is recognised by name, unless the user has a tray
/// extension and sets COINBREE_TRAY=1.
bool desktopHasTray({
  required String operatingSystem,
  required Map<String, String> environment,
}) => switch (operatingSystem) {
  'macos' || 'windows' => true,
  'linux' =>
    environment['COINBREE_TRAY'] == '1' ||
        !(environment['XDG_CURRENT_DESKTOP'] ?? '').toLowerCase().contains(
          'gnome',
        ),
  _ => false,
};
