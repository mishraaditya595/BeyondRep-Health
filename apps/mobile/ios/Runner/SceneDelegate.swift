import Flutter
import UIKit
import WidgetKit

/// Home screen widget bridge (`beyondrep/widgets`, ADR-0024). `publish` writes the snapshot JSON
/// string to `widgets/snapshot.json` in the App Group container, atomically, with file protection
/// until first unlock and excluded from backup, off the main thread; `clear` deletes it (a missing
/// file is success). After either succeeds, every widget timeline is reloaded. No method returns
/// file content, and nothing is logged. A `beyondrep://open/...` link reaches Dart as the raw
/// string received (`absoluteString`), because Dart's allowlist matches raw text; Dart
/// re-validates it.
final class WidgetLinkBridge {
  static let shared = WidgetLinkBridge()

  private static let appGroup = "group.in.beyondrep.app"

  /// Serial queue for every write of the snapshot file; `WidgetHealthRefresher` uses it too, so a
  /// background patch never overwrites a newer file from the app.
  static let io = DispatchQueue(label: "in.beyondrep.app.widgets.io")
  private var io: DispatchQueue { WidgetLinkBridge.io }

  private var channel: FlutterMethodChannel?
  private var launchLink: String?

  func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "beyondrep/widgets", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "takeLaunchLink":
        let link = self?.launchLink
        self?.launchLink = nil
        result(link)
      case "publish":
        guard let json = call.arguments as? String else {
          result(FlutterError(code: "failed", message: nil, details: nil))
          return
        }
        self?.runOffMain(result) { directory in
          try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true)
          var folder = directory
          var values = URLResourceValues()
          values.isExcludedFromBackup = true
          try folder.setResourceValues(values)
          var file = directory.appendingPathComponent("snapshot.json")
          try Data(json.utf8).write(
            to: file,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
          try file.setResourceValues(values)
        }
      case "clear":
        self?.runOffMain(result) { directory in
          let file = directory.appendingPathComponent("snapshot.json")
          if FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }

  /// Runs [work] on the serial background queue with the `widgets/` directory of the App Group
  /// container; replies success or a code-only error on the main queue. After a success, every
  /// widget is reloaded; that never changes the reply.
  private func runOffMain(_ result: @escaping FlutterResult, _ work: @escaping (URL) throws -> Void) {
    io.async {
      var ok = false
      if let container = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: WidgetLinkBridge.appGroup)
      {
        do {
          try work(container.appendingPathComponent("widgets", isDirectory: true))
          ok = true
        } catch {
          ok = false
        }
      }
      if ok, #available(iOS 14.0, *) {
        WidgetCenter.shared.reloadAllTimelines()
      }
      DispatchQueue.main.async {
        result(ok ? nil : FlutterError(code: "failed", message: nil, details: nil))
      }
    }
  }

  private func link(of context: UIOpenURLContext) -> String? {
    let url = context.url
    guard url.scheme == "beyondrep", url.host == "open" else { return nil }
    return url.absoluteString
  }

  /// The URL that started the scene; kept until Dart takes it.
  func offerLaunch(_ contexts: Set<UIOpenURLContext>) {
    if let first = contexts.compactMap({ link(of: $0) }).first { launchLink = first }
  }

  /// A URL delivered to the running app.
  func offerRunning(_ contexts: Set<UIOpenURLContext>) {
    for link in contexts.compactMap({ link(of: $0) }) {
      if let channel = channel {
        channel.invokeMethod("link", arguments: link)
      } else {
        launchLink = link
      }
    }
  }
}

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    WidgetLinkBridge.shared.offerLaunch(connectionOptions.urlContexts)
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    WidgetLinkBridge.shared.offerRunning(URLContexts)
    super.scene(scene, openURLContexts: URLContexts)
  }
}
