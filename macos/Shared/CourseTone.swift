import Foundation

/// Device-independent sRGB values for the window, print layout and widgets.
struct CourseTone: Equatable, Sendable {
    static let automatic: [UInt32] = [
        0x2761BE, 0x078677, 0x8760B5, 0xAC5542, 0x33784D, 0xAD467E, 0x177992, 0x6559AB
    ]
    let base: UInt32
    let fill: UInt32
    let ink: UInt32

    init(color: Int32, index: Int, exam: Bool, dark: Bool, active: Bool, reference: Bool = false,
         contrast: Bool = false) {
        let seed = color == 0 ? Self.automatic[index % Self.automatic.count] : UInt32(bitPattern: color) & 0xFFFFFF
        let identity = exam ? Self.mix(seed, 0xD77E12, 0.82) : seed
        base = identity
        let background: UInt32 = dark ? 0x191A1E : 0xFFFFFF
        let target: UInt32 = dark ? 0xFFFFFF : 0x101B2E
        if active {
            let foreground: UInt32 = dark ? 0x0A1426 : 0xFFFFFF
            var tint = Self.mix(identity, target, dark ? 0.48 : 0.24)
            while Self.ratio(foreground, tint) < (contrast ? 7 : 5.5) { tint = Self.mix(tint, target, 0.12) }
            fill = tint
            ink = foreground
        } else {
            let tint = dark ? Self.mix(identity, 0xFFFFFF, 0.16) : identity
            fill = Self.mix(background, tint, reference ? 0.05 : dark ? 0.29 : 0.16)
            let foreground = Self.mix(target, identity, dark ? 0.10 : 0.26)
            ink = contrast || Self.ratio(foreground, fill) < 5 ? target : foreground
        }
    }

    static func mix(_ first: UInt32, _ second: UInt32, _ amount: Double) -> UInt32 {
        func channel(_ shift: Int) -> UInt32 {
            let a = Double((first >> shift) & 255), b = Double((second >> shift) & 255)
            return UInt32((a + (b - a) * amount).rounded()) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }

    private static let linear: [Double] = (0...255).map {
        let c = Double($0) / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    static func ratio(_ a: UInt32, _ b: UInt32) -> Double {
        func value(_ color: UInt32) -> Double {
            let r = linear[Int(color >> 16 & 255)]
            let g = linear[Int(color >> 8 & 255)]
            let b = linear[Int(color & 255)]
            return r * 0.2126 + g * 0.7152 + b * 0.0722 + 0.05
        }
        let x = value(a), y = value(b)
        return max(x, y) / min(x, y)
    }
}
