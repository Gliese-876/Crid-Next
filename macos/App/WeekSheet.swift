import AppKit
import Observation
import QuartzCore
import SwiftUI

struct WeekSheetContentRevision: Equatable {
    let engine: ObjectIdentifier
    let day: Date
}

@MainActor @Observable
final class WeekPageActivity {
    fileprivate(set) var isSelected: Bool

    init(isSelected: Bool) { self.isSelected = isSelected }
}

struct WeekSheet<Page: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pager: WeekPager

    let request: WeekNavigationRequest?
    let contentRevision: WeekSheetContentRevision?
    let viewScrolledWeek: (Date) -> Void
    let page: (Date) -> Page

    init(firstWeek: Date, calendar: Calendar, request: WeekNavigationRequest?,
         contentRevision: WeekSheetContentRevision? = nil,
         viewScrolledWeek: @escaping (Date) -> Void, @ViewBuilder page: @escaping (Date) -> Page) {
        _pager = State(initialValue: WeekPager(week: firstWeek, calendar: calendar))
        self.request = request
        self.contentRevision = contentRevision
        self.viewScrolledWeek = viewScrolledWeek
        self.page = page
    }

    var body: some View {
        WeekPageSurface(pager: pager, contentRevision: contentRevision, page: page)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                WeekTrackpadInput { event, width, inside in
                    pager.track(event, width: width, inside: inside,
                                reduceMotion: reduceMotion, onSelection: viewScrolledWeek)
                }
                .accessibilityHidden(true)
            }
            .onChange(of: request) { _, request in
                if let request { pager.navigate(to: request.date, reduceMotion: reduceMotion) }
            }
            .onDisappear { pager.stop() }
    }
}

private struct WeekPageSurface<Page: View>: NSViewRepresentable {
    let pager: WeekPager
    let contentRevision: WeekSheetContentRevision?
    let page: (Date) -> Page

    func makeNSView(context: Context) -> WeekViewport { WeekViewport() }

    func updateNSView(_ view: WeekViewport, context: Context) {
        let environment = context.environment
        view.build = { date, activity in AnyView(page(date).environment(activity).environment(\.self, environment)) }
        pager.attach(to: view)
        let appearance = WeekPageAppearance(environment)
        let refresh = contentRevision == nil || contentRevision != view.revision || appearance != view.pageAppearance
        view.revision = contentRevision
        view.pageAppearance = appearance
        view.show(pager.pages, refresh: refresh)
    }
}

private struct WeekPageAppearance: Equatable {
    let locale: Locale
    let scheme: ColorScheme
    let contrast: ColorSchemeContrast
    let direction: LayoutDirection
    let typeSize: DynamicTypeSize
    let differentiate: Bool
    let motionReduced: Bool
    let transparencyReduced: Bool
    let enabled: Bool
    let displayScale: CGFloat

    init(_ values: EnvironmentValues) {
        locale = values.locale
        scheme = values.colorScheme
        contrast = values.colorSchemeContrast
        direction = values.layoutDirection
        typeSize = values.dynamicTypeSize
        differentiate = values.accessibilityDifferentiateWithoutColor
        motionReduced = values.accessibilityReduceMotion
        transparencyReduced = values.accessibilityReduceTransparency
        enabled = values.isEnabled
        displayScale = values.displayScale
    }
}

// Hosted pages keep their native buttons, popovers and vertical scroll views. Only
// their shared container moves, so a release needs one render-server animation.
@MainActor
private final class WeekViewport: NSView {
    private struct Flight {
        let id: UInt
        let from: CGFloat
        let to: CGFloat
        let targetX: CGFloat
        let width: CGFloat
        let completed: @MainActor () -> Void
    }

    private struct HostedPage {
        let view: NSHostingView<AnyView>
        let activity: WeekPageActivity
    }

    var build: ((Date, WeekPageActivity) -> AnyView)?
    var revision: WeekSheetContentRevision?
    var pageAppearance: WeekPageAppearance?
    var allowsContentInput = true
    private let strip = NSView()
    private var hosts: [Date: HostedPage] = [:]
    private var selectedDate: Date?
    private var pages: [WeekPager.Page] = []
    private var position: CGFloat = 0
    private var viewportSize = CGSize.zero
    private var sequence: UInt = 0
    private var flight: Flight?
    private static let key = "weekTravel"

    override init(frame: NSRect) {
        super.init(frame: frame)
        clipsToBounds = true
        wantsLayer = true
        strip.wantsLayer = true
        addSubview(strip)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        allowsContentInput ? super.hitTest(point) : nil
    }

    override func layout() {
        super.layout()
        guard viewportSize != bounds.size else { return }
        finishMotion()
        updateFrames()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { finishMotion() }
        super.viewWillMove(toWindow: newWindow)
    }

    private func finishMotion() {
        guard let flight else { return }
        self.flight = nil
        strip.layer?.removeAnimation(forKey: Self.key)
        flight.completed()
    }

    func select(_ date: Date) {
        guard date != selectedDate else { return }
        selectedDate = date
        for (week, page) in hosts where page.activity.isSelected != (week == date) {
            page.activity.isSelected = week == date
            page.view.setAccessibilityHidden(week != date)
        }
    }

    func show(_ newPages: [WeekPager.Page], refresh: Bool = false) {
        guard let build else { return }
        let changed = pages != newPages
        guard changed || refresh else { return }
        if changed {
            for (date, host) in hosts where !newPages.contains(where: { $0.date == date }) {
                host.view.removeFromSuperview()
                hosts.removeValue(forKey: date)
            }
        }
        for page in newPages {
            if let host = hosts[page.date] {
                if refresh { host.view.rootView = build(page.date, host.activity) }
            } else {
                let activity = WeekPageActivity(isSelected: page.date == selectedDate)
                let host = NSHostingView(rootView: build(page.date, activity))
                host.sizingOptions = []
                host.setAccessibilityHidden(!activity.isSelected)
                hosts[page.date] = HostedPage(view: host, activity: activity)
                strip.addSubview(host)
            }
        }
        pages = newPages
        if changed { updateFrames() }
    }

    private func updateFrames() {
        guard let first = pages.first, let last = pages.last else { return }
        let size = bounds.size
        viewportSize = size
        strip.frame = CGRect(x: (CGFloat(first.column) + position) * size.width, y: 0,
                             width: CGFloat(last.column - first.column + 1) * size.width, height: size.height)
        for page in pages {
            hosts[page.date]?.view.frame = CGRect(x: CGFloat(page.column - first.column) * size.width, y: 0,
                                                  width: size.width, height: size.height)
        }
    }

    func place(at value: CGFloat, movingOnly: Bool = false) {
        position = value
        let first = CGFloat(pages.first?.column ?? 0)
        let x = (first + value) * bounds.width
        // Keep AppKit geometry in sync when the strip can receive input. During a
        // horizontal drag, moving just the surface avoids invalidating visible areas.
        if !movingOnly { strip.setFrameOrigin(CGPoint(x: x, y: 0)) }
        guard let layer = strip.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.position.x = x + layer.bounds.width * layer.anchorPoint.x
        CATransaction.commit()
    }

    func freeze() -> CGFloat? {
        guard let flight else { return nil }
        self.flight = nil
        let visible = strip.layer?.presentation()?.position.x
        let value = visible.map { flight.to + ($0 - flight.targetX) / flight.width } ?? flight.from
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strip.layer?.removeAnimation(forKey: Self.key)
        place(at: value)
        CATransaction.commit()
        return value
    }

    func animate(from start: CGFloat, to destination: CGFloat, timing: WeekReleaseMotion,
                 completed: @escaping @MainActor () -> Void) {
        let width = bounds.width
        guard width > 0, let layer = strip.layer else {
            place(at: destination)
            completed()
            return
        }
        let distance = (destination - start) * width
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        place(at: destination)
        let targetX = layer.position.x
        let animation = Self.animation(timing, start: targetX - distance, end: targetX)
        sequence &+= 1
        let id = sequence
        flight = Flight(id: id, from: start, to: destination, targetX: targetX, width: width, completed: completed)
        CATransaction.setCompletionBlock { [weak self] in
            Task { @MainActor in
                guard let self, let flight = self.flight, flight.id == id else { return }
                self.flight = nil
                flight.completed()
            }
        }
        layer.add(animation, forKey: Self.key)
        CATransaction.commit()
    }

    private static func animation(_ timing: WeekReleaseMotion, start: CGFloat, end: CGFloat) -> CAPropertyAnimation {
        let keyPath = "position.x"
        switch timing {
        case .easeInOut(let duration), .easeOut(let duration):
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = start
            animation.toValue = end
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(name: timing == .easeOut(duration) ? .easeOut : .easeInEaseOut)
            return animation
        case .edgeSpring:
            let spring = Spring(duration: 0.24, bounce: 0.36)
            let animation = CASpringAnimation(keyPath: keyPath)
            animation.mass = spring.mass
            animation.stiffness = spring.stiffness
            animation.damping = spring.damping
            animation.fromValue = start
            animation.toValue = end
            animation.duration = 0.274
            return animation
        case .turn(let turn):
            let distance = abs(end - start)
            let slope = turn.velocity * turn.duration / (distance + turn.overshoot)
            let curve = CAMediaTimingFunction(controlPoints: 0.43, Float(min(1, 0.43 * slope)), 0.55, 1)
            let animation = CAKeyframeAnimation(keyPath: keyPath)
            animation.duration = turn.duration + turn.settlingDuration
            if turn.settlingDuration == 0 {
                animation.values = [start, end]
                animation.keyTimes = [0, 1]
                animation.timingFunctions = [curve]
            } else {
                let peak = end + (end > start ? turn.overshoot : -turn.overshoot)
                animation.values = [start, peak, end]
                animation.keyTimes = [0, NSNumber(value: turn.duration / animation.duration), 1]
                animation.timingFunctions = [curve, CAMediaTimingFunction(name: .easeInEaseOut)]
            }
            return animation
        }
    }
}

@MainActor
private final class WeekPager {
    struct Page: Identifiable, Equatable {
        let date: Date
        let column: Int
        var id: Date { date }
    }

    private struct Contact {
        var origin: CGFloat
        let pages: [Page]
        let previous: Page?
        let next: Page?
        let bounds: ClosedRange<CGFloat>
        var crossedEdge: WeekTurn?

        mutating func recordCrossing(from start: CGFloat, to end: CGFloat) {
            let direction: WeekTurn = end < start ? .next : .previous
            guard let page = direction == .next ? next : previous else { return }
            let sign = CGFloat(direction.rawValue)
            let boundary = -CGFloat(page.column)
            if (start - boundary) * sign >= 0, (end - boundary) * sign < 0 { crossedEdge = direction }
        }
    }

    private let calendar: Calendar
    private var selected: Page
    private weak var surface: WeekViewport?
    private var isSettling = false
    private(set) var pages: [Page]
    private(set) var offset: CGFloat = 0
    private var allowsVerticalScroll = false {
        didSet { updateInput() }
    }
    private var swipe = WeekSwipeGesture()
    private var contact: Contact?

    init(week: Date, calendar: Calendar) {
        self.calendar = calendar
        let initial = Page(date: week, column: 0)
        selected = initial
        pages = [initial]
    }

    func attach(to view: WeekViewport) {
        guard surface !== view else { return }
        if surface != nil { stop() }
        surface = view
        view.select(selected.date)
        view.place(at: offset)
        updateInput()
    }

    private func updateInput() {
        surface?.allowsContentInput = allowsVerticalScroll || (!isSettling && offset == 0)
    }

    func track(_ event: WeekSwipeGesture.Event, width: CGFloat, inside: Bool,
               reduceMotion: Bool, onSelection: (Date) -> Void) -> Bool {
        if event.phase == .began { contact = nil }
        switch swipe.update(event, width: width, inside: inside) {
        case .passThrough: return false
        case .consume: return true
        case .yieldToVertical:
            if contact != nil {
                contact = nil
                if abs(offset + CGFloat(selected.column)) * width <= WeekSwipeGesture.axisLockDistance {
                    land(on: selected)
                } else {
                    allowsVerticalScroll = true
                    move(to: selected, source: .drag(nil), width: width, reduceMotion: reduceMotion)
                }
            }
            return false
        case .move(let position):
            guard !reduceMotion else { return true }
            // AppKit can still award this contact to the inner vertical scroll view.
            let provisional = abs(position) * width < WeekSwipeGesture.axisLockDistance
            if allowsVerticalScroll != provisional { allowsVerticalScroll = provisional }
            if contact == nil {
                takeControl()
                let previous = adjacentPage(.previous), next = adjacentPage(.next)
                let candidates = pages + [previous, next, selected].compactMap { $0 }
                let stretch = WeekSwipeGesture.maximumEdgeStretch / width
                let lower = candidates.reduce(offset) { min($0, -CGFloat($1.column)) } - stretch
                let upper = candidates.reduce(offset) { max($0, -CGFloat($1.column)) } + stretch
                contact = Contact(origin: offset, pages: candidates, previous: previous, next: next,
                                  bounds: lower...upper)
            }
            guard var drag = contact else { return true }
            let proposed = drag.origin + position
            let displayed = min(drag.bounds.upperBound, max(drag.bounds.lowerBound, proposed))
            drag.recordCrossing(from: offset, to: displayed)
            drag.origin += displayed - proposed
            contact = drag
            display(drag.pages, at: displayed)
            offset = displayed
            surface?.place(at: displayed, movingOnly: !provisional)
            updateInput()
        case .finish(let direction):
            allowsVerticalScroll = false
            takeControl()
            let destination: Page
            if let direction {
                let turning = direction == .next ? contact?.next : contact?.previous
                destination = turning ?? adjacentPage(direction) ?? selected
            } else {
                destination = selected
            }
            let crossedEdge = contact?.crossedEdge
            contact = nil
            let changed = destination.date != selected.date
            move(to: destination, source: .drag(direction), width: width, reduceMotion: reduceMotion,
                 crossedEdge: crossedEdge, velocity: swipe.releaseVelocity)
            if changed { onSelection(destination.date) }
        }
        return true
    }

    func navigate(to date: Date, reduceMotion: Bool) {
        let week = ScheduleDate.weekStart(containing: date, calendar: calendar)
        swipe.interrupt()
        contact = nil
        allowsVerticalScroll = false
        takeControl()
        let destination = page(for: week, direction: week < selected.date ? .previous : .next)
        move(to: destination, source: .navigation, width: 0, reduceMotion: reduceMotion)
    }

    func stop() {
        swipe.interrupt()
        contact = nil
        allowsVerticalScroll = false
        _ = surface?.freeze()
        isSettling = false
        selected = Page(date: selected.date, column: 0)
        pages = [selected]
        offset = 0
        surface?.show(pages)
        surface?.place(at: 0)
        updateInput()
    }

    private func takeControl() {
        guard isSettling else { return }
        isSettling = false
        offset = surface?.freeze() ?? offset
        display(pages, at: offset)
        updateInput()
    }

    private func adjacentPage(_ direction: WeekTurn) -> Page? {
        guard let date = calendar.date(byAdding: .day, value: direction.rawValue * 7, to: selected.date) else { return nil }
        return page(for: ScheduleDate.weekStart(containing: date, calendar: calendar), direction: direction)
    }

    private func page(for date: Date, direction: WeekTurn) -> Page {
        if let existing = pages.first(where: { $0.date == date }) { return existing }
        if date == selected.date { return selected }
        let edge = direction == .next ? pages.last : pages.first
        return Page(date: date, column: (edge?.column ?? selected.column) + direction.rawValue)
    }

    /// Keep the pages intersecting the viewport. A landing can additionally need
    /// one offscreen destination when the user turns again between two pages.
    private func display(_ candidates: [Page], at position: CGFloat, destination: Page? = nil) {
        var visible = candidates.filter { abs(CGFloat($0.column) + position) < 1 }
        if let destination { visible.insert(destination, at: 0) }
        var result: [Page] = []
        for page in visible where !result.contains(where: { $0.column == page.column || $0.date == page.date }) {
            result.append(page)
        }
        result.sort { $0.column < $1.column }
        if !result.isEmpty, result != pages {
            pages = result
            surface?.show(pages)
        }
    }

    private func move(to page: Page, source: WeekReleaseMotion.Source, width: CGFloat, reduceMotion: Bool,
                      crossedEdge: WeekTurn? = nil, velocity: CGFloat = 0) {
        let destination = -CGFloat(page.column)
        selected = page
        surface?.select(page.date)
        guard !reduceMotion, destination != offset else {
            land(on: page)
            return
        }
        display(pages, at: offset, destination: page)
        let remaining = offset - destination
        let timing = WeekReleaseMotion.resolve(for: source, remainingPages: remaining, width: width,
                                               crossedEdge: crossedEdge, velocity: velocity)
        guard let surface else {
            land(on: page)
            return
        }
        let start = offset
        offset = destination
        isSettling = true
        updateInput()
        surface.animate(from: start, to: destination, timing: timing) { [weak self] in
            self?.land(on: page)
        }
    }

    private func land(on page: Page) {
        selected = Page(date: page.date, column: 0)
        pages = [selected]
        offset = 0
        isSettling = false
        allowsVerticalScroll = false
        surface?.show(pages)
        surface?.place(at: 0)
        updateInput()
    }
}
