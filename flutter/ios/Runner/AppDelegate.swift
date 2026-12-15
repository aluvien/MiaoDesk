import UIKit
import Flutter
import AVFoundation
import GameController
import Security

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    do {
      try AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
    } catch {
      NSLog("Failed to configure audio mixing: %@", error.localizedDescription)
    }
    dummyMethodToEnforceBundling();
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // With the UIScene life cycle, the FlutterViewController only exists once the scene
  // connects, and FlutterAppDelegate reaches its engine through `window`. A launch URL
  // also arrives with the scene instead of in launchOptions, so forward it to plugins here.
  func sceneWillConnect(window: UIWindow?, launchURL: URL?) {
    self.window = window
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = registrar(forPlugin: "AccountSession") {
      FlutterMethodChannel(name: "me.aluvien.miaodesk/account-session", binaryMessenger: registrar.messenger())
        .setMethodCallHandler { call, result in
          let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "me.aluvien.miaodesk.account", kSecAttrAccount as String: "session"]
          if call.method == "readAccountSession" {
            var item: CFTypeRef?
            var read = query
            read[kSecReturnData as String] = true
            let status = SecItemCopyMatching(read as CFDictionary, &item)
            if status == errSecItemNotFound { result(nil) }
            else if status == errSecSuccess, let data = item as? Data, let value = String(data: data, encoding: .utf8) { result(value) }
            else { result(FlutterError(code: "keychain", message: "Credential read failed", details: status)) }
          } else if call.method == "saveAccountSession" {
            let deletion = SecItemDelete(query as CFDictionary)
            guard deletion == errSecSuccess || deletion == errSecItemNotFound else {
              result(FlutterError(code: "keychain", message: "Credential deletion failed", details: deletion)); return
            }
            if let value = call.arguments as? String {
              var entry = query
              entry[kSecValueData as String] = Data(value.utf8)
              entry[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
              let status = SecItemAdd(entry as CFDictionary, nil)
              if status != errSecSuccess { result(FlutterError(code: "keychain", message: "Credential save failed", details: status)); return }
            }
            result(nil)
          } else { result(FlutterMethodNotImplemented) }
        }
    }
    if let registrar = registrar(forPlugin: "SessionPaste") {
      registrar.register(SessionPasteFactory(), withId: "me.aluvien.miaodesk/session-paste")
    }
    if let registrar = registrar(forPlugin: "SessionPeripherals") {
      FlutterEventChannel(
        name: "me.aluvien.miaodesk/session-peripherals", binaryMessenger: registrar.messenger()
      ).setStreamHandler(SessionPeripherals())
    }
    if let registrar = registrar(forPlugin: "ReceivedFiles") {
      let exporter = ReceivedFileExporter()
      FlutterMethodChannel(
        name: "me.aluvien.miaodesk/received-files", binaryMessenger: registrar.messenger()
      ).setMethodCallHandler { [weak window] call, result in
        guard call.method == "export" else {
          result(FlutterMethodNotImplemented)
          return
        }
        exporter.export(call.arguments as? String, from: window?.rootViewController, result: result)
      }
    }
    if let registrar = registrar(forPlugin: "SessionAudio") {
      FlutterMethodChannel(name: "me.aluvien.miaodesk/session-audio", binaryMessenger: registrar.messenger())
        .setMethodCallHandler { call, result in
          guard call.method == "outputAvailable" else {
            result(FlutterMethodNotImplemented)
            return
          }
          let session = AVAudioSession.sharedInstance()
          result(session.category == .playback && session.outputVolume > 0 &&
            !session.currentRoute.outputs.isEmpty)
        }
    }
    if let registrar = registrar(forPlugin: "SessionRotation") {
      let rotation = FlutterMethodChannel(
        name: "me.aluvien.miaodesk/session-rotation", binaryMessenger: registrar.messenger())
      rotation.setMethodCallHandler { [weak window] call, result in
        guard call.method == "setLandscape", let landscape = call.arguments as? Bool else {
          result(FlutterMethodNotImplemented)
          return
        }
        guard #available(iOS 16.0, *), let scene = window?.windowScene else {
          result(false)
          return
        }
        // A scene request rotates this window without changing the app's supported orientations.
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: landscape ? .landscape : .portrait)) {
          error in NSLog("Session rotation failed: %@", error.localizedDescription)
        }
        result(true)
      }
    }
    if let registrar = registrar(forPlugin: "MobileWorkspaceTabBar") {
      registrar.register(
        MobileWorkspaceTabBarFactory(messenger: registrar.messenger()),
        withId: MobileWorkspaceTabBarFactory.viewType)
    }
    var launchOptions: [UIApplication.LaunchOptionsKey: Any] = [:]
    if let launchURL = launchURL {
      launchOptions[.url] = launchURL
    }
    _ = super.application(UIApplication.shared, didFinishLaunchingWithOptions: launchOptions)
  }
    
  public func dummyMethodToEnforceBundling() {
      dummy_method_to_enforce_bundling();
    session_get_rgba(nil, 0);
  }
}

private final class ReceivedFileExporter: NSObject, UIDocumentPickerDelegate,
  UIAdaptivePresentationControllerDelegate {
  private weak var picker: UIDocumentPickerViewController?
  private var pending: FlutterResult?

  func export(_ path: String?, from presenter: UIViewController?, result: @escaping FlutterResult) {
    guard pending == nil, let presenter = presenter, presenter.viewIfLoaded?.window != nil,
      presenter.presentedViewController == nil, !presenter.isBeingDismissed else {
      result(FlutterError(code: "busy", message: "Cannot present the file picker.", details: nil))
      return
    }
    guard let path = path, let file = receivedFile(path) else {
      result(FlutterError(code: "invalid_file", message: "Received file unavailable.", details: nil))
      return
    }
    let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
    self.picker = picker
    pending = result
    picker.delegate = self
    picker.presentationController?.delegate = self
    // UIKit can establish the presenting controller asynchronously on first use.
    presenter.present(picker, animated: true)
  }

  private func receivedFile(_ path: String) -> URL? {
    let files = FileManager.default
    guard !path.utf8.contains(0),
      var url = files.urls(for: .documentDirectory, in: .userDomainMask).first,
      let root = try? files.attributesOfItem(atPath: url.path),
      root[.type] as? FileAttributeType == .typeDirectory else { return nil }
    let components = ["data"] + path.components(separatedBy: "/")
    for (index, component) in components.enumerated() {
      guard !component.isEmpty, component != ".", component != ".." else { return nil }
      let directory = index < components.count - 1
      url.appendPathComponent(component, isDirectory: false)
      // Check each entry without following symlinks, including the workspace root.
      guard let attributes = try? files.attributesOfItem(atPath: url.path),
        let type = attributes[.type] as? FileAttributeType,
        type == (directory ? .typeDirectory : .typeRegular) else { return nil }
    }
    return url
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    finish(controller, !urls.isEmpty)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish(controller, false)
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    finish(presentationController.presentedViewController, false)
  }

  private func finish(_ controller: UIViewController, _ value: Any) {
    guard controller === picker else { return }
    let result = pending
    pending = nil
    picker = nil
    result?(value)
  }
}

private final class SessionPeripherals: NSObject, FlutterStreamHandler {
  private var events: FlutterEventSink?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError? {
    self.events = events
    let changes: [Notification.Name] = [
      .GCKeyboardDidConnect, .GCKeyboardDidDisconnect, .GCMouseDidConnect,
      .GCMouseDidDisconnect, UIApplication.didBecomeActiveNotification,
    ]
    for name in changes {
      NotificationCenter.default.addObserver(
        self, selector: #selector(report(_:)), name: name, object: nil)
    }
    report()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    NotificationCenter.default.removeObserver(self)
    events = nil
    return nil
  }

  @objc private func report(_ notification: Notification? = nil) {
    events?(["keyboard": GCKeyboard.coalesced != nil, "mouse": !GCMouse.mice().isEmpty])
  }
}
