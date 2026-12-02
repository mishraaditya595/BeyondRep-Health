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
        onMain { $0.receive(userInfo: userInfo) }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        onMain { $0.setPhoneReachable(reachable) }
    }

    /// A live message from the iPhone's open app (`["json": String]`), the
    /// fallback when the workout session is not mirrored. No reply is used.
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let json = message["json"] as? String else { return }
        onMain { $0.receive(liveMessage: Data(json.utf8)) }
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

    private static func probeDirectory() throws -> URL {
        var directory = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ).appendingPathComponent("p0b-synthetic-probe", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        guard try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
        else { throw CocoaError(.fileWriteUnknown) }
        return directory
    }

    @MainActor
    func sendSyntheticRouteProbe() -> String {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated
        else { return "Pair and activate the phone first." }
        let session = WCSession.default
        guard !session.outstandingFileTransfers.contains(where: {
            Self.probeId($0.file.metadata, direction: "watch_to_phone") != nil
        }) else { return "Probe already queued." }
        do {
            let directory = try Self.probeDirectory()
            let id = UUID()
            let source = directory.appendingPathComponent("outgoing.bin")
            let manifest = directory.appendingPathComponent("probe-id")
            let echo = directory.appendingPathComponent("echo.bin")
            if FileManager.default.fileExists(atPath: echo.path) {
                try FileManager.default.removeItem(at: echo)
            }
            try Self.syntheticPayload().write(to: source, options: .atomic)
            try Data(id.uuidString.utf8).write(to: manifest, options: .atomic)
            session.transferFile(source, metadata: ["p0b_probe": id.uuidString, "direction": "watch_to_phone"])
            return "1 MiB queued. Check receipt after reconnect."
        } catch {
            return "Could not stage synthetic probe."
        }
    }

    @MainActor
    func syntheticRouteProbeStatus() -> String {
        do {
            let directory = try Self.probeDirectory()
            let source = directory.appendingPathComponent("outgoing.bin")
            let echo = directory.appendingPathComponent("echo.bin")
            guard (try? Data(contentsOf: source)) == Self.syntheticPayload()
            else { return "No retained probe." }
            if (try? Data(contentsOf: echo)) == Self.syntheticPayload() {
                return "Round trip verified: 1 MiB each way. Source retained."
            }
            return "Source retained; waiting for echo."
        } catch {
            return "Probe storage unavailable."
        }
    }

    @MainActor
    func clearSyntheticRouteProbe() -> String {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated
        else { return "Activate the session first." }
        guard !WCSession.default.outstandingFileTransfers.contains(where: {
            Self.probeId($0.file.metadata, direction: "watch_to_phone") != nil
        }) else { return "Wait until the transfer leaves the queue." }
        do {
            let directory = try Self.probeDirectory()
            try FileManager.default.removeItem(at: directory)
            return "Synthetic probe cleared."
        } catch {
            return "Could not clear probe."
        }
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let id = Self.probeId(file.metadata, direction: "phone_to_watch") else { return }
        do {
            let directory = try Self.probeDirectory()
            let manifest = directory.appendingPathComponent("probe-id")
            guard let raw = try? String(contentsOf: manifest, encoding: .utf8),
                  UUID(uuidString: raw) == id,
                  let bytes = try Self.probeBytes(file) else { return }
            // Read and persist before returning: the incoming file is temporary.
            try bytes.write(to: directory.appendingPathComponent("echo.bin"), options: .atomic)
        } catch {
            // Status remains pending; never report a receipt for a failed write.
        }
    }
#endif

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
