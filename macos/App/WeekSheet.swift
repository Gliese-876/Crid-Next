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
                        .modifier(WeekPagePosition(pager: pager, column: entry.column, width: viewport.size.width))
                }
            }
            .frame(width: viewport.size.width, height: viewport.size.height, alignment: .topLeading)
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

private struct WeekPagePosition: ViewModifier {
    let pager: WeekPager
    let column: Int
    let width: CGFloat

    func body(content: Content) -> some View {
        content
            .modifier(WeekPageOffset(column: column, width: width, position: pager.offset))
            .accessibilityHidden(column != 0)
            .allowsHitTesting(column == 0 && pager.offset == 0 && !pager.isSettling)
    }
}

private struct WeekPageOffset: GeometryEffect {
    let column: Int
    let width: CGFloat
    var position: CGFloat

    var animatableData: CGFloat {
        get { position }
        set { position = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        // Keep the moving sheet inside its three rendered pages, even at high release velocity.
        let visiblePosition = min(1, max(-1, position))
        return ProjectionTransform(CGAffineTransform(translationX: (CGFloat(column) + visiblePosition) * width, y: 0))
    }
}

@MainActor
@Observable
private final class WeekPager {
    struct Page: Identifiable {
        let date: Date
        let column: Int
        var id: Date { date }
    }

    private var week: Date
    private let calendar: Calendar
    private var animation: UUID?
    private(set) var offset: CGFloat = 0

    @ObservationIgnored private var swipe = WeekSwipeGesture()
    @ObservationIgnored private var pendingWeek: Date?

    init(week: Date, calendar: Calendar) {
        self.week = week
        self.calendar = calendar
    }

    var isSettling: Bool { animation != nil }

    var pages: [Page] {
        (-1...1).compactMap { column in
            date(offsetBy: column).map { Page(date: $0, column: column) }
        }
    }

    func track(_ event: WeekSwipeGesture.Event, width: CGFloat, inside: Bool,
               reduceMotion: Bool, onLanding: @escaping (Date) -> Void) -> Bool {
        switch swipe.update(event, width: width, inside: inside, canTurn: !isSettling) {
        case .passThrough:
            return false
        case .consume:
            return true
        case .move(let position):
            if !isSettling, !reduceMotion {
                var transaction = Transaction()
                transaction.tracksVelocity = true
                withTransaction(transaction) { offset = position }
            }
        case .finish(let direction):
            guard !isSettling else { return true }
            let target = direction.flatMap { date(offsetBy: $0.rawValue) } ?? week
            move(to: target, reduceMotion: reduceMotion, onLanding: onLanding)
        }
        return true
    }

    func navigate(to date: Date, reduceMotion: Bool, onLanding: @escaping (Date) -> Void) {
        let target = ScheduleDate.weekStart(containing: date, calendar: calendar)
        swipe.interrupt()
        if isSettling {
            pendingWeek = target
        } else {
            move(to: target, reduceMotion: reduceMotion, onLanding: onLanding)
        }
    }

    func stop() {
        swipe.interrupt()
        pendingWeek = nil
        animation = nil
        offset = 0
    }

    private func move(to target: Date, reduceMotion: Bool, onLanding: @escaping (Date) -> Void) {
        guard target != week || offset != 0 else { return }
        let destination: CGFloat?
        if target == week {
            destination = 0
        } else if target == date(offsetBy: -1) {
            destination = 1
        } else if target == date(offsetBy: 1) {
            destination = -1
        } else {
            destination = nil
        }

        guard let destination, !reduceMotion, destination != offset else {
            land(on: target, reduceMotion: reduceMotion, onLanding: onLanding)
            return
        }
        let token = UUID()
        animation = token
        withAnimation(.smooth(duration: 0.32), completionCriteria: .logicallyComplete) {
            offset = destination
        } completion: { [weak self] in
            guard let self, animation == token else { return }
            land(on: target, reduceMotion: reduceMotion, onLanding: onLanding)
        }
    }

    private func land(on target: Date, reduceMotion: Bool, onLanding: @escaping (Date) -> Void) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            week = target
            offset = 0
            animation = nil
        }
        if let pendingWeek {
            self.pendingWeek = nil
            move(to: pendingWeek, reduceMotion: reduceMotion, onLanding: onLanding)
        } else {
            onLanding(target)
        }
    }

    private func date(offsetBy weeks: Int) -> Date? {
        calendar.date(byAdding: .day, value: weeks * 7, to: week)
            .map { ScheduleDate.weekStart(containing: $0, calendar: calendar) }
    }
}
