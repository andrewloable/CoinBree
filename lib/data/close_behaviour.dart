enum CloseAction { quit, hide, explainThenHide }

/// What closing the window does. A linked desktop keeps running in the menu
/// bar so the other devices can sync with it; the first time, it says so.
CloseAction decideOnClose({
  required bool isDesktop,
  required bool linked,
  required bool keepRunning,
  required bool explained,
}) {
  if (!isDesktop || !linked || !keepRunning) return CloseAction.quit;
  return explained ? CloseAction.hide : CloseAction.explainThenHide;
}
