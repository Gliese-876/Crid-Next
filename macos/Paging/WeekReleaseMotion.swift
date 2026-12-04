import Foundation

enum WeekReleaseMotion: Equatable {
    enum Source {
        case navigation
        case drag(WeekTurn?)
    }

    struct Turn: Equatable {
        let duration: TimeInterval
        let settlingDuration: TimeInterval
        let overshoot: CGFloat
        let velocity: CGFloat
    }

    case easeInOut(TimeInterval)
    case easeOut(TimeInterval)
    case edgeSpring
    case turn(Turn)

    /// Positive remaining travel places the paper to the right of its destination.
    /// Velocity is the paper's signed horizontal speed in points per second.
    static func resolve(for source: Source, remainingPages: CGFloat, width: CGFloat,
                        crossedEdge: WeekTurn? = nil, velocity: CGFloat = 0) -> Self {
        let pages = abs(remainingPages)
        switch source {
        case .navigation:
            return .easeInOut(0.26 * max(1, pages))
        case .drag(let direction):
            let points = pages * width
            if let direction, direction == crossedEdge, remainingPages * CGFloat(direction.rawValue) < 0,
               points <= WeekSwipeGesture.maximumEdgeStretch + 0.001 {
                return .edgeSpring
            }
            guard direction != nil else {
                if points <= WeekSwipeGesture.maximumEdgeStretch { return .easeOut(0.14) }
                return .easeInOut(pages <= 1 ? 0.14 + 0.18 * pages : 0.32 * pages)
            }

            let limit = WeekSwipeGesture.maximumPointsPerSecond
            let towardTarget = min(limit, max(0, remainingPages > 0 ? -velocity : velocity))
            // A slow lift settles in place. More speed adds a few points of travel,
            // and the cap keeps a hard flick within the same range.
            let speed = max(0, (towardTarget - 75) / (limit - 75))
            let response = speed * (2 - speed)
            let fullPageDuration = 0.465 - 0.102 * response
            let duration = pages <= 1 ? 0.14 + (fullPageDuration - 0.14) * pages : fullPageDuration * pages
            let overshoot = 4.6 * response * min(1, pages)
            let settlingDuration = (0.112 + 0.028 * response) * min(1, overshoot / 2)
            return .turn(Turn(duration: duration, settlingDuration: settlingDuration,
                              overshoot: overshoot, velocity: towardTarget))
        }
    }
}
