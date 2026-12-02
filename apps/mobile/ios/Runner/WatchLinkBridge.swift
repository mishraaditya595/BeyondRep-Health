import Flutter
import WatchConnectivity

/// WatchConnectivity for the Dart side (`lib/features/watch/data/watch_link.dart`).
/// It only moves strings: the phone builds the messages and the watch checks
/// them. Every call is a no-op where WatchConnectivity is unsupported (iPad).
final class WatchLinkBridge: NSObject, WCSessionDelegate {
  static let channelName = "beyondrep/watch_link"

  private var channel: FlutterMethodChannel?

  /// Receives live messages (`["json": String]` sent with `sendMessage`) while
  /// the app is in the foreground and the watch is reachable.
  weak var live: WorkoutMirrorBridge?

  /// Activates the session at launch, so the first send after launch does not
  /// find an inactive session and get dropped.
  static func register(messenger: FlutterBinaryMessenger) -> WatchLinkBridge {
    let bridge = WatchLinkBridge()
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    bridge.channel = channel
    channel.setMethodCallHandler { call, result in bridge.handle(call, result: result) }
    if WCSession.isSupported() {
      let session = WCSession.default
      session.delegate = bridge
      session.activate()
    }
    return bridge
  }

  private func session() -> WCSession? {
    WCSession.isSupported() ? WCSession.default : nil
  }

  /// Tells Dart the watch state changed so it can send again. Delegate
  /// callbacks arrive on a background queue; Flutter channels need the main one.
  private func notifyWatchStateChanged() {
    DispatchQueue.main.async { [weak self] in
      self?.channel?.invokeMethod("watchStateChanged", arguments: nil)
    }
  }

  /// Tells Dart only the reachability changed: the status refreshes, nothing
  /// is sent again.
  private func notifyReachabilityChanged() {
    DispatchQueue.main.async { [weak self] in
      self?.channel?.invokeMethod("watchReachabilityChanged", arguments: nil)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let session = session() else {
      switch call.method {
      case "isReachableForUpdates": result(false)
      case "startMessages": result(nil)
      case "watchStatus":
        // iPad and other devices without WatchConnectivity: nothing is shown.
        result(["supported": false, "paired": false, "installed": false, "reachable": false])
      default: result(nil)
      }
      return
    }
    switch call.method {
    case "isReachableForUpdates":
      result(session.activationState == .activated && session.isPaired && session.isWatchAppInstalled)
    case "watchStatus":
      let active = session.activationState == .activated
      result([
        "supported": true,
        "paired": active && session.isPaired,
        "installed": active && session.isPaired && session.isWatchAppInstalled,
        "reachable": active && session.isReachable,
      ])
    case "startMessages":
      // Android hands over queued watch messages here; iOS delivers them as they arrive.
      result(nil)
    case "updateContext":
      guard let context = call.arguments as? [String: String] else {
        result(FlutterError(code: "bad_arguments", message: nil, details: nil))
        return
      }
      do {
        try session.updateApplicationContext(context)
        result(nil)
      } catch {
        result(FlutterError(code: "wc_failed", message: nil, details: nil))
      }
    case "transfer":
      guard let args = call.arguments as? [String: String], let json = args["json"] else {
        result(FlutterError(code: "bad_arguments", message: nil, details: nil))
        return
      }
      _ = session.transferUserInfo(["json": json])
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func session(
    _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?
  ) {
    if activationState == .activated { notifyWatchStateChanged() }
  }

  func sessionWatchStateDidChange(_ session: WCSession) {
    notifyWatchStateChanged()
  }

  func sessionReachabilityDidChange(_ session: WCSession) {
    notifyReachabilityChanged()
  }

  /// The watch's acknowledgments arrive as user info (`["json": String]`) and
  /// go to Dart, which decides what they mean.
  func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
    guard let json = userInfo["json"] as? String else { return }
    DispatchQueue.main.async { [weak self] in
      self?.channel?.invokeMethod("watchMessage", arguments: json)
    }
  }

  /// A live message from the watch (no reply is used). Dart decides what it means.
  func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    guard let json = message["json"] as? String else { return }
    DispatchQueue.main.async { [weak self] in
      self?.live?.deliver(json: json)
    }
  }

  // P0b synthetic route transfer probe — remove after feasibility, never release.
#if DEBUG
    // Fixed pseudo-random bytes, NOT a route or any user data.
    private static func syntheticPayload() -> Data {
        var bytes = Data(count: 1_048_576)
        var value: UInt32 = 0x13579bdf
        for i in bytes.indices {
            value = value &* 1664525 &+ 1013904223
            bytes[i] = UInt8(truncatingIfNeeded: value >> 24)
        }
        return bytes
    }

    private static func probeId(_ metadata: [String: Any]?, direction: String) -> UUID? {
        guard metadata?["direction"] as? String == direction,
              let raw = metadata?["p0b_probe"] as? String else { return nil }
        return UUID(uuidString: raw)
    }

    private static func probeBytes(_ file: WCSessionFile) throws -> Data? {
        let values = try file.fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, values.fileSize == 1_048_576 else { return nil }
        let data = try Data(contentsOf: file.fileURL)
        return data == syntheticPayload() ? data : nil
    }
    private static func probeEchoURL(_ id: UUID) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("beyondrep-p0b-" + id.uuidString)
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled,
              let id = Self.probeId(file.metadata, direction: "watch_to_phone") else { return }
        guard !session.outstandingFileTransfers.contains(where: {
            Self.probeId($0.file.metadata, direction: "phone_to_watch") == id
        }) else { return }
        do {
            guard let bytes = try Self.probeBytes(file) else { return }
            let echo = Self.probeEchoURL(id)
            // This is the synthetic payload only; the temporary incoming
            // file must be consumed synchronously before the delegate returns.
            try bytes.write(to: echo, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            session.transferFile(echo, metadata: ["p0b_probe": id.uuidString, "direction": "phone_to_watch"])
        } catch {
            // No echo on failure.
        }
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        guard let id = Self.probeId(fileTransfer.file.metadata, direction: "phone_to_watch") else { return }
        try? FileManager.default.removeItem(at: Self.probeEchoURL(id))
    }
#endif

  func sessionDidBecomeInactive(_ session: WCSession) {}

  func sessionDidDeactivate(_ session: WCSession) {
    // A new watch was paired; activate again so updates reach it.
    session.activate()
  }
}
