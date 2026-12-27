import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
    @IBOutlet weak var settingsMenuItem: NSMenuItem!
    private var statusItem: NSStatusItem?
    private var statusChannel: FlutterMethodChannel?
    var launched = false;
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
      dummy_method_to_enforce_bundling()
    // https://github.com/leanflutter/window_manager/issues/214
    return false
  }
    
    override func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        if (launched) {
            handle_applicationShouldOpenUntitledFile();
        }
        return true
    }
    
    override func applicationDidFinishLaunching(_ aNotification: Notification) {
        launched = true;
        NSApplication.shared.activate(ignoringOtherApps: true);
        guard let controller = mainFlutterWindow?.contentViewController as? FlutterViewController else { return }
        let channel = FlutterMethodChannel(name: "me.aluvien.miaodesk/status-menu",
                                           binaryMessenger: controller.engine.binaryMessenger)
        statusChannel = channel
        channel.setMethodCallHandler { [weak self] call, result in
            guard call.method == "install", let labels = call.arguments as? [String: String] else {
                result(FlutterMethodNotImplemented)
                return
            }
            let installed = self?.installStatusMenu(labels) ?? false
            if installed {
                self?.settingsMenuItem.target = self
                self?.settingsMenuItem.action = #selector(AppDelegate.showSettings)
            }
            result(installed)
        }
    }

    private func installStatusMenu(_ labels: [String: String]) -> Bool {
        guard !CommandLine.arguments.contains("--no-server"),
              !CommandLine.arguments.contains("--quick_support") else { return false }
        let item = statusItem ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let button = item.button else { return false }
        if #available(macOS 11.0, *) {
            button.image = NSImage(systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "MiaoDesk")
        }
        if button.image == nil { button.title = "M" }
        button.toolTip = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        let menu = NSMenu()
        func add(_ key: String, _ action: Selector, shortcut: String = "") {
            guard let title = labels[key] else { return }
            menu.addItem(withTitle: title, action: action, keyEquivalent: shortcut).target = self
        }
        add("show", #selector(showMainWindow))
        add("security", #selector(showSecurity))
        add("help", #selector(showHelpPage))
        menu.addItem(.separator())
        add("quit", #selector(quitApp), shortcut: "q")
        item.menu = menu
        statusItem = item
        return true
    }

    @objc private func showMainWindow() {
        statusChannel?.invokeMethod("show", arguments: nil)
    }

    @objc private func showSettings() {
        NSApp.activate(ignoringOtherApps: true)
        statusChannel?.invokeMethod("settings", arguments: nil)
    }

    @objc private func showSecurity() {
        NSApp.activate(ignoringOtherApps: true)
        statusChannel?.invokeMethod("security", arguments: nil)
    }

    @objc private func showHelpPage() {
        if let url = URL(string: "https://github.com/aluvien/MiaoDesk/issues") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard statusItem != nil else { return true }
        showMainWindow()
        return false
    }
}
