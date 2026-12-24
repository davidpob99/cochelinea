import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "NativeTabBar")!
    registrar.register(NativeTabBarFactory(registrar.messenger()), withId: "native-tab-bar")
  }
}

class NativeTabBarFactory: NSObject, FlutterPlatformViewFactory {
  let messenger: FlutterBinaryMessenger
  init(_ messenger: FlutterBinaryMessenger) { self.messenger = messenger }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    NativeTabBar(frame, viewId, args as! [String: Any], messenger)
  }
}

class NativeTabBar: NSObject, FlutterPlatformView, UITabBarDelegate {
  let bar: UITabBar
  let channel: FlutterMethodChannel

  init(_ frame: CGRect, _ viewId: Int64, _ args: [String: Any], _ messenger: FlutterBinaryMessenger) {
    bar = UITabBar(frame: frame)
    channel = FlutterMethodChannel(name: "native-tab-bar/\(viewId)", binaryMessenger: messenger)
    super.init()
    let items = (args["items"] as! [[String]]).enumerated().map { i, item in
      UITabBarItem(title: item[0], image: UIImage(systemName: item[1]), tag: i)
    }
    bar.items = items
    bar.selectedItem = items[args["selected"] as! Int]
    // Same accents as the primary colors in lib/theme.dart.
    bar.tintColor = UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor(red: 0xFF / 255, green: 0xB2 / 255, blue: 0xB9 / 255, alpha: 1)
        : UIColor(red: 0x4B / 255, green: 0x0D / 255, blue: 0x1A / 255, alpha: 1)
    }
    bar.overrideUserInterfaceStyle = args["dark"] as! Bool ? .dark : .light
    bar.delegate = self
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "select", let i = call.arguments as? Int, let bar = self?.bar {
        bar.selectedItem = bar.items?[i]
      }
      if call.method == "dark", let dark = call.arguments as? Bool {
        self?.bar.overrideUserInterfaceStyle = dark ? .dark : .light
      }
      result(nil)
    }
  }

  func view() -> UIView { bar }

  func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
    channel.invokeMethod("tap", arguments: item.tag)
  }
}
