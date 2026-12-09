import Foundation

public enum RoutingState: String, Codable, Hashable, Sendable {
    case normal
    case shaken  // 動揺（士気0.40未満：前進不可・出力低下）
    case routed  // 潰走（士気0.20未満等：背を向けて敗走・一方的追撃対象）
}

/// 集団長AIから配下コマへ落とされた具体的な行動割当
public struct UnitAssignment: Codable, Equatable, Sendable {
    public var moveTarget: Vec2?
    public var desiredFacingRadians: Double?
    public var stance: EngagementStance
    public var targetRule: TargetRule
    public var preferredTargetUnitID: UUID?
    public var allowFriendlyPassThrough: Bool

    public init(
        moveTarget: Vec2? = nil,
        desiredFacingRadians: Double? = nil,
        stance: EngagementStance = .holdGround,
        targetRule: TargetRule = .nearestEnemy,
        preferredTargetUnitID: UUID? = nil,
        allowFriendlyPassThrough: Bool = false
    ) {
        self.moveTarget = moveTarget
        self.desiredFacingRadians = desiredFacingRadians
        self.stance = stance
        self.targetRule = targetRule
        self.preferredTargetUnitID = preferredTargetUnitID
        self.allowFriendlyPassThrough = allowFriendlyPassThrough
    }
}

/// マップ上の最小物理コマ（第3層：士官ユニット / 内部に第4層：下士官＆兵卒を保持）
public struct TacticalUnitState: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let name: String
    public var faction: Faction
    public let groupID: UUID
    public let archetype: UnitArchetype

    // 現場指揮（第3層：士官 ＋ 第4層：下士官配列）
    public var officer: OfficerRuntimeState
    public var subOfficers: [OfficerRuntimeState]
    public let requiredSubOfficerCount: Int

    // 兵力・士気・リソース
    public let initialSoldiers: Int
    public var aliveSoldiers: Int
    public var morale: Double
    public var fatigue: Double
    public var remainingAmmo: Int
    public var reloadCooldownTicks: Int
    public var routingState: RoutingState
    public let isUnbreakable: Bool
    public let containsSupremeCommander: Bool

    // 直近損耗の追跡（急激な損耗による潰走判定用）
    public var recentLossesWindow: [Int]

    // 空間・物理・拘束・自律反応
    public var position: Vec2
    public var facingRadians: Double
    public var isEngaged: Bool
    public var engagedEnemyIDs: [UUID]
    public var isCharging: Bool
    public var disorderTicks: Int
    public var reactionDelayTicks: Int
    public var autonomousThreatAngle: Double?
    public var lastReceivedThreatArc: ContactArc

    // 実行中の戦術割当
    public var assignment: UnitAssignment

    public init(
        id: UUID,
        name: String,
        faction: Faction,
        groupID: UUID,
        archetype: UnitArchetype,
        officer: OfficerRuntimeState,
        subOfficers: [OfficerRuntimeState],
        requiredSubOfficerCount: Int,
        initialSoldiers: Int,
        position: Vec2,
        facingRadians: Double,
        isUnbreakable: Bool = false,
        containsSupremeCommander: Bool = false,
        initialMorale: Double = 0.85,
        initialFatigue: Double = 0.0
    ) {
        self.id = id
        self.name = name
        self.faction = faction
        self.groupID = groupID
        self.archetype = archetype
        self.officer = officer
        self.subOfficers = subOfficers
        self.requiredSubOfficerCount = max(1, requiredSubOfficerCount)
        self.initialSoldiers = max(1, initialSoldiers)
        self.aliveSoldiers = max(1, initialSoldiers)
        self.morale = GeometryMath.clamp(initialMorale, min: 0.0, max: 1.0)
        self.fatigue = GeometryMath.clamp(initialFatigue, min: 0.0, max: 1.0)
        if let weapon = archetype.rangedWeapon {
            self.remainingAmmo = weapon.initialAmmoPerSoldier * initialSoldiers
        } else {
            self.remainingAmmo = 0
        }
        self.reloadCooldownTicks = 0
        self.routingState = .normal
        self.isUnbreakable = isUnbreakable
        self.containsSupremeCommander = containsSupremeCommander
        self.recentLossesWindow = []
        self.position = position
        self.facingRadians = GeometryMath.normalizeAngle(facingRadians)
        self.isEngaged = false
        self.engagedEnemyIDs = []
        self.isCharging = false
        self.disorderTicks = 0
        self.reactionDelayTicks = 0
        self.autonomousThreatAngle = nil
        self.lastReceivedThreatArc = .front
        self.assignment = UnitAssignment()
    }

    public var isEliminated: Bool {
        aliveSoldiers <= 0
    }

    public var isCombatCapable: Bool {
        !isEliminated && routingState != .routed
    }

    public var aliveSubOfficerCount: Int {
        subOfficers.filter(\.isAlive).count
    }

    /// 兵数に連動する動的正面幅（メートル）。兵数が減ると戦線幅が縮む。
    public var frontageMeters: Double {
        let raw = Double(aliveSoldiers) * (archetype.category.isCavalry ? 0.22 : 0.16)
        return GeometryMath.clamp(raw, min: 22.0, max: 135.0)
    }

    /// 物理衝突半径（メートル）
    public var collisionRadiusMeters: Double {
        max(16.0, frontageMeters * 0.42)
    }

    /// 配下との平均訓練月数
    public var effectiveTrainingMonths: Int {
        let aliveNCOs = subOfficers.filter(\.isAlive)
        if aliveNCOs.isEmpty {
            return officer.isAlive ? officer.spec.trainingMonthsWithSubordinates / 2 : 0
        }
        let ncoAvg = Double(aliveNCOs.map(\.spec.trainingMonthsWithSubordinates).reduce(0, +)) / Double(aliveNCOs.count)
        let officerMonths = officer.isAlive ? Double(officer.spec.trainingMonthsWithSubordinates) : ncoAvg * 0.7
        return Int((officerMonths * 0.45 + ncoAvg * 0.55).rounded())
    }

    /// 現場の命令発揮率 E_cmd（下士官充足率 × 士官健在度 × 訓練期間 × 下士官忠誠/萎縮）
    public var commandEfficiency: Double {
        let ncoRatio = min(1.0, Double(aliveSubOfficerCount) / Double(requiredSubOfficerCount))
        let ncoFactor = 0.25 + 0.75 * ncoRatio

        let officerFactor: Double
        if officer.isAlive {
            officerFactor = 0.65 + 0.35 * officer.effectiveSkill
        } else {
            // 士官戦死時は下士官が臨時代理指揮するが効率大幅低下
            officerFactor = aliveSubOfficerCount > 0 ? 0.48 : 0.28
        }

        let trainFactor = CommanderSpec.trainingFactor(months: effectiveTrainingMonths)

        // 下士官の忠誠度によるサボタージュ／萎縮係数（士気が低い時ほど忠誠不足が効く）
        let aliveNCOs = subOfficers.filter(\.isAlive)
        let avgLoyalty = aliveNCOs.isEmpty
            ? officer.spec.loyalty
            : aliveNCOs.map(\.spec.loyalty).reduce(0, +) / Double(aliveNCOs.count)
        let stress = max(0.0, 0.75 - morale)
        let sabotagePenalty = max(0.0, (0.85 - avgLoyalty) * stress * 0.8)
        let loyaltyFactor = max(0.55, 1.0 - sabotagePenalty)

        let shakenFactor = routingState == .shaken ? 0.72 : 1.0
        let disorderFactor = disorderTicks > 0 ? 0.70 : 1.0

        return GeometryMath.clamp(
            ncoFactor * officerFactor * trainFactor * loyaltyFactor * shakenFactor * disorderFactor,
            min: 0.15,
            max: 1.05
        )
    }

    /// 1 Tick (15秒) あたりの最大回頭角（ラジアン）
    public func maxTurnRadiansPerTick(tickDurationSeconds: Double) -> Double {
        let radPerSecond = archetype.baseTurnRateRadPerMin / 60.0
        let engagementPenalty = isEngaged ? 0.35 : 1.0
        return radPerSecond * tickDurationSeconds * commandEfficiency * engagementPenalty
    }
}
