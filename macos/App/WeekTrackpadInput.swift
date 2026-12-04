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
                let location: NSPoint
                if event.window === window {
                    location = event.locationInWindow
                } else if event.window == nil, window.isKeyWindow {
                    location = window.convertPoint(fromScreen: event.locationInWindow)
                } else {
                    return event
                }

                let sample = WeekSwipeGesture.Event(scroll: event)
                let inside = bounds.contains(convert(location, from: nil))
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
