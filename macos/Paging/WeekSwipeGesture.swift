// Adapted from Fangyuanz06’s macOS paging work in Crid Next #3.
import Foundation

enum WeekTurn: Int, CaseIterable, Sendable {
    case previous = -1
    case next = 1
}

/// One finger contact owns one drag. Momentum and stray changes never create a new contact.
struct WeekSwipeGesture {
    private static let horizontalActivation: CGFloat = 1
    static let axisLockDistance: CGFloat = 4
    private static let turnDistance: CGFloat = 12
    static let maximumEdgeStretch: CGFloat = 32
    static let maximumPointsPerSecond: CGFloat = 1_200

    enum Phase: Equatable {
        case mayBegin, began, changed, ended, cancelled, momentum, wheel
    }

    struct Event {
        let phase: Phase
        let x: CGFloat
        let y: CGFloat
        let timestamp: TimeInterval
        var firstSampleInterval: TimeInterval?
    }

    enum Update: Equatable {
        case passThrough
        case yieldToVertical
        case consume
        case move(CGFloat)
        case finish(WeekTurn?)
    }

    private enum Axis {
        case undecided, tentativeHorizontal, horizontal, vertical

        var tracksHorizontal: Bool { self == .tentativeHorizontal || self == .horizontal }
    }

    private struct Drag {
        var axis = Axis.undecided
        var pending = CGPoint.zero
        var position: CGFloat = 0
        var turnIntent: CGFloat = 0
        var lastDirection: FloatingPointSign?
        var sampleTime: TimeInterval?
        var motionTime: TimeInterval?
        var velocity: CGFloat = 0
    }

    private var drag: Drag?
    private var consumesMomentum = false
    private var lastHorizontalEvent: TimeInterval?
    private(set) var releaseVelocity: CGFloat = 0

    mutating func update(_ event: Event, width: CGFloat, inside: Bool) -> Update {
        guard width > 0, width.isFinite, event.x.isFinite, event.y.isFinite, event.timestamp.isFinite else {
            return .passThrough
        }

        switch event.phase {
        case .mayBegin:
            return .passThrough
        case .began:
            let reset = drag?.axis.tracksHorizontal == true
            releaseVelocity = 0
            consumesMomentum = false
            drag = inside ? Drag() : nil
            let movement = track(event, width: width)
            return reset && movement == .passThrough ? .move(0) : movement
        case .changed:
            return track(event, width: width)
        case .ended, .cancelled:
            defer { drag = nil }
            releaseVelocity = 0
            guard let drag, drag.axis.tracksHorizontal else { return .passThrough }
            consumesMomentum = true
            lastHorizontalEvent = event.timestamp
            let position = abs(drag.position) >= Self.turnDistance ? drag.position : drag.turnIntent
            let reachesThreshold = abs(position) >= Self.turnDistance
            if event.phase == .ended, reachesThreshold {
                if let motionTime = drag.motionTime {
                    // A finger that pauses before lifting should release from rest.
                    let age = max(0, event.timestamp - motionTime)
                    let recent = min(1, max(0, (0.12 - age) / 0.08))
                    releaseVelocity = drag.velocity * recent
                }
                return .finish(position < 0 ? .next : .previous)
            }
            return .finish(nil)
        case .momentum:
            guard consumesMomentum || drag?.axis.tracksHorizontal == true else { return .passThrough }
            lastHorizontalEvent = event.timestamp
            return .consume
        case .wheel:
            guard inside, abs(event.x) > abs(event.y) else { return .passThrough }
            // A mouse can emit a burst with neither gesture nor momentum phases.
            // It is one turn until there has been a pause in horizontal input.
            let firstInBurst = lastHorizontalEvent.map { event.timestamp - $0 >= 0.5 } ?? true
            lastHorizontalEvent = event.timestamp
            guard drag == nil, firstInBurst else { return .consume }
            consumesMomentum = true
            releaseVelocity = 0
            return .finish(event.x < 0 ? .next : .previous)
        }
    }

    mutating func interrupt() {
        if drag?.axis.tracksHorizontal == true { consumesMomentum = true }
        drag = nil
        releaseVelocity = 0
    }

    private mutating func track(_ event: Event, width: CGFloat) -> Update {
        guard var drag else { return consumesMomentum ? .consume : .passThrough }
        defer { self.drag = drag }
        // AppKit timestamps are independent of how quickly the main thread drains its queue.
        // A pause grants at most one short step, and equal timestamps grant no extra distance.
        // A began event can already carry movement. Only that packet lacks a prior
        // timestamp. Bound it by one refresh, or ten points without a known screen.
        let elapsed: TimeInterval
        if let previous = drag.sampleTime {
            elapsed = max(0, event.timestamp - previous)
        } else if let interval = event.firstSampleInterval, interval.isFinite, interval > 0 {
            elapsed = interval
        } else {
            elapsed = 10 / Self.maximumPointsPerSecond
        }
        drag.sampleTime = max(drag.sampleTime ?? event.timestamp, event.timestamp)
        var delta = event.x
        if drag.axis == .undecided || drag.axis == .tentativeHorizontal {
            drag.pending.x += event.x
            drag.pending.y += event.y
            let horizontal = abs(drag.pending.x)
            let vertical = abs(drag.pending.y)
            // Show the first horizontal point, but let a vertical scroll reclaim a diagonal start.
            if vertical >= Self.axisLockDistance, vertical > horizontal * 1.12 {
                let hadMoved = drag.axis == .tentativeHorizontal
                drag.axis = .vertical
                return hadMoved ? .yieldToVertical : .passThrough
            }
            if horizontal >= Self.horizontalActivation, horizontal > vertical * 1.12 {
                if drag.axis == .undecided { delta = drag.pending.x }
                drag.axis = horizontal >= Self.axisLockDistance ? .horizontal : .tentativeHorizontal
            }
        }

        guard drag.axis.tracksHorizontal else { return .passThrough }
        if drag.axis == .tentativeHorizontal, delta == 0, event.y != 0 { return .passThrough }
        lastHorizontalEvent = event.timestamp
        guard delta != 0 else { return .consume }
        // A brief flick can select a week before the sheet has reached the turn distance.
        // Excess input only informs that decision. Reversing starts from the visible sheet.
        if drag.lastDirection != delta.sign {
            drag.turnIntent = drag.position
            drag.lastDirection = delta.sign
        }
        drag.turnIntent = max(-width, min(width, drag.turnIntent + delta))
        let target = dragPosition(from: drag.position, by: delta, width: width)
        let step = Self.maximumPointsPerSecond * min(1.0 / 30, elapsed)
        let position = min(drag.position + step, max(drag.position - step, target))
        guard position != drag.position else { return .consume }
        // Measure the displayed motion, so a burst above the rate cap cannot amplify the release.
        let speed = (position - drag.position) / elapsed
        let blend = drag.motionTime == nil || speed.sign != drag.velocity.sign ? 1 : -expm1(-elapsed / 0.025)
        drag.velocity += (speed - drag.velocity) * blend
        drag.motionTime = event.timestamp
        drag.position = position
        return .move(position / width)
    }

    private func dragPosition(from position: CGFloat, by delta: CGFloat, width: CGFloat) -> CGFloat {
        let direction: CGFloat = delta < 0 ? -1 : 1
        let start = position * direction
        let end = start + abs(delta)
        guard end > width else { return position + delta }

        let limit = Self.maximumEdgeStretch
        guard start < width + limit else { return direction * (width + limit) }
        // Resistance grows smoothly to a flat stop at the threshold. Recover the
        // remaining pull from the visible stretch so reversing never unwinds hidden travel.
        let visibleStretch = max(0, start - width)
        let remaining = sqrt(max(0, 1 - visibleStretch / limit))
        let outwardTravel = end - max(width, start)
        let remainingAfterPull = max(0, remaining - outwardTravel / (2 * limit))
        return direction * (width + limit * (1 - remainingAfterPull * remainingAfterPull))
    }
}
