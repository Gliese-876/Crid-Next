import Foundation

enum WeekTurn: Int, CaseIterable, Sendable {
    case previous = -1
    case next = 1
}

/// One finger contact owns one drag. Momentum and stray changes never create a new contact.
struct WeekSwipeGesture {
    static let edgeStretchLimit: CGFloat = 0.035

    enum Phase: Equatable {
        case mayBegin, began, changed, ended, cancelled, momentum, wheel
    }

    struct Event {
        let phase: Phase
        let x: CGFloat
        let y: CGFloat
        let timestamp: TimeInterval
    }

    enum Update: Equatable {
        case passThrough
        case consume
        case move(CGFloat)
        case finish(WeekTurn?)
    }

    private struct Drag {
        let canTurn: Bool
        var isHorizontal: Bool?
        var pending = CGPoint.zero
        var travel: CGFloat = 0
    }

    private var drag: Drag?
    private var consumesMomentum = false
    private var lastHorizontalEvent: TimeInterval?

    mutating func update(_ event: Event, width: CGFloat, inside: Bool, canTurn: Bool) -> Update {
        guard width > 0, width.isFinite, event.x.isFinite, event.y.isFinite else { return .passThrough }

        switch event.phase {
        case .mayBegin:
            return .passThrough
        case .began:
            let reset = drag?.isHorizontal == true && drag?.canTurn == true
            consumesMomentum = false
            drag = inside ? Drag(canTurn: canTurn) : nil
            let movement = track(event, width: width)
            return reset && movement == .passThrough ? .move(0) : movement
        case .changed:
            return track(event, width: width)
        case .ended, .cancelled:
            defer { drag = nil }
            guard let drag, drag.isHorizontal == true else { return .passThrough }
            consumesMomentum = true
            lastHorizontalEvent = event.timestamp
            guard drag.canTurn, canTurn else { return .consume }
            let reachesThreshold = abs(drag.travel) * width >= 32
            if event.phase == .ended, reachesThreshold {
                return .finish(drag.travel < 0 ? .next : .previous)
            }
            return .finish(nil)
        case .momentum:
            guard consumesMomentum || drag?.isHorizontal == true else { return .passThrough }
            lastHorizontalEvent = event.timestamp
            return .consume
        case .wheel:
            guard inside, abs(event.x) > abs(event.y) else { return .passThrough }
            // A mouse can emit a burst with neither gesture nor momentum phases.
            // It is one turn until there has been a pause in horizontal input.
            let firstInBurst = lastHorizontalEvent.map { event.timestamp - $0 >= 0.5 } ?? true
            lastHorizontalEvent = event.timestamp
            guard drag == nil, firstInBurst, canTurn else { return .consume }
            consumesMomentum = true
            return .finish(event.x < 0 ? .next : .previous)
        }
    }

    mutating func interrupt() {
        if drag?.isHorizontal == true { consumesMomentum = true }
        drag = nil
    }

    private mutating func track(_ event: Event, width: CGFloat) -> Update {
        guard var drag else { return consumesMomentum ? .consume : .passThrough }
        var delta = event.x
        if drag.isHorizontal == nil {
            drag.pending.x += event.x
            drag.pending.y += event.y
            if max(abs(drag.pending.x), abs(drag.pending.y)) >= 5 {
                drag.isHorizontal = abs(drag.pending.x) > abs(drag.pending.y) * 1.12
                delta = drag.pending.x
            }
        }

        defer { self.drag = drag }
        guard drag.isHorizontal == true else { return .passThrough }
        lastHorizontalEvent = event.timestamp
        guard drag.canTurn else { return .consume }
        drag.travel = min(3, max(-3, drag.travel + 0.75 * delta / width))
        return .move(dragPosition(for: drag.travel))
    }

    private func dragPosition(for travel: CGFloat) -> CGFloat {
        let extra = abs(travel) - 1
        guard extra > 0 else { return travel }
        // Beyond one page the sheet stretches with increasing resistance.
        let stretch = Self.edgeStretchLimit * extra / (Self.edgeStretchLimit + extra)
        let position = 1 + stretch
        return travel < 0 ? -position : position
    }
}
