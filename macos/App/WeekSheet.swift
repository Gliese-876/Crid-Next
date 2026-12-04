import Observation
import SwiftUI
import os

struct WeekSheet<Page: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pager: WeekPager

    let request: WeekNavigationRequest?
    let viewScrolledWeek: (Date) -> Void
    let page: (Date) -> Page

    init(firstWeek: Date, calendar: Calendar, request: WeekNavigationRequest?,
         viewScrolledWeek: @escaping (Date) -> Void, @ViewBuilder page: @escaping (Date) -> Page) {
        _pager = State(initialValue: WeekPager(week: firstWeek, calendar: calendar))
        self.request = request
        self.viewScrolledWeek = viewScrolledWeek
        self.page = page
    }

    var body: some View {
        GeometryReader { viewport in
            ZStack(alignment: .topLeading) {
                ForEach(pager.pages) { entry in
                    page(entry.date)
                        .frame(width: viewport.size.width, height: viewport.size.height)
                        .offset(x: CGFloat(entry.column) * viewport.size.width)
                        .accessibilityHidden(entry.column != 0)
                        .allowsHitTesting(entry.column == 0 || pager.allowsVerticalScroll)
                        .transition(.identity)
                }
            }
            .frame(width: viewport.size.width, height: viewport.size.height, alignment: .topLeading)
            .modifier(WeekStripPosition(pager: pager, width: viewport.size.width))
            .clipped()
            .background {
                WeekTrackpadInput { event, width, inside in
                    pager.track(event, width: width, inside: inside,
                                reduceMotion: reduceMotion, onSelection: viewScrolledWeek)
                }
                .frame(width: viewport.size.width, height: viewport.size.height)
                .accessibilityHidden(true)
            }
        }
        .onChange(of: request) { _, request in
            if let request {
                pager.navigate(to: request.date, reduceMotion: reduceMotion)
            }
        }
        .onDisappear { pager.stop() }
    }
}

private struct WeekStripPosition: ViewModifier {
    let pager: WeekPager
    let width: CGFloat

    func body(content: Content) -> some View {
        content
            .offset(x: pager.offset * width)
            .allowsHitTesting(pager.allowsVerticalScroll || (pager.offset == 0 && !pager.isSettling))
    }
}

/// An interrupted SwiftUI animation can keep contributing its old offset. Stop its
/// clock and keep the same displayed position when a new finger takes control.
private final class WeekMotion: CustomAnimation {
    private struct Sample: Sendable {
        var progress = 0.0
        var stopped = false
    }

    private static let edgeSpring = Spring(duration: 0.24, bounce: 0.36)
    private let sample = OSAllocatedUnfairLock(initialState: Sample())
    private let timing: WeekReleaseMotion
    private let distance: CGFloat
    private let travelCurve: UnitCurve

    init(timing: WeekReleaseMotion, distance: CGFloat) {
        self.timing = timing
        self.distance = distance
        if case .turn(let turn) = timing, distance > 0 {
            // The first tangent matches the finger's velocity. A horizontal last
            // tangent brings the paper to rest before its small return, if any.
            let slope = turn.velocity * turn.duration / (distance + turn.overshoot)
            travelCurve = .bezier(startControlPoint: UnitPoint(x: 0.43, y: min(1, 0.43 * slope)),
                                  endControlPoint: UnitPoint(x: 0.55, y: 1))
        } else {
            travelCurve = .easeInOut
        }
    }

    static func == (lhs: WeekMotion, rhs: WeekMotion) -> Bool { lhs === rhs }

    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        let progress: Double
        switch timing {
        case .edgeSpring:
            let spring = Self.edgeSpring
            progress = spring.value(target: 1.0, time: time)
            if time >= spring.duration, abs(1 - progress) * distance < 0.25,
               abs(spring.velocity(target: 1.0, time: time)) * distance < 8 { return nil }
        case .easeInOut(let duration):
            guard time < duration else { return nil }
            progress = UnitCurve.easeInOut.value(at: time / duration)
        case .easeOut(let duration):
            guard time < duration else { return nil }
            progress = UnitCurve.easeOut.value(at: time / duration)
        case .turn(let turn):
            let extra = turn.overshoot / distance
            if time < turn.duration {
                progress = (1 + extra) * travelCurve.value(at: time / turn.duration)
            } else {
                let elapsed = time - turn.duration
                guard elapsed < turn.settlingDuration else { return nil }
                progress = 1 + extra * (1 - UnitCurve.easeInOut.value(at: elapsed / turn.settlingDuration))
            }
        }
        let active = sample.withLock { sample in
            guard !sample.stopped else { return false }
            sample.progress = progress
            return true
        }
        return active ? value.scaled(by: progress) : nil
    }

    func stop() -> CGFloat {
        sample.withLock {
            $0.stopped = true
            return $0.progress
        }
    }
}

@MainActor
@Observable
private final class WeekPager {
    struct Page: Identifiable, Equatable {
        let date: Date
        let column: Int
        var id: Date { date }
    }

    private struct Landing {
        let from: CGFloat
        let to: CGFloat
        let motion: WeekMotion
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
    private var landing: Landing?
    private(set) var pages: [Page]
    private(set) var offset: CGFloat = 0
    private(set) var allowsVerticalScroll = false
    @ObservationIgnored private var swipe = WeekSwipeGesture()
    @ObservationIgnored private var contact: Contact?

    init(week: Date, calendar: Calendar) {
        self.calendar = calendar
        let initial = Page(date: week, column: 0)
        selected = initial
        pages = [initial]
    }

    var isSettling: Bool { landing != nil }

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
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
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
                guard var drag = contact else { return }
                let proposed = drag.origin + position
                let displayed = min(drag.bounds.upperBound, max(drag.bounds.lowerBound, proposed))
                drag.recordCrossing(from: offset, to: displayed)
                drag.origin += displayed - proposed
                contact = drag
                display(drag.pages, at: displayed)
                offset = displayed
            }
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
        _ = landing?.motion.stop()
        landing = nil
        selected = Page(date: selected.date, column: 0)
        pages = [selected]
        offset = 0
    }

    private func takeControl() {
        guard let flight = landing else { return }
        let progress = flight.motion.stop()
        landing = nil
        offset = flight.from + (flight.to - flight.from) * progress
        display(pages, at: offset)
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
        if !result.isEmpty, result != pages { pages = result }
    }

    private func move(to page: Page, source: WeekReleaseMotion.Source, width: CGFloat, reduceMotion: Bool,
                      crossedEdge: WeekTurn? = nil, velocity: CGFloat = 0) {
        let destination = -CGFloat(page.column)
        selected = page
        guard !reduceMotion, destination != offset else {
            land(on: page)
            return
        }
        display(pages, at: offset, destination: page)
        let remaining = offset - destination
        let timing = WeekReleaseMotion.resolve(for: source, remainingPages: remaining, width: width,
                                               crossedEdge: crossedEdge, velocity: velocity)
        let motion = WeekMotion(timing: timing, distance: abs(remaining) * width)
        landing = Landing(from: offset, to: destination, motion: motion)
        withAnimation(Animation(motion), completionCriteria: .removed) {
            offset = destination
        } completion: { [weak self] in
            guard let self, landing?.motion === motion else { return }
            land(on: page)
        }
    }

    private func land(on page: Page) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            selected = Page(date: page.date, column: 0)
            pages = [selected]
            offset = 0
            landing = nil
            allowsVerticalScroll = false
        }
    }
}
