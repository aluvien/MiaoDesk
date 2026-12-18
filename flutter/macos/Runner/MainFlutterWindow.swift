import Cocoa
import Security
import ImageIO
import AVFoundation
import FlutterMacOS
import desktop_multi_window
// import bitsdojo_window_macos

import desktop_drop
import device_info_plus
import flutter_custom_cursor
import package_info_plus
import path_provider_foundation
import screen_retriever
import sqflite
// import tray_manager
import uni_links_desktop
import url_launcher_macos
import wakelock_plus
import window_manager
import window_size
import texture_rgba_renderer

// Global state for relative mouse mode
// All properties and methods must be accessed on the main thread since they
// interact with NSEvent monitors, CoreGraphics APIs, and Flutter channels.
// Note: We avoid @MainActor to maintain macOS 10.14 compatibility.
class RelativeMouseState {
    static let shared = RelativeMouseState()

    var enabled = false
    var eventMonitor: Any?
    var deltaChannel: FlutterMethodChannel?
    var accumulatedDeltaX: CGFloat = 0
    var accumulatedDeltaY: CGFloat = 0

    private init() {}
}

class MainFlutterWindow: NSWindow {
    private static let fullscreenWorkAreaSizes = NSMapTable<NSWindow, NSValue>(
        keyOptions: [.weakMemory, .objectPointerPersonality],
        valueOptions: .strongMemory
    )
    private static let fullscreenObserver = NotificationCenter.default.addObserver(
        forName: NSWindow.willEnterFullScreenNotification,
        object: nil,
        queue: .main
    ) { notification in
        guard let window = notification.object as? NSWindow,
              let screen = window.screen else {
            return
        }
        fullscreenWorkAreaSizes.setObject(
            NSValue(size: screen.visibleFrame.size),
            forKey: window
        )
    }

    override func awakeFromNib() {
        rustdesk_core_main();
        _ = MainFlutterWindow.fullscreenObserver
        let flutterViewController = FlutterViewController.init()
        let windowFrame = self.frame
        self.contentViewController = flutterViewController
        self.setFrame(windowFrame, display: true)
        // register self method handler
        let registrar = flutterViewController.registrar(forPlugin: "RustDeskPlugin")
        setMethodHandler(registrar: registrar)

        RegisterGeneratedPlugins(registry: flutterViewController)

        FlutterMultiWindowPlugin.setOnWindowCreatedCallback { controller in
            if CommandLine.arguments.contains("--cm"), let panel = controller.view.window {
                panel.level = .floating
                panel.styleMask.remove(.resizable)
                panel.tabbingMode = .disallowed
            }
            // Register the plugin which you want access from other isolate.
            // DesktopLifecyclePlugin.register(with: controller.registrar(forPlugin: "DesktopLifecyclePlugin"))
            // Note: copy below from above RegisterGeneratedPlugins
            self.setMethodHandler(registrar: controller.registrar(forPlugin: "RustDeskPlugin"))
            DesktopDropPlugin.register(with: controller.registrar(forPlugin: "DesktopDropPlugin"))
            DeviceInfoPlusMacosPlugin.register(with: controller.registrar(forPlugin: "DeviceInfoPlusMacosPlugin"))
            FlutterCustomCursorPlugin.register(with: controller.registrar(forPlugin: "FlutterCustomCursorPlugin"))
            FPPPackageInfoPlusPlugin.register(with: controller.registrar(forPlugin: "FPPPackageInfoPlusPlugin"))
            PathProviderPlugin.register(with: controller.registrar(forPlugin: "PathProviderPlugin"))
            SqflitePlugin.register(with: controller.registrar(forPlugin: "SqflitePlugin"))
            // TrayManagerPlugin.register(with: controller.registrar(forPlugin: "TrayManagerPlugin"))
            UniLinksDesktopPlugin.register(with: controller.registrar(forPlugin: "UniLinksDesktopPlugin"))
            UrlLauncherPlugin.register(with: controller.registrar(forPlugin: "UrlLauncherPlugin"))
            WakelockPlusMacosPlugin.register(with: controller.registrar(forPlugin: "WakelockPlusMacosPlugin"))
            WindowSizePlugin.register(with: controller.registrar(forPlugin: "WindowSizePlugin"))
            TextureRgbaRendererPlugin.register(with: controller.registrar(forPlugin: "TextureRgbaRendererPlugin"))
        }

        super.awakeFromNib()
    }

    override public func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
        super.order(place, relativeTo: otherWin)
        hiddenWindowAtLaunch()
    }

    /// Override window theme.
    public func setWindowInterfaceMode(window: NSWindow, themeName: String) {
        window.appearance = NSAppearance(named: themeName == "light" ? .aqua : .darkAqua)
    }

    private func enableNativeRelativeMouseMode(channel: FlutterMethodChannel) -> Bool {
        assert(Thread.isMainThread, "enableNativeRelativeMouseMode must be called on the main thread")
        let state = RelativeMouseState.shared
        if state.enabled {
            // Already enabled: update the channel so this caller receives deltas.
            state.deltaChannel = channel
            return true
        }

        // Dissociate mouse from cursor position - this locks the cursor in place
        // Do this FIRST before setting any state
        let result = CGAssociateMouseAndMouseCursorPosition(0)
        if result != CGError.success {
            NSLog("[RustDesk] Failed to dissociate mouse from cursor position: %d", result.rawValue)
            return false
        }

        // Only set state after CG call succeeds
        state.deltaChannel = channel
        state.accumulatedDeltaX = 0
        state.accumulatedDeltaY = 0

        // Add local event monitor to capture mouse delta.
        // Note: Local event monitors are always called on the main thread,
        // so accessing main-thread-only state is safe here.
        state.eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]) { [weak state] event in
            guard let state = state else { return event }
            // Guard against race: mode may be disabled between weak capture and this check.
            guard state.enabled else { return event }
            let deltaX = event.deltaX
            let deltaY = event.deltaY

            if deltaX != 0 || deltaY != 0 {
                // Accumulate delta (main thread only - NSEvent local monitors always run on main thread)
                state.accumulatedDeltaX += deltaX
                state.accumulatedDeltaY += deltaY

                // Only send if we have integer movement
                let intX = Int(state.accumulatedDeltaX)
                let intY = Int(state.accumulatedDeltaY)

                if intX != 0 || intY != 0 {
                    state.accumulatedDeltaX -= CGFloat(intX)
                    state.accumulatedDeltaY -= CGFloat(intY)

                    // Send delta to Flutter (already on main thread)
                    state.deltaChannel?.invokeMethod("onMouseDelta", arguments: ["dx": intX, "dy": intY])
                }
            }

            return event
        }

        // Check if monitor was created successfully
        if state.eventMonitor == nil {
            NSLog("[RustDesk] Failed to create event monitor for relative mouse mode")
            // Re-associate mouse since we failed
            CGAssociateMouseAndMouseCursorPosition(1)
            state.deltaChannel = nil
            return false
        }

        // Set enabled LAST after everything succeeds
        state.enabled = true
        return true
    }

    private func disableNativeRelativeMouseMode() {
        assert(Thread.isMainThread, "disableNativeRelativeMouseMode must be called on the main thread")
        let state = RelativeMouseState.shared
        if !state.enabled { return }

        state.enabled = false

        // Remove event monitor
        if let monitor = state.eventMonitor {
            NSEvent.removeMonitor(monitor)
            state.eventMonitor = nil
        }

        state.deltaChannel = nil
        state.accumulatedDeltaX = 0
        state.accumulatedDeltaY = 0

        // Re-associate mouse with cursor position (non-blocking with async retry)
        let result = CGAssociateMouseAndMouseCursorPosition(1)
        if result != CGError.success {
            NSLog("[RustDesk] Failed to re-associate mouse with cursor position: %d, scheduling retry...", result.rawValue)
            // Non-blocking retry after 50ms
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                let retryResult = CGAssociateMouseAndMouseCursorPosition(1)
                if retryResult != CGError.success {
                    NSLog("[RustDesk] Retry failed to re-associate mouse: %d. Cursor may remain locked.", retryResult.rawValue)
                }
            }
        }
    }

    private static let sessionQueue = DispatchQueue(label: "me.aluvien.miaodesk.session")

    private nonisolated static func wallpaperThumbnail(_ url: URL) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1024
              ] as CFDictionary),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }

        // Render once per size in sRGB so large source profiles don't consume the JPEG budget.
        let longest = max(image.width, image.height)
        for edge in [512, 448, 384, 320] {
            if edge < 512 && longest <= edge { continue }
            let scale = min(1, Double(edge) / Double(longest))
            let width = max(1, Int((Double(image.width) * scale).rounded()))
            let height = max(1, Int((Double(image.height) * scale).rounded()))
            guard let context = CGContext(data: nil, width: width, height: height,
                    bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { continue }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let scaled = context.makeImage() else { continue }
            let bitmap = NSBitmapImageRep(cgImage: scaled)
            for quality in [0.9, 0.82, 0.74, 0.66, 0.58, 0.5, 0.4, 0.3, 0.2, 0.1] {
                if max(width, height) > 320 && quality < 0.5 { break }
                if let data = bitmap.representation(using: .jpeg, properties: [.compressionFactor: quality]),
                   data.count <= 32768 {
                    return data
                }
            }
        }
        return nil
    }

    public func setMethodHandler(registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "org.rustdesk.rustdesk/host", binaryMessenger: registrar.messenger)
        var originalWindow: (frame: NSRect, level: NSWindow.Level)?
        channel.setMethodCallHandler({
            (call, result) -> Void in
                switch call.method {
                case "readWallpaperThumbnail", "authorizeWallpaperThumbnail":
                    guard let screen = NSScreen.main,
                          let url = NSWorkspace.shared.desktopImageURL(for: screen),
                          url.isFileURL else {
                        result(nil)
                        return
                    }
                    if call.method == "readWallpaperThumbnail" {
                        DispatchQueue.global(qos: .utility).async {
                            let data = Self.wallpaperThumbnail(url)
                            DispatchQueue.main.async {
                                result(data.map { FlutterStandardTypedData(bytes: $0) })
                            }
                        }
                        return
                    }
                    guard registrar.view?.window === self, let message = call.arguments as? String else {
                        result(FlutterMethodNotImplemented)
                        return
                    }
                    let panel = NSOpenPanel()
                    panel.message = message + "\n" + url.lastPathComponent
                    panel.directoryURL = url.deletingLastPathComponent()
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = false
                    panel.beginSheetModal(for: self) { response in
                        guard response == .OK, let selected = panel.url else {
                            result(nil)
                            return
                        }
                        guard selected.standardizedFileURL == url.standardizedFileURL,
                              NSScreen.main == screen,
                              NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL == url.standardizedFileURL else {
                            result(FlutterError(code: "wallpaper", message: "Select the current wallpaper", details: nil))
                            return
                        }
                        let scoped = selected.startAccessingSecurityScopedResource()
                        DispatchQueue.global(qos: .userInitiated).async {
                            let data = Self.wallpaperThumbnail(selected)
                            if scoped { selected.stopAccessingSecurityScopedResource() }
                            DispatchQueue.main.async {
                                guard let data, NSScreen.main == screen,
                                      NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL == url.standardizedFileURL else {
                                    result(FlutterError(code: "wallpaper", message: "Wallpaper unavailable", details: nil))
                                    return
                                }
                                result(FlutterStandardTypedData(bytes: data))
                            }
                        }
                    }
                case "readAccountSession", "saveAccountSession":
                    guard registrar.view?.window === self else {
                        result(FlutterMethodNotImplemented)
                        return
                    }
                    let read = call.method == "readAccountSession"
                    let value = call.arguments as? String
                    Self.sessionQueue.async {
                        var query: [String: Any] = [
                            kSecClass as String: kSecClassGenericPassword,
                            kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "MiaoDesk") + ".account",
                            kSecAttrAccount as String: "desktop",
                            kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail
                        ]
                        var item: CFTypeRef?
                        var status: OSStatus
                        if read {
                            query[kSecReturnData as String] = true
                            status = SecItemCopyMatching(query as CFDictionary, &item)
                        } else if let value = value {
                            let attrs = [kSecValueData as String: Data(value.utf8)]
                            status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
                            if status == errSecItemNotFound {
                                query.removeValue(forKey: kSecUseAuthenticationUI as String)
                                query[kSecValueData as String] = Data(value.utf8)
                                query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
                                status = SecItemAdd(query as CFDictionary, nil)
                            }
                        } else {
                            status = SecItemDelete(query as CFDictionary)
                        }
                        let answer = (item as? Data).flatMap { String(data: $0, encoding: .utf8) }
                        let ok = status == errSecSuccess || status == errSecItemNotFound
                        DispatchQueue.main.async {
                            if ok { result(answer) }
                            else { result(FlutterError(code: "credential", message: "Keychain unavailable", details: nil)) }
                        }
                    }
                case "sessionMiniWindow":
                    guard Thread.isMainThread, let window = registrar.view?.window,
                          window !== self else {
                        result(nil)
                        return
                    }
                    guard let argument = call.arguments else {
                        result(originalWindow != nil)
                        return
                    }
                    guard let number = argument as? NSNumber,
                          ["i", "q"].contains(String(cString: number.objCType)),
                          let height = number as? Int else {
                        result(nil)
                        return
                    }
                    if height == 0 {
                        if let original = originalWindow {
                            guard !window.styleMask.contains(.fullScreen) else {
                                result(nil)
                                return
                            }
                            window.level = original.level
                            window.setFrame(original.frame, display: true)
                            originalWindow = nil
                        }
                        result(false)
                        return
                    }
                    guard (200...550).contains(height), !window.isMiniaturized,
                          !window.styleMask.contains(.fullScreen), window.isVisible,
                          let area = window.screen?.visibleFrame else {
                        result(nil)
                        return
                    }
                    if originalWindow == nil {
                        originalWindow = (window.frame, window.level)
                    }
                    let frame = NSRect(x: area.maxX - 480 - 16, y: area.maxY - CGFloat(height) - 16,
                                       width: 480, height: CGFloat(height))
                    window.setFrame(frame, display: true)
                    window.level = .floating
                    result(true)
                case "sessionWindowOpacity":
                    guard Thread.isMainThread, let window = registrar.view?.window,
                          window !== self else {
                        result(nil)
                        return
                    }
                    if let argument = call.arguments {
                        guard let number = argument as? NSNumber,
                              ["i", "q"].contains(String(cString: number.objCType)),
                              let percent = number as? Int, (30...100).contains(percent) else {
                            result(nil)
                            return
                        }
                        window.alphaValue = CGFloat(percent) / 100
                    }
                    result(Int((window.alphaValue * 100).rounded()))
                case "enableSessionHover":
                    registrar.view?.window?.acceptsMouseMovedEvents = true
                    result(nil)
                case "focusedSessionPointer":
                    guard let view = registrar.view, let window = view.window,
                          window !== self, NSApp.isActive, !NSApp.isHidden,
                          window.isKeyWindow, window.isVisible, !window.isMiniaturized else {
                        result(nil)
                        return
                    }
                    let point = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
                    guard view.bounds.contains(point) else {
                        result(nil)
                        return
                    }
                    result([point.x, view.isFlipped ? point.y : view.bounds.maxY - point.y])
                case "resumeVisibleSession":
                    if let window = registrar.view?.window,
                       NSApp.isActive, !NSApp.isHidden,
                       window.isKeyWindow, window.isVisible, !window.isMiniaturized {
                        registrar.messenger.send(onChannel: "flutter/lifecycle",
                                                 message: Data("AppLifecycleState.resumed".utf8))
                    }
                    result(nil)
                case "setWindowTheme":
                    let arg = call.arguments as! [String: Any]
                    let themeName = arg["themeName"] as? String
                    guard let window = registrar.view?.window else {
                        result(nil)
                        return
                    }
                    self.setWindowInterfaceMode(window: window,themeName: themeName ?? "light")
                    result(nil)
                    break;
                case "terminate":
                    NSApplication.shared.terminate(self)
                    result(nil)
                case "canRecordAudio":
                    switch AVCaptureDevice.authorizationStatus(for: .audio) {
                    case .authorized:
                        result(1)
                        break
                    case .notDetermined:
                        result(0)
                        break
                    default:
                        result(-1)
                        break
                    }
                case "requestRecordAudio":
                    AVCaptureDevice.requestAccess(for: .audio, completionHandler: { granted in
                        DispatchQueue.main.async {
                            result(granted)
                        }
                    })
                    break
                case "bumpMouse":
                    var dx = 0
                    var dy = 0

                    if let argMap = call.arguments as? [String: Any] {
                        dx = (argMap["dx"] as? Int) ?? 0
                        dy = (argMap["dy"] as? Int) ?? 0
                    }
                    else if let argList = call.arguments as? [Any] {
                        dx = argList.count >= 1 ? (argList[0] as? Int) ?? 0 : 0
                        dy = argList.count >= 2 ? (argList[1] as? Int) ?? 0 : 0
                    }

                    var mouseLoc: CGPoint

                    if let dummyEvent = CGEvent(source: nil) { // can this ever fail?
                        mouseLoc = dummyEvent.location
                    }
                    else if let screenFrame = NSScreen.screens.first?.frame {
                        // NeXTStep: Origin is lower-left of primary screen, positive is up
                        // Cocoa Core Graphics: Origin is upper-left of primary screen, positive is down
                        let nsMouseLoc = NSEvent.mouseLocation

                        mouseLoc = CGPoint(
                            x: nsMouseLoc.x,
                            y: NSHeight(screenFrame) - nsMouseLoc.y)
                    }
                    else {
                        result(false)
                        break
                    }

                    let newLoc = CGPoint(x: mouseLoc.x + CGFloat(dx), y: mouseLoc.y + CGFloat(dy))

                    CGDisplayMoveCursorToPoint(0, newLoc)

                    // By default, Cocoa suppresses mouse events briefly after a call to warp the
                    // cursor to a new location. This is good if you want to draw the user's
                    // attention to the fact that the mouse is now in a particular location, but
                    // it's bad in this case; we get called as part of the handling of edge
                    // scrolling, which means the mouse is typically still in motion, and we want
                    // the cursor to keep moving smoothly uninterrupted.
                    //
                    // This function's main action is to toggle whether the mouse cursor is
                    // associated with the mouse position, but setting it to true when it's
                    // already true has the side-effect of cancelling this motion suppression.
                    //
                    // However, we must NOT call this when relative mouse mode is active,
                    // as it would break the pointer lock established by enableNativeRelativeMouseMode.
                    if !RelativeMouseState.shared.enabled {
                        CGAssociateMouseAndMouseCursorPosition(1 /* true */)
                    }

                    result(true)

                case "enableNativeRelativeMouseMode":
                    let success = self.enableNativeRelativeMouseMode(channel: channel)
                    result(success)

                case "disableNativeRelativeMouseMode":
                    self.disableNativeRelativeMouseMode()
                    result(true)

                case "getMacOSWorkAreaSize":
                    guard Thread.isMainThread,
                          let window = registrar.view?.window,
                          let size = MainFlutterWindow.fullscreenWorkAreaSizes
                            .object(forKey: window)?.sizeValue else {
                        result(nil)
                        break
                    }
                    result([Double(size.width), Double(size.height)])

                default:
                    result(FlutterMethodNotImplemented)
                }
        })
    }
}
