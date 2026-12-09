import Foundation

/// 戦場上の連続メートル座標・2Dベクトル
public struct Vec2: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public static let zero = Vec2(x: 0, y: 0)

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static func fromAngle(_ radians: Double) -> Vec2 {
        Vec2(x: cos(radians), y: sin(radians))
    }

    public var lengthSquared: Double {
        x * x + y * y
    }

    public var length: Double {
        sqrt(lengthSquared)
    }

    public var normalized: Vec2 {
        let len = length
        guard len > 1e-9 else { return .zero }
        return Vec2(x: x / len, y: y / len)
    }

    public var angleRadians: Double {
        atan2(y, x)
    }

    public func distance(to other: Vec2) -> Double {
        (other - self).length
    }

    public func dot(_ other: Vec2) -> Double {
        x * other.x + y * other.y
    }

    public static func + (lhs: Vec2, rhs: Vec2) -> Vec2 {
        Vec2(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
    }

    public static func - (lhs: Vec2, rhs: Vec2) -> Vec2 {
        Vec2(x: lhs.x - rhs.x, y: lhs.y - rhs.y)
    }

    public static func * (lhs: Vec2, rhs: Double) -> Vec2 {
        Vec2(x: lhs.x * rhs, y: lhs.y * rhs)
    }

    public static func * (lhs: Double, rhs: Vec2) -> Vec2 {
        Vec2(x: lhs * rhs.x, y: lhs * rhs.y)
    }

    public static func / (lhs: Vec2, rhs: Double) -> Vec2 {
        Vec2(x: lhs.x / rhs, y: lhs.y / rhs)
    }
}

/// 攻撃側が防御側のどの方向（正面・側面・背後）から接触しているか
public enum ContactArc: String, Codable, Hashable, Sendable {
    case front
    case flank
    case rear

    /// 攻撃側の与ダメージ倍率（設計書 §5 準拠）
    public var attackerMultiplier: Double {
        switch self {
        case .front: return 1.00
        case .flank: return 1.35
        case .rear:  return 1.60
        }
    }

    /// 防御側の反撃／防御有効倍率（同条件で 正面50:50 / 側面25:75 / 背後14:86 を形成）
    public var defenderMultiplier: Double {
        switch self {
        case .front: return 1.00
        case .flank: return 0.45
        case .rear:  return 0.25
        }
    }

    /// 士気への打撃倍率
    public var moraleShockMultiplier: Double {
        switch self {
        case .front: return 1.0
        case .flank: return 2.5
        case .rear:  return 4.0
        }
    }

    /// 指揮官戦死リスク倍率
    public var officerCasualtyRiskMultiplier: Double {
        switch self {
        case .front: return 1.0
        case .flank: return 2.2
        case .rear:  return 3.0
        }
    }
}

public enum GeometryMath {
    /// 角度を [-pi, pi] に正規化
    public static func normalizeAngle(_ radians: Double) -> Double {
        var a = radians.truncatingRemainder(dividingBy: 2.0 * .pi)
        if a > .pi { a -= 2.0 * .pi }
        if a < -.pi { a += 2.0 * .pi }
        return a
    }

    /// current から target への最短回転角 [-pi, pi]
    public static func shortestAngleDelta(from current: Double, to target: Double) -> Double {
        normalizeAngle(target - current)
    }

    /// 最大回転量 maxDelta 以内で target 方向へ回転
    public static func rotateTowards(current: Double, target: Double, maxDelta: Double) -> Double {
        let delta = shortestAngleDelta(from: current, to: target)
        if abs(delta) <= maxDelta {
            return normalizeAngle(target)
        }
        return normalizeAngle(current + (delta > 0 ? maxDelta : -maxDelta))
    }

    /// 防御側から見た攻撃側の接触角度区分（0..60° 正面 / 60..135° 側面 / 135..180° 背後）
    public static func contactArc(
        defenderPosition: Vec2,
        defenderFacingRadians: Double,
        attackerPosition: Vec2
    ) -> ContactArc {
        let toAttacker = (attackerPosition - defenderPosition).normalized
        guard toAttacker.lengthSquared > 1e-9 else { return .front }
        let forward = Vec2.fromAngle(defenderFacingRadians)
        let cosTheta = max(-1.0, min(1.0, forward.dot(toAttacker)))
        let degrees = acos(cosTheta) * 180.0 / .pi
        if degrees <= 60.0 {
            return .front
        } else if degrees <= 135.0 {
            return .flank
        } else {
            return .rear
        }
    }

    /// 点 p から線分 a-b までの最短距離（射線上の味方判定に使用）
    public static func distancePointToSegment(point p: Vec2, segA a: Vec2, segB b: Vec2) -> Double {
        let ab = b - a
        let len2 = ab.lengthSquared
        guard len2 > 1e-9 else { return p.distance(to: a) }
        let t = max(0.0, min(1.0, (p - a).dot(ab) / len2))
        let proj = a + ab * t
        return p.distance(to: proj)
    }

    public static func clamp(_ value: Double, min lower: Double, max upper: Double) -> Double {
        Swift.max(lower, Swift.min(upper, value))
    }
}
