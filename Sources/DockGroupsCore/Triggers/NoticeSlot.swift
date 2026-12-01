import Foundation

/// One notice panel on screen at a time, across the app (session-clock.md §3.3): the trigger notice
/// (`TriggerNoticePresenting`) and the session clock's limit notice (`SessionLimitNoticePresenting`)
/// each take the slot before showing and give it back when they close. A notice that asks while
/// another shows waits for it, first come first served; one withdrawn while it waits (its firing
/// was replaced, its session ended) never shows.
@MainActor
public final class NoticeSlot {
    /// A request for the slot.
    public struct Ticket: Hashable, Sendable {
        let id = UUID()

        public init() {}
    }

    /// The notice showing now.
    public private(set) var holder: Ticket?
    private var waiting: [(ticket: Ticket, continuation: CheckedContinuation<Bool, Never>)] = []

    /// How many notices wait for the slot.
    public var waitingCount: Int { waiting.count }

    public init() {}

    /// Returns `true` once `ticket` holds the slot, or `false` when it was withdrawn
    /// (`release(_:)`) before its turn came.
    public func acquire(_ ticket: Ticket) async -> Bool {
        if holder == nil, waiting.isEmpty {
            holder = ticket
            return true
        }
        return await withCheckedContinuation { continuation in
            waiting.append((ticket, continuation))
        }
    }

    /// Gives the slot back (the notice closed) or withdraws a waiting ticket; the next waiting
    /// notice gets the slot. Unknown tickets are ignored.
    public func release(_ ticket: Ticket) {
        if holder == ticket {
            holder = nil
            grantNext()
        } else if let index = waiting.firstIndex(where: { $0.ticket == ticket }) {
            waiting.remove(at: index).continuation.resume(returning: false)
        }
    }

    private func grantNext() {
        guard holder == nil, !waiting.isEmpty else { return }
        let next = waiting.removeFirst()
        holder = next.ticket
        next.continuation.resume(returning: true)
    }
}
