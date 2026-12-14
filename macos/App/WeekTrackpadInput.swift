// Adapted from Fangyuanz06’s macOS paging work in Crid Next #3.
import AppKit
import SwiftUI

struct WeekTrackpadInput: NSViewRepresentable {
    let receive: (WeekSwipeGesture.Event, CGFloat, Bool) -> Bool

    func makeNSView(context: Context) -> CaptureView {
        let view = CaptureView()
        view.receive = receive
        return view
    }

    func updateNSView(_ view: CaptureView, context: Context) {
        view.receive = receive
    }

    static func dismantleNSView(_ view: CaptureView, coordinator: Void) {
        view.stopMonitoring()
        view.receive = nil
    }

    final class CaptureView: NSView {
        var receive: ((WeekSwipeGesture.Event, CGFloat, Bool) -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, let window, window.attachedSheet == nil else { return event }
                guard event.window === window || (event.window == nil && window.isKeyWindow) else { return event }

                var sample = WeekSwipeGesture.Event(scroll: event)
                if sample.phase == .began {
                    sample.firstSampleInterval = window.screen?.minimumRefreshInterval
                }

                // Once contact starts, the gesture keeps its owner even outside the board.
                var inside = false
                if sample.phase == .began || sample.phase == .wheel {
                    let location = event.window == nil ? window.convertPoint(fromScreen: event.locationInWindow)
                                                       : event.locationInWindow
                    inside = bounds.contains(convert(location, from: nil))
                }
                return receive?(sample, bounds.width, inside) == true ? nil : event
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func stopMonitoring() {
            guard let monitor else { return }
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }

    }
}
