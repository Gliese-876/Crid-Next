import Foundation

enum WeekTurn: Int, CaseIterable, Sendable {
    case previous = -1
    case next = 1
}

/// One finger contact owns one drag. Momentum and stray changes never create a new contact.
struct WeekSwipeGesture {
    private static let trackingGain: CGFloat = 0.75
    private static let edgePullThreshold: CGFloat = 64
    private static let maximumPointsPerSecond: CGFloat = 840

    private static func edgeStretchLimit(for width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        return edgePullThreshold * trackingGain / (2 * width)
    }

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
        var turnIntent: CGFloat = 0
        var lastDirection: FloatingPointSign?
        var sampleTime: TimeInterval?
    }

    private var drag: Drag?
    private var consumesMomentum = false
    private var lastHorizontalEvent: TimeInterval?

    mutating func update(_ event: Event, width: CGFloat, inside: Bool, canTurn: Bool) -> Update {
        guard width > 0, width.isFinite, event.x.isFinite, event.y.isFinite, event.timestamp.isFinite else {
            return .passThrough
        }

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
            let position = abs(drag.position) * width >= 32 ? drag.position : drag.turnIntent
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
        drag?.position = 0
    }

    private mutating func track(_ event: Event, width: CGFloat) -> Update {
        guard var drag else { return consumesMomentum ? .consume : .passThrough }
        // AppKit timestamps are independent of how quickly the main thread drains its queue.
        // A pause grants at most one short step, and equal timestamps grant no extra distance.
        let elapsed = drag.sampleTime.map { max(0, min(1.0 / 30, event.timestamp - $0)) } ?? (1.0 / 120)
        drag.sampleTime = max(drag.sampleTime ?? event.timestamp, event.timestamp)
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
        let movement = Self.trackingGain * delta / width
        guard movement != 0 else { return .consume }
        // A brief flick can select a week before the sheet has had time to move 32 points.
        // Excess input only informs that decision. Reversing starts from the visible sheet.
        if drag.lastDirection != movement.sign {
            drag.turnIntent = drag.position
            drag.lastDirection = movement.sign
        }
        drag.turnIntent = max(-1, min(1, drag.turnIntent + movement))
        let target = dragPosition(from: drag.position, by: movement, width: width)
        let step = Self.maximumPointsPerSecond * elapsed / width
        let position = min(drag.position + step, max(drag.position - step, target))
        guard position != drag.position else { return .consume }
        drag.position = position
        return .move(position)
    }

    private func dragPosition(from position: CGFloat, by delta: CGFloat, width: CGFloat) -> CGFloat {
        let direction: CGFloat = delta < 0 ? -1 : 1
        let start = position * direction
        let end = start + abs(delta)
        guard end > 1 else { return position + delta }

        let limit = Self.edgeStretchLimit(for: width)
        guard start < 1 + limit else { return direction * (1 + limit) }
        // Resistance grows smoothly to a flat stop at the threshold. Recover the
        // remaining pull from the visible stretch so reversing never unwinds hidden travel.
        let visibleStretch = max(0, start - 1)
        let remaining = sqrt(max(0, 1 - visibleStretch / limit))
        let outwardTravel = end - max(1, start)
        let remainingAfterPull = max(0, remaining - outwardTravel / (2 * limit))
        return direction * (1 + limit * (1 - remainingAfterPull * remainingAfterPull))
    }
}
