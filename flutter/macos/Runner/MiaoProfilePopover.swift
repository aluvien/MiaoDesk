import Cocoa
import FlutterMacOS

final class MiaoProfilePopover: NSObject, NSPopoverDelegate {
    private weak var controller: FlutterViewController?
    private let channel: FlutterMethodChannel
    private let popover = NSPopover()
    private var completion: FlutterResult?
    private var escapeMonitor: Any?
    private var action = "dismissed"

    init(controller: FlutterViewController) {
        self.controller = controller
        channel = FlutterMethodChannel(name: "miao/profile_popover",
                                       binaryMessenger: controller.engine.binaryMessenger)
        super.init()
        popover.behavior = .transient
        popover.delegate = self
        channel.setMethodCallHandler { [weak self] call, result in
            guard let self = self else { return result(FlutterMethodNotImplemented) }
            switch call.method {
            case "show":
                self.show(call.arguments as? [String: Any], result: result)
            case "update":
                if #available(macOS 11.0, *), let data = call.arguments as? [String: Any],
                   let content = self.popover.contentViewController?.view as? ProfileView {
                    content.update(data)
                }
                result(nil)
            case "close":
                self.dismiss()
                result(nil)
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    deinit {
        channel.setMethodCallHandler(nil)
        stopObserving()
    }

    private func startObserving(_ window: NSWindow) {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(windowUnavailable),
            name: NSApplication.didResignActiveNotification, object: nil)
        for name in [NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification] {
            center.addObserver(self, selector: #selector(windowUnavailable), name: name, object: window)
        }
        for name in [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(windowUnavailable),
                name: name, object: nil)
        }
        // Flutter may still be the first responder while the popover is visible.
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak window] event in
            guard let self = self, self.popover.isShown, event.charactersIgnoringModifiers == "\u{1b}",
                  let source = event.window,
                  source === window || source === self.popover.contentViewController?.view.window else {
                return event
            }
            self.dismiss()
            return nil
        }
    }

    private func stopObserving() {
        if let monitor = escapeMonitor {
            NSEvent.removeMonitor(monitor)
            escapeMonitor = nil
        }
        // Removing every observer also drops AppKit's popoverDidClose delegate callback.
        for name in [NSApplication.didResignActiveNotification, NSWindow.willCloseNotification,
                     NSWindow.didMiniaturizeNotification] {
            NotificationCenter.default.removeObserver(self, name: name, object: nil)
        }
        for name in [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification] {
            NSWorkspace.shared.notificationCenter.removeObserver(self, name: name, object: nil)
        }
    }

    private func show(_ data: [String: Any]?, result: @escaping FlutterResult) {
        guard completion == nil else { return result("dismissed") }
        guard #available(macOS 11.0, *), Thread.isMainThread, let data = data,
              let x = (data["x"] as? NSNumber)?.doubleValue,
              let y = (data["y"] as? NSNumber)?.doubleValue,
              x.isFinite, y.isFinite, let host = controller?.view,
              let window = host.window, window.isVisible else { return result("unavailable") }
        let bottom = y - 2
        let anchor = NSRect(x: host.bounds.minX + x - 16,
                            y: host.isFlipped ? host.bounds.minY + bottom - 32 : host.bounds.maxY - bottom,
                            width: 32, height: 32)
        guard host.visibleRect.intersects(anchor) else { return result("unavailable") }
        let content = ProfileView()
        content.update(data)
        content.avatar.target = self
        content.avatar.action = #selector(edit)
        content.logout.target = self
        content.logout.action = #selector(logOut)
        let viewController = NSViewController()
        viewController.view = content
        popover.contentViewController = viewController
        popover.contentSize = content.bounds.size
        completion = result
        action = "dismissed"
        popover.show(relativeTo: anchor, of: host, preferredEdge: host.isFlipped ? .maxY : .minY)
        if popover.isShown {
            startObserving(window)
        } else {
            finish("unavailable")
        }
    }

    @objc private func edit() {
        action = "edit"
        popover.close()
    }

    @objc private func logOut() {
        action = "logout"
        popover.close()
    }

    @objc private func windowUnavailable(_ notification: Notification) {
        dismiss()
    }

    private func dismiss() {
        guard completion != nil else { return }
        action = "dismissed"
        popover.close()
    }

    func popoverDidClose(_ notification: Notification) {
        finish(action)
    }

    private func finish(_ response: String) {
        stopObserving()
        let result = completion
        completion = nil
        popover.contentViewController = nil
        result?(response)
    }
}

@available(macOS 11.0, *)
private final class ProfileView: NSView {
    let avatar = NSButton(frame: NSRect(x: 94, y: 141, width: 52, height: 52))
    let logout = NSButton(frame: NSRect(x: 200, y: 180, width: 32, height: 32))
    private let name = NSTextField(labelWithString: "")
    private let vip = NSTextField(labelWithString: "VIP")
    private let membership = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private let online = NSTextField(labelWithString: "")

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 218))
        for button in [avatar, logout] {
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.setButtonType(.momentaryChange)
            addSubview(button)
        }
        avatar.wantsLayer = true
        avatar.layer?.cornerRadius = 26
        avatar.layer?.masksToBounds = true
        avatar.layer?.backgroundColor = NSColor(srgbRed: 0.81, green: 0.87, blue: 1, alpha: 1).cgColor
        avatar.layer?.borderWidth = 1.4
        avatar.layer?.borderColor = NSColor.systemBlue.withAlphaComponent(0.7).cgColor
        logout.image = NSImage(systemSymbolName: "rectangle.portrait.and.arrow.right",
                               accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 16, weight: .regular))
        if logout.image == nil {
            logout.image = NSImage(systemSymbolName: "arrow.right.square", accessibilityDescription: nil)
        }
        logout.contentTintColor = .secondaryLabelColor

        let ticket = NSView(frame: NSRect(x: 8, y: 44, width: 224, height: 52))
        ticket.wantsLayer = true
        let gradient = CAGradientLayer()
        gradient.frame = ticket.bounds
        gradient.colors = [NSColor(srgbRed: 0.98, green: 0.87, blue: 0.63, alpha: 1).cgColor,
                           NSColor(srgbRed: 1, green: 0.96, blue: 0.82, alpha: 1).cgColor,
                           NSColor(srgbRed: 0.97, green: 0.86, blue: 0.61, alpha: 1).cgColor]
        gradient.startPoint = CGPoint(x: 0, y: 0)
        gradient.endPoint = CGPoint(x: 1, y: 0.4)
        gradient.cornerRadius = 5
        gradient.borderWidth = 0.75
        gradient.borderColor = NSColor(srgbRed: 0.86, green: 0.73, blue: 0.51, alpha: 1).cgColor
        let stripes = CGMutablePath()
        for x in stride(from: CGFloat(94), through: 216, by: 14) {
            stripes.move(to: CGPoint(x: x, y: 52))
            stripes.addLine(to: CGPoint(x: x + 104, y: 0))
        }
        let detail = CAShapeLayer()
        detail.frame = gradient.bounds
        detail.path = stripes
        detail.strokeColor = NSColor(srgbRed: 1, green: 0.74, blue: 0.25, alpha: 0.18).cgColor
        detail.lineWidth = 0.75
        gradient.masksToBounds = true
        gradient.addSublayer(detail)
        ticket.layer?.addSublayer(gradient)
        addSubview(ticket)

        for label in [name, vip, membership, status, online] {
            label.lineBreakMode = .byTruncatingTail
            label.maximumNumberOfLines = 1
            addSubview(label)
        }
        name.font = .systemFont(ofSize: 16, weight: .semibold)
        name.alignment = .center
        vip.font = .systemFont(ofSize: 10, weight: .semibold)
        vip.textColor = NSColor(srgbRed: 0.54, green: 0.34, blue: 0.02, alpha: 1)
        vip.alignment = .center
        vip.wantsLayer = true
        vip.layer?.cornerRadius = 7
        vip.layer?.backgroundColor = NSColor(srgbRed: 1, green: 0.94, blue: 0.76, alpha: 1).cgColor
        membership.frame = NSRect(x: 18, y: 68, width: 204, height: 19)
        membership.font = .systemFont(ofSize: 14, weight: .medium)
        membership.textColor = NSColor(white: 0.13, alpha: 1)
        status.frame = NSRect(x: 18, y: 50, width: 204, height: 16)
        status.font = .systemFont(ofSize: 12)
        status.textColor = NSColor(srgbRed: 0.39, green: 0.32, blue: 0.21, alpha: 1)
        online.frame = NSRect(x: 8, y: 14, width: 224, height: 18)
        online.alignment = .center
        online.lineBreakMode = .byTruncatingMiddle
        online.textColor = .secondaryLabelColor
    }

    required init?(coder: NSCoder) { return nil }

    func update(_ data: [String: Any]) {
        name.stringValue = data["name"] as? String ?? ""
        vip.isHidden = data["vip"] as? Bool != true
        let badgeWidth: CGFloat = vip.isHidden ? 0 : 36
        // Measure the text independently of the field's previous frame and reserve its insets.
        let width = min(216 - badgeWidth, ceil(name.attributedStringValue.size().width) + 8)
        let x = floor(min((240 - width) / 2, 228 - width - badgeWidth))
        name.frame = NSRect(x: x, y: 108, width: width, height: 21)
        vip.frame = NSRect(x: x + width + 5, y: 111, width: 31, height: 15)
        membership.stringValue = data["membership"] as? String ?? ""
        status.stringValue = data["status"] as? String ?? ""
        online.stringValue = data["online"] as? String ?? ""
        online.font = .systemFont(ofSize: 12)
        if online.intrinsicContentSize.width > online.frame.width {
            online.font = .systemFont(ofSize: 11)
        }
        for (button, key) in [(avatar, "edit"), (logout, "logout")] {
            button.toolTip = data[key] as? String
            button.setAccessibilityLabel(button.toolTip)
        }
        if let bytes = data["avatar"] as? FlutterStandardTypedData,
           let image = NSImage(data: bytes.data) {
            avatar.imageScaling = .scaleProportionallyUpOrDown
            avatar.image = image
        } else {
            avatar.imageScaling = .scaleNone
            avatar.contentTintColor = .systemBlue
            avatar.image = NSImage(systemSymbolName: "person.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 35, weight: .regular))
        }
    }
}
