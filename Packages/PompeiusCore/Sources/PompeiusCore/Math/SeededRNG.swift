import Foundation

/// 100%再現性を保証するシード固定擬似乱数生成器（SplitMix64）
public struct SeededRNG: RandomNumberGenerator, Codable, Equatable, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// [0.0, 1.0) の一様乱数
    public mutating func nextUnitDouble() -> Double {
        Double(next() >> 11) * (1.0 / Double(1 << 53))
    }

    /// 指定範囲の一様乱数
    public mutating func nextDouble(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * nextUnitDouble()
    }

    /// 確率 p (0.0...1.0) で true を返す
    public mutating func chance(_ probability: Double) -> Bool {
        let clamped = GeometryMath.clamp(probability, min: 0.0, max: 1.0)
        return nextUnitDouble() < clamped
    }
}
