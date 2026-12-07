import Flutter
import CryptoKit
import UIKit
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
      self?.invalidateBackgroundPeerIfChanged()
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
    if userInfo.count == 1, let raw = userInfo["route_bg_v1"] as? String {
      stageBackgroundSynchronously(raw, packet: nil)
      return
    }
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
    case "backgroundConfigure":
      guard let args = call.arguments as? [String:Any], let key = args["account_key"] as? String,
            hex(key,count:64), let enabled = args["enabled"] as? Bool
      else { result(nil); return }
      result(try? configureBackground(key:key,enabled:enabled))
    case "backgroundRevoke":
      guard let key = call.arguments as? String, hex(key,count:64) else { result(false); return }
      do { try revokeBackground(key:key); result(true) } catch { result(false) }
    case "backgroundCharging":
      let device = UIDevice.current
      let wasEnabled = device.isBatteryMonitoringEnabled
      device.isBatteryMonitoringEnabled = true
      let charging = device.batteryState == .charging || device.batteryState == .full
      device.isBatteryMonitoringEnabled = wasEnabled
      result(charging)
    case "backgroundControl":
      guard let text = call.arguments as? String, let grant = try? readBackgroundGrant(),
            backgroundObject(text,grant:grant,allowed:["manifest","receipt","delete"]) != nil
      else { result(false); return }
      result(queueBackgroundControl(text))
    case "backgroundFile":
      guard let args = call.arguments as? [String:Any],
            let text = args["metadata"] as? String, let bytes = args["packet"] as? FlutterStandardTypedData,
            let grant = try? readBackgroundGrant(),
            let object = backgroundObject(text,grant:grant,allowed:["file"]),
            let size = object["size"] as? Int, size == bytes.data.count,
            let hash = object["sha256"] as? String, routeDigest(bytes.data) == hash,
            let id = object["transfer_id"] as? String, let workout = object["workout_id"] as? String,
            let session = session(), let key = grant["account_key"] as? String
      else { result(false); return }
      let queued = session.outstandingFileTransfers.filter { $0.file.metadata?["route_bg_v1"] != nil || $0.file.metadata?["route_v1"] != nil }
      guard queued.count < 4, !queued.contains(where: {
        guard let raw = ($0.file.metadata?["route_bg_v1"] ?? $0.file.metadata?["route_v1"]) as? String else { return false }
        return self.routeObject(raw)?["workout_id"] as? String == workout
      }) else { result(false); return }
      do {
        let url = try protectedRouteDirectory(account:key).appendingPathComponent(id + ".bgroute")
        try protectedWrite(bytes.data,to:url)
        session.transferFile(url,metadata:["route_bg_v1":text])
        result(true)
      } catch { result(false) }
    case "backgroundAckIds":
      guard let key = call.arguments as? String, let grant = try? readBackgroundGrant(),
            key == grant["account_key"] as? String, let epoch = grant["epoch"] as? String
      else { result([]); return }
      do {
        let directory = try protectedRouteDirectory(account:key)
        let files = try FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil)
        result(files.filter {
          $0.pathExtension == "bgack" && uuid($0.deletingPathExtension().lastPathComponent) &&
          (try? String(contentsOf:$0,encoding:.utf8)) == epoch
        }.map { $0.deletingPathExtension().lastPathComponent })
      } catch { result(nil) }
    case "backgroundMarkAck":
      guard let args = call.arguments as? [String:String], let key = args["account_key"],
            let id = args["id"], uuid(id), let epoch = args["epoch"],
            let grant = try? readBackgroundGrant(), key == grant["account_key"] as? String,
            epoch == grant["epoch"] as? String, grant["enabled"] as? Bool == true
      else { result(false); return }
      do {
        let url = try protectedRouteDirectory(account:key).appendingPathComponent(id + ".bgack")
        try protectedWrite(Data(epoch.utf8),to:url)
        result(true)
      } catch { result(false) }
    case "backgroundInbox":
      guard let key = call.arguments as? String, let grant = try? readBackgroundGrant(),
            key == grant["account_key"] as? String else { result([]); return }
      do {
        let directory = try backgroundInbox(key)
        let files = try FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil)
        result(files.filter { $0.pathExtension == "inbox" && uuid($0.deletingPathExtension().lastPathComponent) }
          .map { $0.deletingPathExtension().lastPathComponent }.sorted())
      } catch { result(nil) }
    case "backgroundRead", "backgroundFinish":
      guard let args = call.arguments as? [String:String], let key = args["account_key"],
            let id = args["id"], uuid(id), let grant = try? readBackgroundGrant(),
            key == grant["account_key"] as? String,
            args["epoch"] == grant["epoch"] as? String else { result(nil); return }
      do {
        let url = try backgroundInbox(key).appendingPathComponent(id + ".inbox")
        if call.method == "backgroundFinish" {
          if FileManager.default.fileExists(atPath:url.path) { try FileManager.default.removeItem(at:url) }
          result(true)
          return
        }
        let attributes = try FileManager.default.attributesOfItem(atPath:url.path)
        guard let length = attributes[.size] as? NSNumber, length.intValue <= 4*1024*1024+8192,
              let entry = try PropertyListSerialization.propertyList(from:Data(contentsOf:url),format:nil) as? [String:Any],
              let raw = entry["metadata"] as? String else { result(nil); return }
        // A revoked or changed generation is no longer usable. The sender
        // keeps its canonical copy and can retry under a fresh grant.
        guard backgroundObject(raw,grant:grant,allowed:["file","receipt","deleted"]) != nil
        else { try FileManager.default.removeItem(at:url); result(nil); return }
        var response: [String:Any] = ["metadata":raw]
        if let packet = entry["packet"] as? Data { response["packet"] = FlutterStandardTypedData(bytes:packet) }
        result(response)
      } catch { result(nil) }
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
          try revokeBackground(key:key)
        }
        result(true)
      } catch { result(false) }
    case "eraseAccount":
      guard let key = call.arguments as? String, hex(key,count:64) else { result(false); return }
      if routeKey == key { resetRoutes() }
      do {
        try revokeBackground(key:key)
        if let grant = try storedBackgroundGrant(), grant["account_key"] as? String == key {
          try FileManager.default.removeItem(at:grantURL())
        }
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
          let text = (metadata["route_bg_v1"] ?? metadata["route_v1"]) as? String, let object = routeObject(text),
          object["type"] as? String == "file", let size = object["size"] as? Int,
          (36...4*1024*1024).contains(size),
          let handle = try? FileHandle(forReadingFrom:file.fileURL) else {
      // Nothing usable arrived, so the delivered copy is only route bytes in
      // an unprotected inbox: delete it here too.
      try? FileManager.default.removeItem(at:file.fileURL)
      return
    }
    // The temporary WC URL expires when the delegate returns. Copy at most
    // one bounded packet into memory, then re-check binding on the main queue.
    // The delivered file is deleted here: WatchConnectivity leaves it in the
    // app container, which is neither protected nor excluded from backup.
    defer {
      try? handle.close()
      try? FileManager.default.removeItem(at:file.fileURL)
    }
    guard let data = try? handle.read(upToCount:size+1), data.count == size else { return }
    if metadata["route_bg_v1"] != nil {
      stageBackgroundSynchronously(text,packet:data)
      return
    }
    DispatchQueue.main.async { [weak self] in
      guard let self, self.currentRoute(text) != nil else { return }
      self.routeChannel?.invokeMethod("file",arguments:["metadata":text,"packet":FlutterStandardTypedData(bytes:data)])
    }
  }

  func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
    guard let metadata = fileTransfer.file.metadata,
          let text = (metadata["route_bg_v1"] ?? metadata["route_v1"]) as? String,
          let object = routeObject(text), let id = object["transfer_id"] as? String,
          uuid(id), [id + ".route",id + ".bgroute"].contains(fileTransfer.file.fileURL.lastPathComponent) else { return }
    try? FileManager.default.removeItem(at:fileTransfer.file.fileURL)
    // No delivery receipt here; a later manifest repeats until receiver commit.
  }

  // MARK: Durable background channel
  // Separate from the volatile live epoch. The native paired watch directory
  // scopes the grant to the current hardware peer; never use a supplied
  // account key as authorization by itself.
  private func routeDigest(_ data: Data) -> String {
    SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
  }

  private func protectedWrite(_ data: Data, to url: URL) throws {
    try data.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
    var checked = url
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try checked.setResourceValues(values)
    guard try checked.resourceValues(forKeys:[.isExcludedFromBackupKey]).isExcludedFromBackup == true else {
      try? FileManager.default.removeItem(at:url)
      throw NSError(domain:"PrivateRouteStorage",code:1)
    }
  }

  private func grantURL() throws -> URL {
    // A dedicated non-account directory, not a path derived from metadata.
    let manager = FileManager.default
    let base = try manager.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
    var directory = base.appendingPathComponent("paired-route-grant-v1",isDirectory:true)
    try manager.createDirectory(at:directory,withIntermediateDirectories:true,
      attributes:[.protectionKey:FileProtectionType.completeUntilFirstUserAuthentication])
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)
    guard try directory.resourceValues(forKeys:[.isExcludedFromBackupKey]).isExcludedFromBackup == true else {
      throw NSError(domain:"PrivateRouteStorage",code:1)
    }
    return directory.appendingPathComponent("active.plist")
  }

  private func peerIdentity() -> String? {
    guard let session = session(), session.activationState == .activated,
          session.isPaired, session.isWatchAppInstalled else { return nil }
    return session.watchDirectoryURL?.lastPathComponent
  }

  private func storedBackgroundGrant() throws -> [String:Any]? {
    let url = try grantURL()
    guard FileManager.default.fileExists(atPath:url.path) else { return nil }
    let bytes = try Data(contentsOf:url)
    guard bytes.count <= 4096 else { throw NSError(domain:"PrivateRouteStorage",code:2) }
    return try PropertyListSerialization.propertyList(from:bytes,format:nil) as? [String:Any]
  }

  private func readBackgroundGrant() throws -> [String:Any]? {
    guard let peer = peerIdentity(), let grant = try storedBackgroundGrant(),
          grant["peer"] as? String == peer else { return nil }
    return grant
  }

  private func backgroundInbox(_ key: String) throws -> URL {
    var url = try protectedRouteDirectory(account:key).appendingPathComponent("incoming",isDirectory:true)
    try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true,
      attributes:[.protectionKey:FileProtectionType.completeUntilFirstUserAuthentication])
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try url.setResourceValues(values)
    guard try url.resourceValues(forKeys:[.isExcludedFromBackupKey]).isExcludedFromBackup == true else {
      throw NSError(domain:"PrivateRouteStorage",code:1)
    }
    return url
  }

  private func backgroundObject(_ text: String, grant: [String:Any], allowed: Set<String>) -> [String:Any]? {
    guard let object = routeObject(text), object["v"] as? Int == 1,
          let key = object["account_key"] as? String, hex(key,count:64), key == grant["account_key"] as? String,
          let epoch = object["epoch"] as? String, uuid(epoch), epoch == grant["epoch"] as? String,
          let id = object["transfer_id"] as? String, uuid(id),
          let workout = object["workout_id"] as? String, uuid(workout),
          let type = object["type"] as? String, allowed.contains(type),
          grant["enabled"] as? Bool == true || ["delete","deleted"].contains(type)
    else { return nil }
    let common:Set<String> = ["v","type","account_key","epoch","transfer_id","workout_id"]
    if type == "delete" || type == "deleted" {
      return Set(object.keys) == common ? object : nil
    }
    guard Set(object.keys) == common.union(["origin","kind","start_ms","end_ms","sha256","size"]),
          let origin = object["origin"] as? String, ["northstar_phone","beyondrep_watch"].contains(origin),
          let kind = object["kind"] as? String, ["walk","run","cycle","hike"].contains(kind),
          let start = object["start_ms"] as? Int64, let end = object["end_ms"] as? Int64,
          start >= 0, end >= start, end <= 9_007_199_254_740_991, (end-start)/100 <= 99_999_990
    else { return nil }
    if type == "manifest", object["sha256"] is NSNull, object["size"] is NSNull { return object }
    guard let hash = object["sha256"] as? String, hex(hash,count:64),
          let size = object["size"] as? Int, (36...4*1024*1024).contains(size) else { return nil }
    return object
  }

  private func queueBackgroundControl(_ text: String) -> Bool {
    guard let session = session(), peerIdentity() != nil, let object = routeObject(text) else { return false }
    let outstanding = session.outstandingUserInfoTransfers.filter { $0.userInfo["route_bg_v1"] != nil }
    if outstanding.contains(where: {
      guard let raw = $0.userInfo["route_bg_v1"] as? String, let old = routeObject(raw) else { return false }
      return old["type"] as? String == object["type"] as? String &&
        old["epoch"] as? String == object["epoch"] as? String &&
        old["workout_id"] as? String == object["workout_id"] as? String &&
        old["sha256"] as? String == object["sha256"] as? String
    }) { return true }
    guard outstanding.count < 32 else { return false }
    session.transferUserInfo(["route_bg_v1":text])
    return true
  }

  private func cancelBackgroundTransfers() {
    guard let session = session() else { return }
    for transfer in session.outstandingFileTransfers where transfer.file.metadata?["route_bg_v1"] != nil {
      transfer.cancel()
      try? FileManager.default.removeItem(at:transfer.file.fileURL)
    }
    for transfer in session.outstandingUserInfoTransfers where transfer.userInfo["route_bg_v1"] != nil {
      transfer.cancel()
    }
  }

  private func writeBackgroundGrant(_ grant: [String:Any]) throws {
    try protectedWrite(PropertyListSerialization.data(fromPropertyList:grant,format:.binary,options:0),to:grantURL())
  }

  private func announceBackground(_ grant: [String:Any]) -> Bool {
    guard let key = grant["account_key"], let epoch = grant["epoch"],
          let enabled = grant["enabled"], let sent = grant["sent_at_ms"] else { return false }
    let reserved = "00000000-0000-4000-8000-000000000000"
    let raw:[String:Any] = ["v":1,"type":"hello","account_key":key,"epoch":epoch,
      "transfer_id":UUID().uuidString.lowercased(),"workout_id":reserved,"enabled":enabled,"sent_at_ms":sent]
    guard let bytes = try? JSONSerialization.data(withJSONObject:raw) else { return false }
    return queueBackgroundControl(String(decoding:bytes,as:UTF8.self))
  }

  private func configureBackground(key: String, enabled: Bool) throws -> String? {
    guard let peer = peerIdentity() else { return nil }
    let old = try storedBackgroundGrant()
    let same = old?["peer"] as? String == peer && old?["account_key"] as? String == key &&
      old?["enabled"] as? Bool == enabled
    let now = Int64(Date().timeIntervalSince1970*1000)
    if same, let epoch = old?["epoch"] as? String, let last = old?["sent_at_ms"] as? Int64, now-last < 300_000 {
      // No heartbeat radio traffic just to keep a background grant alive.
      return epoch
    }
    if !same {
      cancelBackgroundTransfers()
      if let previous = old?["account_key"] as? String, hex(previous,count:64) {
        let inbox = try backgroundInbox(previous)
        try FileManager.default.removeItem(at:inbox)
      }
    }
    let epoch = same ? (old?["epoch"] as? String ?? UUID().uuidString.lowercased()) : UUID().uuidString.lowercased()
    let sent = max(now,(old?["sent_at_ms"] as? Int64 ?? 0)+1)
    let grant:[String:Any] = ["peer":peer,"account_key":key,"epoch":epoch,"enabled":enabled,"sent_at_ms":sent]
    try writeBackgroundGrant(grant)
    _ = announceBackground(grant)
    return epoch
  }

  private func revokeBackground(key: String) throws {
    guard let old = try storedBackgroundGrant(), old["account_key"] as? String == key else { return }
    cancelBackgroundTransfers()
    var revoked = old
    revoked["enabled"] = false
    revoked["epoch"] = UUID().uuidString.lowercased()
    revoked["sent_at_ms"] = max(Int64(Date().timeIntervalSince1970*1000),(old["sent_at_ms"] as? Int64 ?? 0)+1)
    // Persist revocation before attempting OS delivery. A late incoming
    // file fails the generation check even while Flutter is not running.
    try writeBackgroundGrant(revoked)
    if revoked["peer"] as? String == peerIdentity() {
      _ = announceBackground(revoked)
    }
    let inbox = try backgroundInbox(key)
    try FileManager.default.removeItem(at:inbox)
  }

  private func invalidateBackgroundPeerIfChanged() {
    guard let old = try? storedBackgroundGrant(), let key = old["account_key"] as? String,
          old["peer"] as? String != peerIdentity() else { return }
    // No revocation announcement to a *different* watch.
    cancelBackgroundTransfers()
    try? FileManager.default.removeItem(at:grantURL())
    if let directory = try? backgroundInbox(key) { try? FileManager.default.removeItem(at:directory) }
  }

  private func stageBackgroundSynchronously(_ text: String, packet: Data?) {
    let work = { [weak self] in self?.stageBackground(text,packet:packet) }
    if Thread.isMainThread { _ = work() } else { _ = DispatchQueue.main.sync(execute:work) }
  }

  private func stageBackground(_ text: String, packet: Data?) {
    guard let grant = try? readBackgroundGrant(),
          let object = backgroundObject(text,grant:grant,allowed:["file","receipt","deleted"]),
          let key = object["account_key"] as? String, let id = object["transfer_id"] as? String,
          let type = object["type"] as? String else { return }
    if type == "file" {
      guard let packet, packet.count == object["size"] as? Int,
            routeDigest(packet) == object["sha256"] as? String else { return }
    } else if packet != nil { return }
    do {
      let directory = try backgroundInbox(key)
      let url = directory.appendingPathComponent(id + ".inbox")
      let existing = try FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil)
      // 16 bounded entries (~64 MiB worst case); never evict an accepted
      // pending packet to make room. No ACK, so the sender can retry.
      guard FileManager.default.fileExists(atPath:url.path) || existing.count < 16 else { return }
      var entry:[String:Any] = ["metadata":text]
      if let packet { entry["packet"] = packet }
      let bytes = try PropertyListSerialization.data(fromPropertyList:entry,format:.binary,options:0)
      if FileManager.default.fileExists(atPath:url.path) {
        guard try Data(contentsOf:url) == bytes else { return }
      } else {
        try protectedWrite(bytes,to:url)
      }
      routeChannel?.invokeMethod("backgroundPending",arguments:nil)
    } catch { }
  }
}
