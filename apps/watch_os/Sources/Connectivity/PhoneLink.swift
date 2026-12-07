import Foundation
import WatchConnectivity
#if canImport(BeyondRepWatchCore)
import BeyondRepWatchCore
#endif

/// Receives the phone's application context and one-off user info and hands
/// them to the model. The only thing sent back is an `ack` (ids and a result,
/// never health values) for each message the watch stored.
final class PhoneLink: NSObject, WCSessionDelegate {
    private weak var model: AppModel?

    @MainActor
    init(model: AppModel) {
        self.model = model
        super.init()
        model.link = self
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func session(
        _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?
    ) {
        guard activationState == .activated else { return }
        let reachable = session.isReachable
        // transferUserInfo queues while the phone is away, so send either way.
        onMain {
            $0.setPhoneReachable(reachable)
            $0.sendQueued()
        }
        // The context the phone sent while the watch app was not running.
        let context = session.receivedApplicationContext
        deliver(context: context)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        deliver(context: applicationContext)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        if userInfo.count == 1, let json = userInfo["route_bg_v1"] as? String,
           json.utf8.count <= 2048, session.activationState == .activated, session.isCompanionAppInstalled {
            let work = { [weak model] in
                MainActor.assumeIsolated { model?.receiveBackgroundRouteControl(json) }
            }
            if Thread.isMainThread { _ = work() } else { _ = DispatchQueue.main.sync(execute: work) }
            return
        }
        onMain { $0.receive(userInfo: userInfo) }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        onMain { $0.setPhoneReachable(reachable) }
    }

    /// A live message from the iPhone's open app (`["json": String]`), the
    /// fallback when the workout session is not mirrored. No reply is used.
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if let route = message["route_v1"] as? String, message.count == 1 {
            guard session.activationState == .activated, session.isCompanionAppInstalled,
                  route.utf8.count <= 2048 else { return }
            onMain { $0.receiveRouteControl(route) }
            return
        }
        guard let json = message["json"] as? String else { return }
        onMain { $0.receive(liveMessage: Data(json.utf8)) }
    }

    /// Copy into bounded memory before the delegate returns: WC owns the
    /// temporary receive URL. No receipt until the protected archive commits.
    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard session.activationState == .activated, session.isCompanionAppInstalled,
              let metadata = file.metadata, metadata.count == 1,
              let json = (metadata["route_bg_v1"] ?? metadata["route_v1"]) as? String,
              let wire = try? RouteWire(json: json), wire.type == "file",
              let size = wire.size,
              let handle = try? FileHandle(forReadingFrom: file.fileURL)
        else {
            // Route bytes in the unprotected inbox are deleted even when
            // nothing usable arrived.
            try? FileManager.default.removeItem(at: file.fileURL)
            return
        }
        // WatchConnectivity leaves the delivered file in the app container,
        // which is neither protected nor excluded from backup, so it goes as
        // soon as the bounded packet is in memory.
        defer {
            try? handle.close()
            try? FileManager.default.removeItem(at: file.fileURL)
        }
        guard let bytes = try? handle.read(upToCount: size + 1), bytes.count == size else { return }
        if metadata["route_bg_v1"] != nil {
            // The app model is native; commit before returning from the WC
            // delegate so process suspension cannot discard an accepted file.
            let work = { [weak model] in
                MainActor.assumeIsolated { model?.receiveBackgroundRouteFile(json, packet: bytes) }
            }
            if Thread.isMainThread { _ = work() } else { _ = DispatchQueue.main.sync(execute: work) }
        } else {
            onMain { $0.receiveRouteFile(json, packet: bytes) }
        }
    }

    @MainActor
    func sendRouteControl(_ json: String) {
        guard json.utf8.count <= 2048, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isCompanionAppInstalled, session.isReachable else { return }
        session.sendMessage(["route_v1": json], replyHandler: nil, errorHandler: nil)
    }

    @MainActor
    func sendBackgroundControl(_ json: String) {
        guard let wire = try? RouteWire(json:json), WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isCompanionAppInstalled else { return }
        let queued = session.outstandingUserInfoTransfers.filter { $0.userInfo["route_bg_v1"] != nil }
        guard queued.count < 32, !queued.contains(where: {
            guard let raw = $0.userInfo["route_bg_v1"] as? String, let previous = try? RouteWire(json:raw) else { return false }
            return previous.type == wire.type && previous.epoch == wire.epoch && previous.workoutId == wire.workoutId && previous.digest == wire.digest
        }) else { return }
        session.transferUserInfo(["route_bg_v1":json])
    }

    @MainActor
    @discardableResult
    func sendBackgroundFile(_ json: String, packet: Data, directory: URL) -> Bool {
        guard let wire = try? RouteWire(json:json), wire.type == "file", wire.size == packet.count,
              WCSession.isSupported() else { return false }
        let session = WCSession.default
        let queued = session.outstandingFileTransfers.filter { $0.file.metadata?["route_bg_v1"] != nil || $0.file.metadata?["route_v1"] != nil }
        guard session.activationState == .activated, session.isCompanionAppInstalled,
              queued.count < 4, !queued.contains(where: {
                  guard let raw = ($0.file.metadata?["route_bg_v1"] ?? $0.file.metadata?["route_v1"]) as? String,
                        let previous = try? RouteWire(json:raw) else { return false }
                  return previous.accountKey == wire.accountKey && previous.workoutId == wire.workoutId
              }) else { return false }
        let url = directory.appendingPathComponent(wire.transferId + ".route")
        do {
            try packet.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
            var checked = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try checked.setResourceValues(values)
            guard try checked.resourceValues(forKeys:[.isExcludedFromBackupKey]).isExcludedFromBackup == true
            else { try? FileManager.default.removeItem(at:url); return false }
            _ = session.transferFile(url,metadata:["route_bg_v1":json])
            return true
        } catch { try? FileManager.default.removeItem(at:url); return false }
    }

    @MainActor
    func cleanOrphanRouteStaging(directory: URL) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        let paths = Set(WCSession.default.outstandingFileTransfers.map { $0.file.fileURL.path })
        if let files = try? FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil) {
            for file in files where file.pathExtension == "route" && !paths.contains(file.path) {
                try? FileManager.default.removeItem(at:file)
            }
        }
    }

    @MainActor
    func cancelBackgroundRoutes() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        for transfer in session.outstandingFileTransfers where transfer.file.metadata?["route_bg_v1"] != nil {
            transfer.cancel()
            try? FileManager.default.removeItem(at:transfer.file.fileURL)
        }
        for transfer in session.outstandingUserInfoTransfers where transfer.userInfo["route_bg_v1"] != nil {
            transfer.cancel()
        }
    }

    @MainActor
    func sendRouteFile(_ json: String, packet: Data, directory: URL) {
        guard let wire = try? RouteWire(json:json), wire.type == "file", wire.size == packet.count,
              WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isCompanionAppInstalled, session.isReachable,
              !session.outstandingFileTransfers.contains(where: { $0.file.metadata?["route_v1"] != nil })
        else { return }
        let url = directory.appendingPathComponent(wire.transferId + ".route")
        do {
            try packet.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
            var checked = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try checked.setResourceValues(values)
            guard try checked.resourceValues(forKeys:[.isExcludedFromBackupKey]).isExcludedFromBackup == true
            else { try? FileManager.default.removeItem(at:url); return }
            _ = session.transferFile(url,metadata:["route_v1":json])
        } catch { try? FileManager.default.removeItem(at:url) }
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        guard let metadata = fileTransfer.file.metadata,
              let json = (metadata["route_bg_v1"] ?? metadata["route_v1"]) as? String,
              let wire = try? RouteWire(json:json),
              fileTransfer.file.fileURL.lastPathComponent == wire.transferId + ".route"
        else { return }
        try? FileManager.default.removeItem(at:fileTransfer.file.fileURL)
        // Transport completion is not delivery; a committed receipt is required.
        onMain { $0.sendQueued() }
    }

    @MainActor
    func cancelRouteFiles() {
        guard WCSession.isSupported() else { return }
        for transfer in WCSession.default.outstandingFileTransfers
        where transfer.file.metadata?["route_v1"] != nil {
            transfer.cancel()
            try? FileManager.default.removeItem(at:transfer.file.fileURL)
        }
    }

    /// Sends one live message while the iPhone app is reachable. False when it
    /// is not: a live state is latest-wins and is never queued.
    func sendLive(json: String) -> Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return false }
        session.sendMessage(["json": json], replyHandler: nil, errorHandler: nil)
        return true
    }

    /// Queued by the system, so an ack survives the phone being away.
    func send(acks: [String]) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        for json in acks {
            WCSession.default.transferUserInfo(["json": json])
        }
    }

    /// Queues a finished workout for the phone. The system keeps the transfer
    /// until the phone receives it, so it survives the phone being away.
    func send(completed message: WatchMessage) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
            let data = try? message.jsonData()
        else { return }
        WCSession.default.transferUserInfo(["json": String(decoding: data, as: UTF8.self)])
    }

    /// Message ids of transfers still in flight, so one is not queued twice.
    func outstandingIds() -> Set<String> {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return [] }
        var ids = Set<String>()
        for transfer in WCSession.default.outstandingUserInfoTransfers where transfer.isTransferring {
            guard let text = transfer.userInfo["json"] as? String,
                let object = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
                let id = object["message_id"] as? String
            else { continue }
            ids.insert(id.lowercased())
        }
        return ids
    }

    private func deliver(context: [String: Any]) {
        onMain { $0.receive(applicationContext: context) }
    }

    /// Callbacks arrive on a background queue. One FIFO hop to the main queue
    /// keeps them in the order WatchConnectivity delivered them, which
    /// separate Tasks would not.
    private func onMain(_ work: @escaping @MainActor (AppModel) -> Void) {
        DispatchQueue.main.async { [weak model] in
            guard let model else { return }
            MainActor.assumeIsolated { work(model) }
        }
    }
}
