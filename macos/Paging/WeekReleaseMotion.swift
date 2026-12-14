// Adapted from Fangyuanz06’s macOS paging work in Crid Next #3.
import Foundation
import QuartzCore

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

@available(macOS 14.0, *)
extension WeekReleaseMotion {
    /// Core Animation interpolates in seconds. Request the window's current display rate
    /// only while this animation runs and leave room for variable refresh and power limits.
    func animation(from start: CGFloat, to end: CGFloat, maximumFramesPerSecond: Int?) -> CAPropertyAnimation {
        let keyPath = "position.x"
        let animation: CAPropertyAnimation
        switch self {
        case .easeInOut(let duration), .easeOut(let duration):
            let basic = CABasicAnimation(keyPath: keyPath)
            basic.fromValue = start
            basic.toValue = end
            basic.duration = duration
            basic.timingFunction = CAMediaTimingFunction(name: self == .easeOut(duration) ? .easeOut : .easeInEaseOut)
            animation = basic
        case .edgeSpring:
            let spring = CASpringAnimation(perceptualDuration: 0.24, bounce: 0.36)
            spring.keyPath = keyPath
            spring.fromValue = start
            spring.toValue = end
            spring.duration = 0.274
            animation = spring
        case .turn(let turn):
            let distance = abs(end - start) + turn.overshoot
            let slope = distance > 0 ? turn.velocity * turn.duration / distance : 0
            let curve = CAMediaTimingFunction(controlPoints: 0.43, Float(min(1, 0.43 * slope)), 0.55, 1)
            let travel = CAKeyframeAnimation(keyPath: keyPath)
            travel.duration = turn.duration + turn.settlingDuration
            if turn.settlingDuration == 0 {
                travel.values = [start, end]
                travel.keyTimes = [0, 1]
                travel.timingFunctions = [curve]
            } else {
                let peak = end + (end > start ? turn.overshoot : -turn.overshoot)
                travel.values = [start, peak, end]
                travel.keyTimes = [0, NSNumber(value: turn.duration / travel.duration), 1]
                travel.timingFunctions = [curve, CAMediaTimingFunction(name: .easeInEaseOut)]
            }
            animation = travel
        }
        if let maximumFramesPerSecond, maximumFramesPerSecond > 60 {
            let maximum = Float(maximumFramesPerSecond)
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: maximum, preferred: maximum)
        }
        return animation
    }
}
