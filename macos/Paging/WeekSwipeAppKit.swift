import AppKit

extension WeekSwipeGesture.Event {
    init(scroll event: NSEvent) {
        self.init(phase: Self.phase(of: event), x: event.scrollingDeltaX, y: event.scrollingDeltaY,
                  timestamp: event.timestamp)
    }

    private static func phase(of event: NSEvent) -> WeekSwipeGesture.Phase {
        if !event.momentumPhase.isEmpty { return .momentum }
        if event.phase.contains(.cancelled) { return .cancelled }
        if event.phase.contains(.ended) { return .ended }
        if event.phase.contains(.began) { return .began }
        if event.phase.contains(.mayBegin) { return .mayBegin }
        if !event.phase.isEmpty { return .changed }
        // Precise scroll samples without a contact phase cannot start another turn.
        return event.hasPreciseScrollingDeltas ? .momentum : .wheel
    }
}
