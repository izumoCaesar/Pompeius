import Foundation

/// 指揮系統の4階層
public enum CommandRank: String, Codable, Hashable, Sendable {
    case supreme      // 第1層：総司令官
    case groupLeader  // 第2層：戦術集団長（軍団長 / 備大将 / 翼長）
    case officer      // 第3層：士官（マップ上コマの現場指揮官）
    case nco          // 第4層：下士官（百人隊長 / 小頭 / 軍曹：思考なし・発揮率に直結）
}

/// 軍団長・士官の行動姿勢（敵味方共通の行動部品）
public enum EngagementStance: String, Codable, Hashable, Sendable, CaseIterable {
    case holdGround     // 自分からは攻撃せず守りに徹する
    case advanceAttack  // 隊列を維持して前進・交戦
    case allOutCharge   // 陣形維持より速度重視で突撃
    case flankManeuver  // 正面を避けて側面・背後へ回り込み
    case skirmish       // 射程を維持して遠距離戦・接近されたら後退
    case withdraw       // 正面を向けた計画後退
}

/// 敵の目標選定ルール（敵味方共通の行動部品）
public enum TargetRule: String, Codable, Hashable, Sendable, CaseIterable {
    case nearestEnemy    // 最も距離の近い敵
    case exposedFlank    // 側面・背後が空いている敵
    case rangedPriority  // 投射歩兵（弓・鉄砲）を優先
    case enemyHQ         // 敵総司令部を優先
}

/// 敵総司令官AIの戦略ドクトリン（シナリオパッケージ側で選択）
public enum SupremeDoctrine: String, Codable, Hashable, Sendable, CaseIterable {
    case defensiveTerrain     // 高台・地形防衛型
    case doubleEnvelopment    // 両翼包囲型
    case centerBreakthrough   // 中央突破型
    case opportunisticCounter // 前半待機・後半反撃型
}

public enum FlankSide: String, Codable, Hashable, Sendable {
    case left
    case right
}

/// 総司令官 → 戦術集団長（第2層）へ発出する抽象コマンド
public enum GroupOrder: Codable, Equatable, Sendable {
    case advance(sectorID: String?, stance: EngagementStance, target: TargetRule)
    case holdLine(sectorID: String?)
    case flank(side: FlankSide, target: TargetRule)
    case commitReserve(supportGroupID: UUID)
    case withdraw
    case rally

    public var primaryStance: EngagementStance {
        switch self {
        case .advance(_, let stance, _): return stance
        case .holdLine:                  return .holdGround
        case .flank:                     return .flankManeuver
        case .commitReserve:             return .advanceAttack
        case .withdraw:                  return .withdraw
        case .rally:                     return .holdGround
        }
    }

    public var primaryTargetRule: TargetRule {
        switch self {
        case .advance(_, _, let target): return target
        case .holdLine:                  return .nearestEnemy
        case .flank(_, let target):      return target
        case .commitReserve:             return .nearestEnemy
        case .withdraw:                  return .nearestEnemy
        case .rally:                     return .nearestEnemy
        }
    }
}

/// 指揮官スペック（総司令官・集団長・士官・下士官すべて共通型）
public struct CommanderSpec: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let name: String
    public let rank: CommandRank
    public let commandSkill: Double                // 0.0...1.0
    public let loyalty: Double                     // 0.0...1.0（低いと日和見・裏切り・サボタージュ）
    public let trainingMonthsWithSubordinates: Int // 配下との訓練期間（0〜36ヶ月）
    public let costPoints: Int

    public init(
        id: UUID = UUID(),
        name: String,
        rank: CommandRank,
        commandSkill: Double,
        loyalty: Double = 0.90,
        trainingMonthsWithSubordinates: Int,
        costPoints: Int = 50
    ) {
        self.id = id
        self.name = name
        self.rank = rank
        self.commandSkill = GeometryMath.clamp(commandSkill, min: 0.05, max: 1.0)
        self.loyalty = GeometryMath.clamp(loyalty, min: 0.05, max: 1.0)
        self.trainingMonthsWithSubordinates = max(0, trainingMonthsWithSubordinates)
        self.costPoints = max(0, costPoints)
    }

    /// 訓練期間から練度係数（0.55 〜 約0.99 の収穫逓減カーブ）を算出
    public static func trainingFactor(months: Int) -> Double {
        let m = Double(max(0, months))
        return 0.55 + 0.45 * (1.0 - exp(-m / 10.5))
    }
}

/// 戦闘中の指揮官（士官・下士官・集団長）のランタイム状態
public struct OfficerRuntimeState: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID { spec.id }
    public let spec: CommanderSpec
    public var isAlive: Bool
    public var isWounded: Bool

    public init(spec: CommanderSpec, isAlive: Bool = true, isWounded: Bool = false) {
        self.spec = spec
        self.isAlive = isAlive
        self.isWounded = isWounded
    }

    public var effectiveSkill: Double {
        guard isAlive else { return 0.0 }
        return isWounded ? spec.commandSkill * 0.65 : spec.commandSkill
    }
}

/// 編成フェーズで作成する1コマ（士官ユニット）の定義
public struct UnitBuildSpec: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let name: String
    public let archetypeID: String
    public let initialSoldiers: Int
    public let officer: CommanderSpec
    public let subOfficers: [CommanderSpec]
    public let requiredSubOfficerCount: Int
    public let initialPosition: Vec2
    public let initialFacingRadians: Double

    public init(
        id: UUID = UUID(),
        name: String,
        archetypeID: String,
        initialSoldiers: Int,
        officer: CommanderSpec,
        subOfficers: [CommanderSpec],
        requiredSubOfficerCount: Int,
        initialPosition: Vec2,
        initialFacingRadians: Double
    ) {
        self.id = id
        self.name = name
        self.archetypeID = archetypeID
        self.initialSoldiers = max(1, initialSoldiers)
        self.officer = officer
        self.subOfficers = subOfficers
        self.requiredSubOfficerCount = max(1, requiredSubOfficerCount)
        self.initialPosition = initialPosition
        self.initialFacingRadians = initialFacingRadians
    }
}

/// 第2層：戦術集団（軍団・備・翼）の編成定義
public struct CommandGroupBuildSpec: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let name: String
    /// true の場合、総司令官が直轄（兼任）し第2層への伝令遅延・裏切りをスキップ
    public let isDirectlyLedBySupreme: Bool
    /// true の場合、領地・家臣団由来のため将官と部隊の引き剥がし（落下傘すげ替え）が不可
    public let isLeaderLocked: Bool
    public let leader: CommanderSpec?
    public let initialOrder: GroupOrder
    public let units: [UnitBuildSpec]

    public init(
        id: UUID = UUID(),
        name: String,
        isDirectlyLedBySupreme: Bool = false,
        isLeaderLocked: Bool = false,
        leader: CommanderSpec? = nil,
        initialOrder: GroupOrder,
        units: [UnitBuildSpec]
    ) {
        self.id = id
        self.name = name
        self.isDirectlyLedBySupreme = isDirectlyLedBySupreme
        self.isLeaderLocked = isLeaderLocked
        self.leader = leader
        self.initialOrder = initialOrder
        self.units = units
    }
}

/// 軍全体の事前編成プラン（予算制の出力物）
public struct ArmyBuildPlan: Codable, Equatable, Sendable {
    public let faction: Faction
    public let supremeCommander: CommanderSpec
    public let initialFormation: FormationPreset
    public let hqGuardUnit: UnitBuildSpec
    public let groups: [CommandGroupBuildSpec]
    public let messengerCount: Int
    public let doctrine: SupremeDoctrine

    public init(
        faction: Faction,
        supremeCommander: CommanderSpec,
        initialFormation: FormationPreset,
        hqGuardUnit: UnitBuildSpec,
        groups: [CommandGroupBuildSpec],
        messengerCount: Int = 5,
        doctrine: SupremeDoctrine = .doubleEnvelopment
    ) {
        self.faction = faction
        self.supremeCommander = supremeCommander
        self.initialFormation = initialFormation
        self.hqGuardUnit = hqGuardUnit
        self.groups = groups
        self.messengerCount = max(1, messengerCount)
        self.doctrine = doctrine
    }
}

/// 第2層：戦術集団の戦闘中状態
public struct CommandGroupRuntimeState: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let name: String
    public var faction: Faction            // 裏切り（寝返り）で陣営反転可能
    public let originalFaction: Faction
    public let isDirectlyLedBySupreme: Bool
    public var leader: OfficerRuntimeState?
    public var currentOrder: GroupOrder
    /// 対陣フェーズで待機し、開戦合図（ラッパ／法螺貝）で一斉発動させる予定作戦
    public var plannedInitialOrder: GroupOrder
    public var pendingOrder: GroupOrder?
    public var pendingOrderDelayTicks: Int
    public var hasBetrayed: Bool
    public var lastOrderReceivedTick: Int

    public init(
        id: UUID,
        name: String,
        faction: Faction,
        isDirectlyLedBySupreme: Bool,
        leader: OfficerRuntimeState?,
        currentOrder: GroupOrder,
        plannedInitialOrder: GroupOrder? = nil
    ) {
        self.id = id
        self.name = name
        self.faction = faction
        self.originalFaction = faction
        self.isDirectlyLedBySupreme = isDirectlyLedBySupreme
        self.leader = leader
        self.currentOrder = currentOrder
        self.plannedInitialOrder = plannedInitialOrder ?? currentOrder
        self.pendingOrder = nil
        self.pendingOrderDelayTicks = 0
        self.hasBetrayed = false
        self.lastOrderReceivedTick = 0
    }
}

/// 予算検証結果（事前編成のトレードオフ計算）
public struct BudgetEvaluation: Equatable, Sendable {
    public let totalCost: Int
    public let soldierCost: Int
    public let commanderCost: Int
    public let trainingCost: Int
    public let messengerCost: Int
    public let budgetLimit: Int

    public var isWithinBudget: Bool { totalCost <= budgetLimit }
    public var remainingBudget: Int { budgetLimit - totalCost }
}

public enum BudgetValidator {
    public static func evaluate(
        plan: ArmyBuildPlan,
        catalog: EraRosterCatalog,
        budgetLimit: Int
    ) -> BudgetEvaluation {
        var soldierCost = 0.0
        var commanderCost = plan.supremeCommander.costPoints
        var trainingCost = 0.0

        func accountUnit(_ unit: UnitBuildSpec) {
            if let arch = catalog.archetype(id: unit.archetypeID) {
                soldierCost += Double(unit.initialSoldiers) * arch.costPerSoldier
            }
            commanderCost += unit.officer.costPoints
            for nco in unit.subOfficers {
                commanderCost += nco.costPoints
            }
            let avgMonths = unit.subOfficers.isEmpty
                ? Double(unit.officer.trainingMonthsWithSubordinates)
                : (Double(unit.officer.trainingMonthsWithSubordinates) +
                   Double(unit.subOfficers.map(\.trainingMonthsWithSubordinates).reduce(0, +)) / Double(unit.subOfficers.count)) * 0.5
            trainingCost += (Double(unit.initialSoldiers) / 100.0) * avgMonths * catalog.trainingCostPerMonthPer100Soldiers
        }

        accountUnit(plan.hqGuardUnit)
        for group in plan.groups {
            if let leader = group.leader, !group.isDirectlyLedBySupreme {
                commanderCost += leader.costPoints
            }
            for unit in group.units {
                accountUnit(unit)
            }
        }

        let messengerTotal = plan.messengerCount * catalog.messengerCost
        let sInt = Int(soldierCost.rounded())
        let tInt = Int(trainingCost.rounded())
        let total = sInt + commanderCost + tInt + messengerTotal

        return BudgetEvaluation(
            totalCost: total,
            soldierCost: sInt,
            commanderCost: commanderCost,
            trainingCost: tInt,
            messengerCost: messengerTotal,
            budgetLimit: budgetLimit
        )
    }
}
