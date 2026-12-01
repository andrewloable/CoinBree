import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // A second copy started from the program file asks this one to bring
    // the first copy forward, then exits (lib/sync/instance_activation.dart).
    let instanceChannel = FlutterMethodChannel(
      name: "coinbree/instance",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    instanceChannel.setMethodCallHandler { call, result in
      guard call.method == "activateOther" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let me = ProcessInfo.processInfo.processIdentifier
      guard let id = Bundle.main.bundleIdentifier,
        let other = NSRunningApplication.runningApplications(withBundleIdentifier: id)
          .first(where: { $0.processIdentifier != me })
      else {
        result(nil)
        return
      }
      other.unhide()
      other.activate(options: [.activateAllWindows])
      // macOS ignores activate() from an app that is not itself active, as
      // this just-started copy is not. Opening the running app's bundle
      // through LaunchServices brings it forward the way a Dock click does.
      guard let url = other.bundleURL else {
        result(nil)
        return
      }
      let config = NSWorkspace.OpenConfiguration()
      config.activates = true
      NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in
        DispatchQueue.main.async { result(nil) }
      }
    }

    super.awakeFromNib()
  }
}
