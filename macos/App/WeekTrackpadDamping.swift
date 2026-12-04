import AppKit
import SwiftUI

struct WeekTrackpadDamping: NSViewRepresentable {
    func makeNSView(context: Context) -> DampingView { DampingView() }

    func updateNSView(_ view: DampingView, context: Context) {}

    static func dismantleNSView(_ view: DampingView, coordinator: Void) {
        view.stopMonitoring()
    }

    final class DampingView: NSView {
        private var monitor: Any?
        private var swipe = WeekSwipeTravel()

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, event.window === window,
                      bounds.contains(convert(event.locationInWindow, from: nil)) else { return event }
                return WeekTrackpadDamping.slowed(event, horizontal: swipe.delta(for: event, width: bounds.width))
            }
        }

        func stopMonitoring() {
            guard let monitor else { return }
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    static func slowed(_ event: NSEvent, horizontal: CGFloat?) -> NSEvent {
        guard let horizontal, event.scrollingDeltaX != 0,
              let source = event.cgEvent, let copy = source.copy() else { return event }

        let scale = horizontal / event.scrollingDeltaX
        // Core Graphics couples the delta fields. Read from the original and set the pixel deltas last.
        for field in wheelDeltaFields {
            copy.setDoubleValueField(field, value: source.getDoubleValueField(field) * scale)
        }
        copy.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64((event.scrollingDeltaY * scale).rounded()))
        copy.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(horizontal))
        return NSEvent(cgEvent: copy) ?? event
    }

    private static let wheelDeltaFields: [CGEventField] = [
        .scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
        .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2
    ]
}

struct WeekSwipeTravel {
    private var distance: CGFloat = 0
    private var isHorizontal: Bool?

    mutating func delta(for event: NSEvent, width: CGFloat) -> CGFloat? {
        guard event.hasPreciseScrollingDeltas, width >= 1,
              !event.phase.isEmpty || !event.momentumPhase.isEmpty else { return nil }
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            distance = 0
            isHorizontal = nil
        }
        let x = event.scrollingDeltaX
        let y = event.scrollingDeltaY
        if isHorizontal == nil, x != 0 || y != 0 { isHorizontal = abs(x) > abs(y) }
        guard isHorizontal == true else { return nil }
        let scale = event.momentumPhase.isEmpty ? 0.75 : 0.50
        let boundary = width.rounded(.down)
        let target = min(boundary, max(-boundary, distance + (x * scale).rounded()))
        let accepted = target - distance
        distance = target
        return accepted
    }
}
