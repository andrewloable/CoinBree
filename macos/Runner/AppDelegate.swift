import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // A linked Mac keeps running in the menu bar when its window is closed
  // (lib/ui/desktop/home_base.dart decides; an unlinked one quits from Dart).
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  // A click on the Dock icon, or a second launch (which opens this app's
  // bundle), shows the hidden window again.
  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !flag {
      mainFlutterWindow?.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
    }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
