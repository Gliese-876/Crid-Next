import AppKit
import SwiftUI

struct WeekSwipeView: NSViewRepresentable {
    let changeWeek: (Int) -> Void

    func makeNSView(context: Context) -> WeekSwipeCapture {
        let view = WeekSwipeCapture()
        view.changeWeek = changeWeek
        return view
    }

    func updateNSView(_ view: WeekSwipeCapture, context: Context) {
        view.changeWeek = changeWeek
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: WeekSwipeCapture, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height else { return nil }
        return CGSize(width: width, height: height)
    }

    static func dismantleNSView(_ view: WeekSwipeCapture, coordinator: ()) {
        view.stopMonitoring()
    }
}

final class WeekSwipeCapture: NSView {
    var changeWeek: ((Int) -> Void)?
    private var monitor: Any?
    private var swipe = WeekSwipeTracker()
    private var lastUnphasedScroll: TimeInterval?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopMonitoring()
        guard window != nil else { return }
        // Two-finger trackpad pans arrive as precise scroll-wheel events in AppKit.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            return handleScroll(event)
        }
    }

    func stopMonitoring() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        swipe = WeekSwipeTracker()
        lastUnphasedScroll = nil
    }

    private func handleScroll(_ event: NSEvent) -> NSEvent? {
        guard let window, window.attachedSheet == nil, !isHiddenOrHasHiddenAncestor else { return event }
        let point: NSPoint
        if event.window === window {
            point = event.locationInWindow
        } else if event.window == nil && window.isKeyWindow {
            point = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        } else {
            return event
        }

        if !event.momentumPhase.isEmpty { return swipe.consumesScroll ? nil : event }
        let inside = bounds.contains(convert(point, from: nil))
        let forward = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaX : event.scrollingDeltaX

        if event.phase.isEmpty {
            // Some pointing devices send precise deltas without phases. A pause in
            // incoming events separates their swipes without scheduling a timer.
            if lastUnphasedScroll.map({ event.timestamp - $0 > 0.25 }) ?? true {
                swipe = WeekSwipeTracker()
                if inside { swipe.begin() }
            }
            lastUnphasedScroll = event.timestamp
            let scale: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 44
            if let offset = swipe.add(horizontal: forward * scale, vertical: event.scrollingDeltaY * scale) {
                changeWeek?(offset)
            }
            return swipe.consumesScroll ? nil : event
        }

        lastUnphasedScroll = nil
        if event.phase.contains(.began) {
            swipe = WeekSwipeTracker()
            if inside { swipe.begin() }
        }
        guard swipe.isTracking else { return event }
        if event.phase.contains(.cancelled) {
            let consumed = swipe.consumesScroll
            swipe = WeekSwipeTracker()
            return consumed ? nil : event
        }

        if let offset = swipe.add(horizontal: forward, vertical: event.scrollingDeltaY) { changeWeek?(offset) }
        if event.phase.contains(.ended) { swipe.end() }
        return swipe.consumesScroll ? nil : event
    }
}

struct WeekSwipeTracker {
    private enum Axis { case undecided, horizontal, vertical }
    private var axis = Axis.undecided
    private var horizontalDistance: CGFloat = 0
    private var verticalDistance: CGFloat = 0
    private var changedWeek = false
    private(set) var isTracking = false

    var consumesScroll: Bool { axis == .horizontal }

    mutating func begin() {
        self = WeekSwipeTracker()
        isTracking = true
    }

    mutating func add(horizontal: CGFloat, vertical: CGFloat) -> Int? {
        guard isTracking, !changedWeek, axis != .vertical else { return nil }
        horizontalDistance += horizontal
        verticalDistance += vertical
        let width = abs(horizontalDistance)
        let height = abs(verticalDistance)
        if axis == .undecided {
            if width >= 10, width > height * 1.35 { axis = .horizontal }
            else if height >= 10, height >= width { axis = .vertical }
        }
        guard axis == .horizontal, width >= 42 else { return nil }
        changedWeek = true
        return horizontalDistance > 0 ? 1 : -1
    }

    mutating func end() { isTracking = false }
}
