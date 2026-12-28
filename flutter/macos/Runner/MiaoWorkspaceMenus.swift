import Cocoa
import FlutterMacOS

final class MiaoWorkspaceMenus: NSObject {
    private weak var controller: FlutterViewController?
    private let channel: FlutterMethodChannel
    private var activeMenu: NSMenu?
    private var selectedID = ""

    init(controller: FlutterViewController) {
        self.controller = controller
        channel = FlutterMethodChannel(
            name: "me.aluvien.miaodesk/workspace-menus",
            binaryMessenger: controller.engine.binaryMessenger
        )
        super.init()
        channel.setMethodCallHandler { [weak self] call, result in
            guard call.method == "show" else {
                result(FlutterMethodNotImplemented)
                return
            }
            guard let self = self else {
                result(nil)
                return
            }
            self.show(call.arguments, result: result)
        }
    }

    private func show(_ arguments: Any?, result: @escaping FlutterResult) {
        guard Thread.isMainThread,
              activeMenu == nil,
              let view = controller?.view,
              let window = view.window, window.isVisible,
              let args = arguments as? [String: Any],
              let x = (args["x"] as? NSNumber)?.doubleValue, x.isFinite,
              let y = (args["y"] as? NSNumber)?.doubleValue, y.isFinite,
              let items = args["items"] as? [[String: Any]], !items.isEmpty else {
            result(nil)
            return
        }

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.minimumWidth = 140
        for item in items {
            guard let id = item["id"] as? String, !id.isEmpty else {
                result(nil)
                return
            }
            if id == "separator" {
                menu.addItem(.separator())
                continue
            }
            guard let title = item["title"] as? String,
                  let enabled = item["enabled"] as? Bool else {
                result(nil)
                return
            }
            let entry = NSMenuItem(title: title, action: #selector(selectItem(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = id
            entry.isEnabled = enabled
            if #available(macOS 14.4, *), let subtitle = item["subtitle"] as? String, !subtitle.isEmpty {
                entry.subtitle = subtitle
            }
            if #available(macOS 11.0, *), let symbol = symbolName(for: id),
               let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
                let configuration = NSImage.SymbolConfiguration(pointSize: 16, weight: .light)
                let configured = image.withSymbolConfiguration(configuration) ?? image
                if ["lock", "settings", "help", "about", "update"].contains(id) {
                    // Use the leading state column for these non-toggle actions to avoid
                    // a second icon gutter. SF Symbols include padding around the ink.
                    let icon = NSImage(size: NSSize(width: 15, height: 16), flipped: false) { _ in
                        configured.draw(in: NSRect(x: -1, y: 0, width: 16, height: 16))
                        return true
                    }
                    icon.isTemplate = true
                    entry.offStateImage = icon
                } else if ["refresh", "rename", "delete"].contains(id) {
                    // Keep the native menu's row height and compensate for SF Symbols' internal padding.
                    let icon = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
                        if id == "refresh" {
                            let path = NSBezierPath()
                            path.appendArc(withCenter: NSPoint(x: 7, y: 8), radius: 5.8,
                                           startAngle: -38, endAngle: 0, clockwise: true)
                            path.move(to: NSPoint(x: 10.5, y: 10))
                            path.line(to: NSPoint(x: 12.8, y: 7.3))
                            path.line(to: NSPoint(x: 15, y: 10))
                            path.lineWidth = 1.15
                            path.lineCapStyle = .round
                            path.lineJoinStyle = .round
                            NSColor.black.setStroke()
                            path.stroke()
                        } else {
                            let side: CGFloat = id == "rename" ? 14 : 16
                            let inset = (16 - side) / 2
                            configured.draw(in: NSRect(x: inset, y: inset, width: side, height: side))
                        }
                        return true
                    }
                    icon.isTemplate = true
                    entry.image = icon
                } else {
                    entry.image = configured
                }
                #if compiler(>=6.4)
                if #available(macOS 27.0, *) { entry.preferredImageVisibility = .visible }
                #endif
            }
            menu.addItem(entry)
        }
        guard menu.items.contains(where: { !$0.isSeparatorItem }) else {
            result(nil)
            return
        }

        menu.update()
        let point = NSPoint(x: x, y: view.isFlipped ? y : view.bounds.height - y)
        let screenPoint = window.convertPoint(toScreen: view.convert(point, to: nil))
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(screenPoint) }) ?? window.screen else {
            result(nil)
            return
        }
        let visible = screen.visibleFrame
        let size = menu.size
        let left = min(max(screenPoint.x - size.width / 2, visible.minX), max(visible.minX, visible.maxX - size.width))
        // AppKit anchors the first row inside the menu's five-point inset.
        let top = min(max(screenPoint.y - 5, visible.minY + size.height), visible.maxY)
        let anchorX = view.userInterfaceLayoutDirection == .rightToLeft ? left + size.width : left
        let location = view.convert(window.convertPoint(fromScreen: NSPoint(x: anchorX, y: top)), from: nil)

        activeMenu = menu
        selectedID = ""
        let center = NotificationCenter.default
        let closeObserver = center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            menu.cancelTracking()
        }
        let inactiveObserver = center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            menu.cancelTracking()
        }
        let timeout = Timer(timeInterval: 60, repeats: false) { _ in menu.cancelTracking() }
        RunLoop.main.add(timeout, forMode: .eventTracking)
        RunLoop.main.add(timeout, forMode: .common)
        _ = menu.popUp(positioning: nil, at: location, in: view)
        timeout.invalidate()
        center.removeObserver(closeObserver)
        center.removeObserver(inactiveObserver)
        activeMenu = nil
        result(selectedID)
    }

    @objc private func selectItem(_ sender: NSMenuItem) {
        selectedID = sender.representedObject as? String ?? ""
    }

    private func symbolName(for id: String) -> String? {
        switch id {
        case "refresh": return "arrow.clockwise"
        case "rename": return "pencil"
        case "delete": return "trash"
        case "lock": return "lock"
        case "settings": return "gearshape"
        case "help": return "questionmark.bubble"
        case "about": return "info.circle"
        case "update": return "arrow.up.circle"
        case "manage": return "slider.horizontal.3"
        case "status": return "circle"
        default: return nil
        }
    }
}
