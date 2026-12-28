import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
    @IBOutlet weak var settingsMenuItem: NSMenuItem!
    private let restoreSettingsKey = "MiaoDeskReopenGeneralSettings"
    static let settingsWindowID = NSUserInterfaceItemIdentifier("MiaoDeskSettingsWindow")
    private var statusItem: NSStatusItem?
    private var statusChannel: FlutterMethodChannel?
    private var workspaceMenus: MiaoWorkspaceMenus?
    private var profilePopover: MiaoProfilePopover?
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
        workspaceMenus = MiaoWorkspaceMenus(controller: controller)
        profilePopover = MiaoProfilePopover(controller: controller)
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
                self?.installKeepWindows(labels["keepWindows"])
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

    private func installKeepWindows(_ title: String?) {
        guard let title, let menu = settingsMenuItem.menu,
              let index = menu.items.firstIndex(where: { $0.action == #selector(NSApplication.terminate(_:)) }),
              !menu.items.contains(where: { $0.keyEquivalent == "q" && $0.isAlternate }) else { return }
        let item = NSMenuItem(title: title, action: #selector(quitKeepingWindows), keyEquivalent: "q")
        item.target = self
        item.keyEquivalentModifierMask = [.command, .option]
        item.isAlternate = true
        menu.insertItem(item, at: index + 1)
        if UserDefaults.standard.bool(forKey: restoreSettingsKey) {
            UserDefaults.standard.removeObject(forKey: restoreSettingsKey)
            DispatchQueue.main.async { [weak self] in self?.showSettings() }
        }
    }

    @objc private func quitKeepingWindows() {
        // Only the existence of the settings window survives. Never restore sessions or editors.
        let reopen = NSApp.windows.contains { $0.identifier == Self.settingsWindowID && $0.isVisible }
        UserDefaults.standard.set(reopen, forKey: restoreSettingsKey)
        NSApp.terminate(nil)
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
