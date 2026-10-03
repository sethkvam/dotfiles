import Foundation

public enum DeliveryError: Error, LocalizedError, Equatable {
    case invalidDraft, invalidOrigin, conflictingRequest, busyItem, connectionBusy, destinationLocked, rejected(Int), incompatibleServer, invalidReceipt
    public var errorDescription: String? {
        switch self {
        case .invalidDraft: "Check the title, notes, workflow, labels, and HTTP links."
        case .invalidOrigin: "Enter the inbox’s HTTPS origin, without a path, login, query, or fragment."
        case .conflictingRequest: "This request ID already belongs to different content."
        case .busyItem: "This item already has a queued change. Resolve it before editing again."
        case .connectionBusy: "Wait for the current connection attempt to finish."
        case .destinationLocked: "This device is linked to an inbox. Changing hosts requires reconciling its queue and paired watch first."
        case .rejected(409): "The item changed on the Mac. Review the latest version before replacing this queued edit."
        case .rejected(403): "Connection denied. Check Tailscale and the configured inbox origin."
        case .rejected: "The host rejected this action. Review its fields and retry."
        case .incompatibleServer: "Update the Mac inbox service to support edit receipts."
        case .invalidReceipt: "The host did not return a valid receipt. The action remains queued."
        }
    }
}
