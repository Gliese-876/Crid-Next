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
        var position: CGFloat = 0
        var unrevealedPosition: CGFloat = 0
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
            let position = abs(drag.position) * width >= 32 ? drag.position : drag.unrevealedPosition
            let reachesThreshold = abs(position) * width >= 32
            if event.phase == .ended, reachesThreshold {
                return .finish(position < 0 ? .next : .previous)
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

    mutating func resumeDisplayAfterLanding() {
        guard var drag, drag.canTurn, drag.isHorizontal == true, drag.position != 0 else { return }
        drag.unrevealedPosition = drag.position
        drag.position = 0
        self.drag = drag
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
        let movement = min(2, max(-2, 0.75 * delta / width))
        if movement != 0, movement.sign != drag.unrevealedPosition.sign {
            drag.unrevealedPosition = 0
        }
        drag.position = dragPosition(from: drag.position, by: movement)
        return .move(drag.position)
    }

    private func dragPosition(from position: CGFloat, by delta: CGFloat) -> CGFloat {
        let proposed = position + delta
        let limit = Self.edgeStretchLimit
        if abs(position) > 1, proposed.sign == position.sign {
            // A reversal acts on the displayed stretch, so it responds immediately.
            guard abs(proposed) > abs(position) else { return proposed }
            let remaining = max(0, 1 + limit - abs(position))
            let added = abs(delta) * remaining
            let stretch = remaining * added / (limit * limit + added)
            return position + (position < 0 ? -stretch : stretch)
        }
        let extra = abs(proposed) - 1
        guard extra > 0 else { return proposed }
        let stretched = 1 + limit * extra / (limit + extra)
        return proposed < 0 ? -stretched : stretched
    }
}
