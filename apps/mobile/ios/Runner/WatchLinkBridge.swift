import Flutter
import WatchConnectivity

/// WatchConnectivity for the Dart side (`lib/features/watch/data/watch_link.dart`).
/// It only moves strings: the phone builds the messages and the watch checks
/// them. Every call is a no-op where WatchConnectivity is unsupported (iPad).
final class WatchLinkBridge: NSObject, WCSessionDelegate {
  static let channelName = "beyondrep/watch_link"

  private var channel: FlutterMethodChannel?
  private var routeChannel: FlutterMethodChannel?
  // Main-queue owned, never restored from disk. Opt-in is per authenticated session.
  private var routeKey: String?
  private var routeEpoch: String?
  private var routeEnabled = false
  private var routeDirectory: URL?

  /// Receives live messages (`["json": String]` sent with `sendMessage`) while
  /// the app is in the foreground and the watch is reachable.
  weak var live: WorkoutMirrorBridge?

  /// Activates the session at launch, so the first send after launch does not
  /// find an inactive session and get dropped.
  static func register(messenger: FlutterBinaryMessenger) -> WatchLinkBridge {
    let bridge = WatchLinkBridge()
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    bridge.channel = channel
    let routes = FlutterMethodChannel(name: "beyondrep/watch_routes", binaryMessenger: messenger)
    bridge.routeChannel = routes
    routes.setMethodCallHandler { call, result in bridge.handleRoute(call, result: result) }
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
    DispatchQueue.main.async { [weak self] in
      self?.resetRoutes()
      self?.routeChannel?.invokeMethod("peerChanged", arguments: nil)
    }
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
    if message.count == 1, let route = message["route_v1"] as? String, route.utf8.count <= 2048 {
      DispatchQueue.main.async { [weak self] in
        guard let self, self.currentRoute(route) != nil else { return }
        self.routeChannel?.invokeMethod("control", arguments: route)
      }
      return
    }
    guard let json = message["json"] as? String else { return }
    DispatchQueue.main.async { [weak self] in
      self?.live?.deliver(json: json)
    }
  }

  func sessionDidBecomeInactive(_ session: WCSession) {
    DispatchQueue.main.async { [weak self] in self?.resetRoutes() }
  }

  func sessionDidDeactivate(_ session: WCSession) {
    DispatchQueue.main.async { [weak self] in
      self?.resetRoutes()
      self?.routeChannel?.invokeMethod("peerChanged", arguments: nil)
    }
    // A new watch was paired; activate again so updates reach it.
    session.activate()
  }


  // MARK: Private paired route transport
  // Transport never authorizes an account or a workout. The Flutter
  // controller checks its current signed-in owner and manifest on every call.
  private func hex(_ value: String, count: Int) -> Bool {
    value.count == count && value.allSatisfy { "0123456789abcdef".contains($0) }
  }

  private func uuid(_ value: String) -> Bool {
    value.count == 36 && value == value.lowercased() && UUID(uuidString:value) != nil
  }

  private func routeObject(_ text: String) -> [String: Any]? {
    guard text.utf8.count <= 2048 else { return nil }
    return (try? JSONSerialization.jsonObject(with:Data(text.utf8))) as? [String:Any]
  }

  private func currentRoute(_ text: String) -> [String: Any]? {
    guard let session = session(), session.activationState == .activated,
          session.isPaired, session.isWatchAppInstalled,
          let key = routeKey, let epoch = routeEpoch,
          let object = routeObject(text), object["account_key"] as? String == key,
          object["epoch"] as? String == epoch, let type = object["type"] as? String,
          routeEnabled || ["hello","delete","deleted"].contains(type)
    else { return nil }
    return object
  }

  private func resetRoutes() {
    if let session = session() {
      for transfer in session.outstandingFileTransfers where transfer.file.metadata?["route_v1"] != nil {
        transfer.cancel()
        try? FileManager.default.removeItem(at:transfer.file.fileURL)
      }
    }
    if let directory = routeDirectory,
       let files = try? FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil) {
      for file in files where file.pathExtension == "route" { try? FileManager.default.removeItem(at:file) }
    }
    routeKey = nil
    routeEpoch = nil
    routeEnabled = false
    routeDirectory = nil
  }

  private func protectedRouteDirectory(account: String) throws -> URL {
    let manager = FileManager.default
    let base = try manager.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
    var directory = base.appendingPathComponent("paired-routes-v1",isDirectory:true).appendingPathComponent(account,isDirectory:true)
    let protection = FileProtectionType.completeUntilFirstUserAuthentication
    try manager.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.protectionKey:protection])
    try manager.setAttributes([.protectionKey:protection],ofItemAtPath:directory.path)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)
    guard try directory.resourceValues(forKeys:[.isExcludedFromBackupKey]).isExcludedFromBackup == true else {
      throw NSError(domain:"PrivateRouteStorage",code:1)
    }
    return directory
  }

  private func handleRoute(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "configure":
      guard let args = call.arguments as? [String:Any], let key = args["account_key"] as? String,
            hex(key,count:64), let epoch = args["epoch"] as? String, uuid(epoch),
            let enabled = args["enabled"] as? Bool else { result(false); return }
      if routeKey != key || routeEpoch != epoch || routeEnabled != enabled { resetRoutes() }
      do {
        let directory = try protectedRouteDirectory(account:key)
        let outstanding = Set(session()?.outstandingFileTransfers.map { $0.file.fileURL.path } ?? [])
        for file in try FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil)
        where file.pathExtension == "route" && !outstanding.contains(file.path) {
          try FileManager.default.removeItem(at:file)
        }
        routeKey = key; routeEpoch = epoch; routeEnabled = enabled; routeDirectory = directory
        result(true)
      } catch { resetRoutes(); result(false) }
    case "stop":
      if let args = call.arguments as? [String:Any],
         args["account_key"] as? String == routeKey,
         args["epoch"] as? String == routeEpoch { resetRoutes() }
      result(nil)
    case "control":
      guard let text = call.arguments as? String, currentRoute(text) != nil,
            let session = session(), session.isReachable else { result(false); return }
      session.sendMessage(["route_v1":text],replyHandler:nil,errorHandler:nil)
      result(true)
    case "file":
      guard let args = call.arguments as? [String:Any], let text = args["metadata"] as? String,
            let object = currentRoute(text), object["type"] as? String == "file",
            let id = object["transfer_id"] as? String, uuid(id),
            let workout = object["workout_id"] as? String,
            let bytes = args["packet"] as? FlutterStandardTypedData,
            let size = object["size"] as? Int, size == bytes.data.count,
            (36...4*1024*1024).contains(size),
            let directory = routeDirectory, let session = session(),
            // transferFile queues and delivers in the background; a few at a
            // time keeps a first backfill gentle on battery and storage.
            session.outstandingFileTransfers.filter({ $0.file.metadata?["route_v1"] != nil }).count < 4,
            !session.outstandingFileTransfers.contains(where: { transfer in
              guard let queued = transfer.file.metadata?["route_v1"] as? String else { return false }
              return self.routeObject(queued)?["workout_id"] as? String == workout
            })
      else { result(false); return }
      let url = directory.appendingPathComponent(id + ".route")
      do {
        try bytes.data.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        var checked = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try checked.setResourceValues(values)
        guard try checked.resourceValues(forKeys:[.isExcludedFromBackupKey]).isExcludedFromBackup == true else {
          try? FileManager.default.removeItem(at:url); result(false); return
        }
        _ = session.transferFile(url,metadata:["route_v1":text])
        result(true)
      } catch { try? FileManager.default.removeItem(at:url); result(false) }
    case "beginCleanup", "finishCleanup", "pendingCleanup":
      guard let key = call.arguments as? String, hex(key,count:64) else { result(false); return }
      do {
        let directory = try protectedRouteDirectory(account:key)
        var marker = directory.appendingPathComponent("cleanup.pending")
        switch call.method {
        case "beginCleanup":
          try Data([1]).write(to:marker,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
          var values = URLResourceValues()
          values.isExcludedFromBackup = true
          try marker.setResourceValues(values)
          result(true)
        case "finishCleanup":
          if FileManager.default.fileExists(atPath:marker.path) { try FileManager.default.removeItem(at:marker) }
          result(true)
        default: result(FileManager.default.fileExists(atPath:marker.path))
        }
      } catch { result(nil) }
    case "receiptIds":
      // Each marker is written after receiver commit or a validated peer
      // receipt. Markers contain only UUIDs, not route bytes or hashes.
      guard let directory = routeDirectory else { result(nil); return }
      do {
        let files = try FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil)
        result(files.filter { $0.pathExtension == "receipt" && self.uuid($0.deletingPathExtension().lastPathComponent) }.map { $0.deletingPathExtension().lastPathComponent })
      } catch { result(nil) }
    case "markReceipt":
      guard let args = call.arguments as? [String:String],
            let id = args["id"], uuid(id), args["account_key"] == routeKey,
            args["epoch"] == routeEpoch, routeEnabled, let directory = routeDirectory
      else { result(false); return }
      do {
        var url = directory.appendingPathComponent(id + ".receipt")
        try Data([1]).write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        result(try url.resourceValues(forKeys:[.isExcludedFromBackupKey]).isExcludedFromBackup == true)
      } catch { result(false) }
    case "forgetReceipt":
      guard let args = call.arguments as? [String:String], let key = args["account_key"],
            hex(key,count:64), let id = args["id"], uuid(id) else { result(false); return }
      do {
        let url = try protectedRouteDirectory(account:key).appendingPathComponent(id + ".receipt")
        if FileManager.default.fileExists(atPath:url.path) { try FileManager.default.removeItem(at:url) }
        result(true)
      } catch { result(false) }
    case "transferPreference":
      // Saved per account: on unless the person turned it off. A marker
      // file in the account's protected folder; erased with the account.
      guard let key = call.arguments as? String, hex(key,count:64) else { result(nil); return }
      do {
        let marker = try protectedRouteDirectory(account:key).appendingPathComponent("transfer.off")
        result(!FileManager.default.fileExists(atPath:marker.path))
      } catch { result(nil) }
    case "setTransferPreference":
      guard let args = call.arguments as? [String:Any], let key = args["account_key"] as? String,
            hex(key,count:64), let enabled = args["enabled"] as? Bool else { result(false); return }
      do {
        var marker = try protectedRouteDirectory(account:key).appendingPathComponent("transfer.off")
        if enabled {
          if FileManager.default.fileExists(atPath:marker.path) { try FileManager.default.removeItem(at:marker) }
        } else {
          try Data([1]).write(to:marker,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
          var values = URLResourceValues()
          values.isExcludedFromBackup = true
          try marker.setResourceValues(values)
        }
        result(true)
      } catch { result(false) }
    case "eraseAccount":
      guard let key = call.arguments as? String, hex(key,count:64) else { result(false); return }
      if routeKey == key { resetRoutes() }
      do {
        let url = try protectedRouteDirectory(account:key)
        try FileManager.default.removeItem(at:url)
        result(true)
      } catch { result(false) }
    default: result(FlutterMethodNotImplemented)
    }
  }

  func session(_ session: WCSession, didReceive file: WCSessionFile) {
    guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled,
          let metadata = file.metadata, metadata.count == 1,
          let text = metadata["route_v1"] as? String, let object = routeObject(text),
          object["type"] as? String == "file", let size = object["size"] as? Int,
          (36...4*1024*1024).contains(size),
          let handle = try? FileHandle(forReadingFrom:file.fileURL) else { return }
    // The temporary WC URL expires when the delegate returns. Copy at most
    // one bounded packet into memory, then re-check binding on the main queue.
    defer { try? handle.close() }
    guard let data = try? handle.read(upToCount:size+1), data.count == size else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self, self.currentRoute(text) != nil else { return }
      self.routeChannel?.invokeMethod("file",arguments:["metadata":text,"packet":FlutterStandardTypedData(bytes:data)])
    }
  }

  func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
    guard let text = fileTransfer.file.metadata?["route_v1"] as? String,
          let object = routeObject(text), let id = object["transfer_id"] as? String,
          uuid(id), fileTransfer.file.fileURL.lastPathComponent == id + ".route" else { return }
    try? FileManager.default.removeItem(at:fileTransfer.file.fileURL)
    // No delivery receipt here; a later manifest repeats until receiver commit.
  }
}
