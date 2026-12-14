import Flutter
import UIKit

final class SessionPasteFactory: NSObject, FlutterPlatformViewFactory {
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    SessionPasteView(frame: frame, labels: args as? [String: String] ?? [:])
  }
}

private final class SessionPasteView: UIView, FlutterPlatformView {
  private let session: String
  private let login: UInt64
  private let labels: [String: String]
  private let status = UILabel()

  init(frame: CGRect, labels: [String: String]) {
    self.labels = labels
    session = labels["session"] ?? ""
    login = miaodesk_ios_paste_session(session)
    super.init(frame: frame)
    status.text = labels["direction"]
    status.font = .systemFont(ofSize: 14)
    status.textColor = .white
    status.adjustsFontSizeToFitWidth = true
    status.minimumScaleFactor = 0.85

    let button: UIControl
    if #available(iOS 16.0, *) {
      pasteConfiguration = UIPasteConfiguration(forAccepting: NSString.self)
      let config = UIPasteControl.Configuration()
      config.displayMode = .iconAndLabel
      config.baseBackgroundColor = .systemBlue
      config.baseForegroundColor = .white
      let paste = UIPasteControl(configuration: config)
      paste.target = self
      button = paste
    } else {
      var config = UIButton.Configuration.filled()
      config.title = labels["paste"]
      button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
        self?.send(UIPasteboard.general.string)
      })
    }
    button.setContentCompressionResistancePriority(.required, for: .horizontal)
    let row = UIStackView(arrangedSubviews: [status, button])
    row.spacing = 8
    row.alignment = .center
    row.translatesAutoresizingMaskIntoConstraints = false
    addSubview(row)
    NSLayoutConstraint.activate([
      row.leadingAnchor.constraint(equalTo: leadingAnchor),
      row.trailingAnchor.constraint(equalTo: trailingAnchor),
      row.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  required init?(coder: NSCoder) { nil }
  func view() -> UIView { self }

  override func paste(itemProviders: [NSItemProvider]) {
    guard let item = itemProviders.first(where: { $0.canLoadObject(ofClass: NSString.self) })
    else { return }
    item.loadObject(ofClass: NSString.self) { [weak self] object, _ in
      DispatchQueue.main.async { self?.send(object as? String) }
    }
  }

  private func send(_ text: String?) {
    guard window?.windowScene?.activationState == .foregroundActive else { return }
    var sent = false
    if var text, !text.isEmpty {
      sent = text.withUTF8 { bytes in
        miaodesk_ios_paste_text(session, login, bytes.baseAddress, bytes.count)
      }
    }
    let result = sent ? labels["queued"] : labels["failed"]
    status.text = result
    UIAccessibility.post(notification: .announcement, argument: result)
  }
}
