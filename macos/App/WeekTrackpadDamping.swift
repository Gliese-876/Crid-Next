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

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, event.window === window,
                      bounds.contains(convert(event.locationInWindow, from: nil)) else { return event }
                return WeekTrackpadDamping.slowed(event)
            }
        }

        func stopMonitoring() {
            guard let monitor else { return }
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    static func slowed(_ event: NSEvent) -> NSEvent {
        guard event.hasPreciseScrollingDeltas,
              !event.phase.isEmpty || !event.momentumPhase.isEmpty,
              abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY),
              let source = event.cgEvent, let copy = source.copy() else { return event }

        let scale = event.momentumPhase.isEmpty ? 0.75 : 0.50
        // Core Graphics couples the delta fields. Read from the original and set the pixel deltas last.
        for field in wheelDeltaFields {
            copy.setDoubleValueField(field, value: source.getDoubleValueField(field) * scale)
        }
        copy.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64((event.scrollingDeltaY * scale).rounded()))
        copy.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64((event.scrollingDeltaX * scale).rounded()))
        return NSEvent(cgEvent: copy) ?? event
    }

    private static let wheelDeltaFields: [CGEventField] = [
        .scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
        .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2
    ]
}
