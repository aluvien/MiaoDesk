import Flutter
import UIKit

final class MobileWorkspaceTabBarFactory: NSObject, FlutterPlatformViewFactory {
  static let viewType = "rustdesk/mobile-tab-bar"
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    MobileWorkspaceTabBar(frame: frame, viewId: viewId, arguments: args, messenger: messenger)
  }
}

private final class MobileWorkspaceTabBar: NSObject, FlutterPlatformView,
  UITabBarControllerDelegate
{
  private let host: TabBarHostView
  private let channel: FlutterMethodChannel
  private var labels: [String] = []

  init(frame: CGRect, viewId: Int64, arguments: Any?, messenger: FlutterBinaryMessenger) {
    host = TabBarHostView(frame: frame)
    channel = FlutterMethodChannel(
      name: "\(MobileWorkspaceTabBarFactory.viewType)/\(viewId)", binaryMessenger: messenger)
    super.init()
    host.controller.delegate = self
    update(arguments)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "update":
        self?.update(call.arguments)
        result(nil)
      case "completeTap":
        if let point = call.arguments as? [Double], point.count == 2 {
          self?.host.completeTap(at: CGPoint(x: point[0], y: point[1]))
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView { host }

  private func icon(_ index: Int, selected: Bool = false) -> UIImage {
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24))
    return renderer.image { context in
      let g = context.cgContext
      g.setLineWidth(1.85)
      g.setLineJoin(.round)
      g.setLineCap(.round)
      func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) {
        g.addPath(UIBezierPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
                               cornerRadius: r).cgPath)
        g.drawPath(using: selected ? .fillStroke : .stroke)
      }
      if index == 0 {
        box(2, 3, 15, 12, 1.6)
        g.move(to: CGPoint(x: 1, y: 18))
        g.addLine(to: CGPoint(x: 11, y: 18))
        g.strokePath()
        g.clear(CGRect(x: 12, y: 7, width: 8, height: 10))
        box(14, 9, 8, 12, 1.4)
      } else if index == 1 {
        box(12, 2, 10, 8, 2)
        box(2, 14, 10, 8, 2)
        g.move(to: CGPoint(x: 3, y: 10))
        g.addQuadCurve(to: CGPoint(x: 8.5, y: 3), control: CGPoint(x: 3, y: 3))
        g.move(to: CGPoint(x: 21, y: 14))
        g.addQuadCurve(to: CGPoint(x: 15.5, y: 21), control: CGPoint(x: 21, y: 21))
        g.strokePath()
      } else {
        g.addEllipse(in: CGRect(x: 7.5, y: 2.5, width: 9, height: 11))
        g.drawPath(using: selected ? .fillStroke : .stroke)
        g.move(to: CGPoint(x: 2, y: 21))
        g.addQuadCurve(to: CGPoint(x: 22, y: 21), control: CGPoint(x: 12, y: 13))
        g.drawPath(using: selected ? .fillStroke : .stroke)
      }
    }.withRenderingMode(.alwaysTemplate)
  }

  private func update(_ arguments: Any?) {
    let symbols = [0, 1, 2]
    guard let settings = arguments as? [String: Any],
      let updatedLabels = settings["labels"] as? [String],
      updatedLabels.count == symbols.count,
      let selected = settings["selected"] as? Int,
      symbols.indices.contains(selected),
      let dark = settings["dark"] as? Bool
    else { return }

    let controller = host.controller
    controller.tabBar.tintColor = UIColor(red: 0.21, green: 0.5, blue: 1, alpha: 1)
    controller.tabBar.unselectedItemTintColor = .secondaryLabel
    controller.overrideUserInterfaceStyle = dark ? .dark : .light
    if #available(iOS 18.0, *) {
      if labels != updatedLabels {
        labels = updatedLabels
        controller.tabs = labels.enumerated().map { index, label in
          UITab(title: label, image: icon(index), identifier: String(index)) { _ in
            let tab = UIViewController()
            tab.view.backgroundColor = .clear
            return tab
          }
        }
      }
      for (index, item) in controller.tabs.enumerated() {
        #if compiler(>=6.3)
        if #available(iOS 26.1, *) {
          if item.selectedImage == nil { item.selectedImage = icon(index, selected: true) }
          continue
        }
        #endif
        item.image = icon(index, selected: index == selected)
      }
      controller.selectedTab = controller.tabs[selected]
    } else {
      if labels != updatedLabels {
        labels = updatedLabels
        controller.viewControllers = zip(labels, symbols).map { label, symbol in
          let tab = UIViewController()
          tab.view.backgroundColor = .clear
          tab.tabBarItem = UITabBarItem(title: label, image: icon(symbol), tag: 0)
          tab.tabBarItem.selectedImage = icon(symbol, selected: true)
          return tab
        }
      }
      controller.selectedIndex = selected
    }
  }

  @available(iOS 18.0, *)
  func tabBarController(
    _ tabBarController: UITabBarController, didSelectTab tab: UITab, previousTab: UITab?
  ) {
    if let index = Int(tab.identifier) {
      channel.invokeMethod("selected", arguments: index)
    }
  }

  func tabBarController(_ tabBarController: UITabBarController, didSelect _: UIViewController) {
    channel.invokeMethod("selected", arguments: tabBarController.selectedIndex)
  }
}

private final class TabBarHostView: UIView {
  let controller = UITabBarController()

  func completeTap(at point: CGPoint) {
    // Only replay the standard action if UIKit hasn't already selected the tab.
    guard let control = hitTest(point, with: nil) as? UIControl,
      control.isDescendant(of: controller.tabBar),
      control.isEnabled, !control.isSelected,
      control.allControlEvents.contains(.primaryActionTriggered)
    else { return }
    control.sendActions(for: .primaryActionTriggered)
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil {
      if controller.parent != nil {
        controller.willMove(toParent: nil)
        controller.view.removeFromSuperview()
        controller.removeFromParent()
      }
      return
    }
    guard controller.parent == nil else { return }
    var responder = next
    while let current = responder, !(current is UIViewController) {
      responder = current.next
    }
    guard let parent = responder as? UIViewController else { return }
    if #available(iOS 18.0, *), parent.traitCollection.userInterfaceIdiom == .pad {
      controller.traitOverrides.horizontalSizeClass = .compact
    }
    parent.addChild(controller)
    controller.view.backgroundColor = .clear
    controller.view.frame = bounds
    controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    addSubview(controller.view)
    controller.didMove(toParent: parent)
  }
}
