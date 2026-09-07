import Foundation
#if os(iOS) || os(watchOS)
import WatchConnectivity

/// Delegate callbacks hop to the main actor; only immutable Data crosses the boundary.
final class WatchBridge: NSObject, WCSessionDelegate, @unchecked Sendable {
    @MainActor private weak var model: InboxModel?
    @MainActor init(model: InboxModel) {
        self.model = model
        super.init()
        if WCSession.isSupported() { WCSession.default.delegate = self; WCSession.default.activate() }
    }
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            #if os(watchOS)
            sendPending()
            #else
            sendSnapshot()
            #endif
        }
    }
    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif
    func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            #if os(watchOS)
            sendPending()
            #else
            sendSnapshot()
            #endif
        }
    }
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { receive(userInfo) }
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { receive(message) }
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) { receive(applicationContext) }
    private func receive(_ value: [String: Any]) {
        guard let data = value["envelope"] as? Data else { return }
        Task { @MainActor in
            guard let packet = try? JSONDecoder().decode(WatchPacket.self, from: data), let model else { return }
            #if os(iOS)
            if let action = packet.action { model.receiveAction(action) }
            if packet.refresh == true { await model.synchronize(); sendSnapshot() }
            #else
            if let id = packet.receiptID, let item = packet.receipt { model.receiveReceipt(id: id, item: item) }
            if let id = packet.rejectedID, let problem = packet.problem { model.receiveRejection(id: id, problem: problem) }
            if let items = packet.items { model.receiveSnapshot(items, date: packet.date) }
            #endif
        }
    }
    @MainActor private func send(_ packet: WatchPacket, durable: Bool) {
        let session = WCSession.default
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard session.activationState == .activated, let data = try? encoder.encode(packet) else { return }
        let payload: [String: Any] = ["envelope": data]
        if durable && !session.outstandingUserInfoTransfers.contains(where: { ($0.userInfo["envelope"] as? Data) == data }) {
            session.transferUserInfo(payload)
        }
        if session.isReachable { session.sendMessage(payload, replyHandler: nil, errorHandler: { _ in }) }
    }
    @MainActor func sendPending() {
        guard let model else { return }
        for action in model.state.pending where action.problem == nil { send(WatchPacket(action: action), durable: true) }
        send(WatchPacket(refresh: true), durable: false)
    }
    @MainActor func sendReceipt(id: UUID, item: InboxItem) {
        send(WatchPacket(receiptID: id, receipt: item.watchSummary), durable: true)
    }
    @MainActor func sendRejection(id: UUID, problem: String) {
        send(WatchPacket(rejectedID: id, problem: problem), durable: true)
    }
    @MainActor func sendSnapshot() {
        guard let model, WCSession.default.activationState == .activated else { return }
        let packet = WatchPacket(items: Array(model.state.items.filter { $0.state == "active" }.prefix(10)).map(\.watchSummary), date: model.state.lastRefresh)
        guard let data = try? JSONEncoder().encode(packet) else { return }
        do { try WCSession.default.updateApplicationContext(["envelope": data]) }
        catch { model.notice = "Inbox updated. Watch will refresh when connected." }
    }
}
#else
/// macOS talks to the host directly; the phone owns the watch relay.
@MainActor final class WatchBridge {
    init(model: InboxModel) {}
    func sendReceipt(id: UUID, item: InboxItem) {}
    func sendRejection(id: UUID, problem: String) {}
    func sendSnapshot() {}
}
#endif
