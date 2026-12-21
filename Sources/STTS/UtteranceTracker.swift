import Foundation

/// A line given to an engine: its `id` (the `STtsEvent.id` of its events), its text, its current `state` (nil until it
/// started or ended) and `done()`, which returns how it ended.
@MainActor
public final class STtsUtterance: Identifiable {
    public let id: Int
    public let text: String
    public private(set) var state: STtsState?
    private var waiters: [CheckedContinuation<STtsState, Never>] = []

    init(id: Int, text: String) { self.id = id; self.text = text }

    /// A line of an app's own engine (`STts.utter` must return one): a fresh id, unique in the app beside every other
    /// engine's lines. The engine reports what becomes of it with `report(_:)` and gives the same id in its events.
    public convenience init(text: String) { self.init(id: UtteranceTracker.nextId(), text: text) }

    /// For an app's own engine: the line `started` (at most once, before its end), then exactly one of `done`,
    /// `interrupted`, `error`. Later reports, and `started` after any state, are ignored (DESIGN T8).
    public func report(_ s: STtsState) {
        if let current = state, current.ended { return }
        if s == .started && state != nil { return }
        set(s)
    }

    /// How the line ended: `.done`, `.interrupted` or `.error` (at once when it already did).
    public func done() async -> STtsState {
        if let s = state, s.ended { return s }
        return await withCheckedContinuation { waiters.append($0) }
    }

    fileprivate func set(_ s: STtsState) {
        state = s
        guard s.ended else { return }
        let w = waiters
        waiters = []
        w.forEach { $0.resume(returning: s) }
    }
}

/// The lines an engine was given and what became of them: each id gets `started` at most once, before its end, and
/// exactly one end; later reports for it are dropped. Ids are unique in the app, whichever engine gives them.
@MainActor
final class UtteranceTracker {
    private static var last = 0
    static func nextId() -> Int { last += 1; return last }

    private(set) var open: [Int: STtsUtterance] = [:]
    private var order: [Int] = []
    private var sinks: [UUID: (STtsEvent) -> Void] = [:]

    /// The lines not ended, oldest first.
    var openIds: [Int] { order }

    func add(_ text: String) -> STtsUtterance {
        let u = STtsUtterance(id: Self.nextId(), text: text)
        open[u.id] = u
        order.append(u.id)
        return u
    }

    func report(_ id: Int, _ state: STtsState, error: String? = nil) {
        guard let u = open[id] else { return }
        if state == .started {
            guard u.state == nil else { return }
            u.set(.started)
            emit(STtsEvent(id, .started))
            return
        }
        open[id] = nil
        order.removeAll { $0 == id }
        u.set(state)
        emit(STtsEvent(id, state, error: error))
    }

    /// Every line not ended: interrupted (a stop, an interrupting line).
    func interruptAll() {
        for id in order { report(id, .interrupted) }
    }

    @discardableResult
    func subscribe(_ f: @escaping (STtsEvent) -> Void) -> UUID {
        let k = UUID()
        sinks[k] = f
        return k
    }

    func unsubscribe(_ k: UUID) { sinks[k] = nil }

    private func emit(_ e: STtsEvent) { for f in sinks.values { f(e) } }

    /// A new stream of the events from now on; it ends when the consumer stops iterating.
    func stream() -> AsyncStream<STtsEvent> {
        AsyncStream { c in
            let k = self.subscribe { c.yield($0) }
            c.onTermination = { [weak self] _ in Task { @MainActor in self?.unsubscribe(k) } }
        }
    }
}
