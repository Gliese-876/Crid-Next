import Observation
import SwiftUI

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
                        .allowsHitTesting(entry.column == 0)
                        .transition(.identity)
                }
            }
            .frame(width: viewport.size.width, height: viewport.size.height, alignment: .topLeading)
            .modifier(WeekStripPosition(pager: pager, width: viewport.size.width))
            .clipped()
            .background {
                WeekTrackpadInput { event, width, inside in
                    pager.track(event, width: width, inside: inside,
                                reduceMotion: reduceMotion, onLanding: viewScrolledWeek)
                }
                .frame(width: viewport.size.width, height: viewport.size.height)
                .accessibilityHidden(true)
            }
        }
        .onChange(of: request) { _, request in
            if let request {
                pager.navigate(to: request.date, reduceMotion: reduceMotion, onLanding: viewScrolledWeek)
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
            .allowsHitTesting(pager.offset == 0 && !pager.isSettling)
    }
}

/// Both parts of the rebound have zero velocity at the crest and at the final alignment.
private struct WeekTurnAnimation: CustomAnimation {
    let travelDuration: TimeInterval
    let returnDuration: TimeInterval
    let overshoot: Double

    init(distance: CGFloat, returningFromEdge: Bool) {
        travelDuration = returningFromEdge ? 0.18 : 0.48
        returnDuration = returningFromEdge ? 0.08 : 0.14
        overshoot = min(0.045, (returningFromEdge ? 0.8 : 7) / distance)
    }

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        guard time < travelDuration + returnDuration else { return nil }
        let progress: Double
        if time < travelDuration {
            progress = (1 + overshoot) * UnitCurve.easeInOut.value(at: time / travelDuration)
        } else {
            let t = (time - travelDuration) / returnDuration
            progress = 1 + overshoot * (1 - UnitCurve.easeInOut.value(at: t))
        }
        return value.scaled(by: progress)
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
        let token = UUID()
        let week: Date
    }

    private var week: Date
    private var neighbor: Page?
    private let calendar: Calendar
    private var animation: Landing?
    private(set) var offset: CGFloat = 0

    @ObservationIgnored private var swipe = WeekSwipeGesture()
    @ObservationIgnored private var pending: (week: Date, swipeWidth: CGFloat?)?

    init(week: Date, calendar: Calendar) {
        self.week = week
        self.calendar = calendar
    }

    var isSettling: Bool { animation != nil }

    var pages: [Page] {
        let current = Page(date: week, column: 0)
        if let neighbor { return [current, neighbor] }
        return [current]
    }

    func track(_ event: WeekSwipeGesture.Event, width: CGFloat, inside: Bool,
               reduceMotion: Bool, onLanding: @escaping (Date) -> Void) -> Bool {
        switch swipe.update(event, width: width, inside: inside, canTurn: pending == nil) {
        case .passThrough:
            return false
        case .consume:
            return true
        case .move(let position):
            if !isSettling, !reduceMotion, offset != position {
                withTransaction(Transaction(animation: nil)) {
                    if position != 0 {
                        let side: WeekTurn = position > 0 ? .previous : .next
                        if neighbor?.column != side.rawValue, let date = date(offsetBy: side.rawValue, from: week) {
                            neighbor = Page(date: date, column: side.rawValue)
                        }
                    }
                    offset = position
                }
            }
        case .finish(let direction):
            if let animation {
                if let direction, pending == nil, let target = date(offsetBy: direction.rawValue, from: animation.week) {
                    pending = (target, width)
                }
            } else {
                let target = direction.flatMap { date(offsetBy: $0.rawValue, from: week) } ?? week
                move(to: target, swipeWidth: direction == nil ? nil : width,
                     reduceMotion: reduceMotion, onLanding: onLanding)
            }
        }
        return true
    }

    func navigate(to date: Date, reduceMotion: Bool, onLanding: @escaping (Date) -> Void) {
        let target = ScheduleDate.weekStart(containing: date, calendar: calendar)
        swipe.interrupt()
        if isSettling {
            pending = (target, nil)
        } else if !reduceMotion, offset != 0, target != week, neighbor?.date != target {
            // Finish the visible drag before transitioning to a different destination.
            pending = (target, nil)
            move(to: week, reduceMotion: reduceMotion, onLanding: onLanding)
        } else {
            move(to: target, reduceMotion: reduceMotion, onLanding: onLanding)
        }
    }

    func stop() {
        swipe.interrupt()
        pending = nil
        animation = nil
        offset = 0
        neighbor = nil
    }

    private func move(to target: Date, swipeWidth: CGFloat? = nil, reduceMotion: Bool, onLanding: @escaping (Date) -> Void) {
        guard target != week || offset != 0 else {
            if neighbor != nil { neighbor = nil }
            return
        }

        let column = target == week ? 0 : target < week ? -1 : 1
        let destination = -CGFloat(column)
        guard !reduceMotion, destination != offset else {
            land(on: target, reduceMotion: reduceMotion, onLanding: onLanding)
            return
        }
        if column != 0 {
            let page = Page(date: target, column: column)
            if neighbor != page { neighbor = page }
        }

        let landing = Landing(week: target)
        animation = landing
        let release: Animation
        if let width = swipeWidth, width > 0 {
            release = Animation(WeekTurnAnimation(distance: abs(destination - offset) * width,
                                                  returningFromEdge: abs(offset) > 1))
        } else {
            release = .easeInOut(duration: 0.32)
        }
        withAnimation(release, completionCriteria: .removed) {
            offset = destination
        } completion: { [weak self] in
            guard let self, animation?.token == landing.token else { return }
            land(on: target, reduceMotion: reduceMotion, onLanding: onLanding)
        }
    }

    private func land(on target: Date, reduceMotion: Bool, onLanding: @escaping (Date) -> Void) {
        if isSettling { swipe.resumeDisplayAfterLanding() }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            week = target
            offset = 0
            animation = nil
            neighbor = nil
        }
        if let pending {
            self.pending = nil
            if pending.week != target {
                move(to: pending.week, swipeWidth: pending.swipeWidth, reduceMotion: reduceMotion, onLanding: onLanding)
                return
            }
        }
        onLanding(target)
    }

    private func date(offsetBy weeks: Int, from date: Date) -> Date? {
        calendar.date(byAdding: .day, value: weeks * 7, to: date)
            .map { ScheduleDate.weekStart(containing: $0, calendar: calendar) }
    }
}
