import Foundation

public enum Faction: String, Codable, Hashable, Sendable {
    case player
    case enemy

    public var opponent: Faction {
        self == .player ? .enemy : .player
    }
}

/// 史実の会戦をカバーする6基本兵種カテゴリ（ロジックのif文ではなくパラメータ差を主軸とする）
public enum UnitCategory: String, Codable, Hashable, Sendable, CaseIterable {
    case heavyInfantry
    case lightInfantry
    case pikemen
    case ranged
    case lightCavalry
    case heavyCavalry

    public var isCavalry: Bool {
        self == .lightCavalry || self == .heavyCavalry
    }
}

public enum TrajectoryType: String, Codable, Hashable, Sendable {
    case arc     // 曲射（弓・投石：味方越し射撃可）
    case direct  // 直射（鉄砲・強弩・投槍：味方が射線にいると不可）
}

/// 弓・強弩・鉄砲・投槍（ピルム等）を統一表現する投射武器定義
public struct RangedWeaponSpec: Codable, Equatable, Sendable {
    public let name: String
    public let trajectory: TrajectoryType
    public let maxRangeMeters: Double
    public let minRangeMeters: Double
    public let initialAmmoPerSoldier: Int
    public let reloadTicks: Int
    public let firepower: Double
    public let armorPiercing: Double
    public let moraleShock: Double
    public let rainPenalty: Double   // 0.0 (雨の影響なし) 〜 0.85 (雨で大幅減衰)

    public init(
        name: String,
        trajectory: TrajectoryType,
        maxRangeMeters: Double,
        minRangeMeters: Double = 10.0,
        initialAmmoPerSoldier: Int,
        reloadTicks: Int,
        firepower: Double,
        armorPiercing: Double,
        moraleShock: Double,
        rainPenalty: Double
    ) {
        self.name = name
        self.trajectory = trajectory
        self.maxRangeMeters = maxRangeMeters
        self.minRangeMeters = minRangeMeters
        self.initialAmmoPerSoldier = initialAmmoPerSoldier
        self.reloadTicks = reloadTicks
        self.firepower = firepower
        self.armorPiercing = armorPiercing
        self.moraleShock = moraleShock
        self.rainPenalty = rainPenalty
    }
}

/// データ駆動の兵種パラメータセット
public struct UnitArchetype: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let displayName: String
    public let category: UnitCategory
    public let costPerSoldier: Double
    public let moveSpeedMps: Double
    public let baseTurnRateRadPerMin: Double
    public let meleeAttack: Double
    public let meleeDefense: Double
    public let chargeBonus: Double
    public let antiCavalryMultiplier: Double
    public let roughTerrainResistance: Double  // 0.0〜1.0（高いほど森・湿地ペナルティ軽減）
    public let baseMoraleResilience: Double    // 0.5〜1.5（高いほど士気が落ちにくい）
    public let rangedWeapon: RangedWeaponSpec?

    public init(
        id: String,
        displayName: String,
        category: UnitCategory,
        costPerSoldier: Double,
        moveSpeedMps: Double,
        baseTurnRateRadPerMin: Double,
        meleeAttack: Double,
        meleeDefense: Double,
        chargeBonus: Double,
        antiCavalryMultiplier: Double,
        roughTerrainResistance: Double,
        baseMoraleResilience: Double,
        rangedWeapon: RangedWeaponSpec? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.category = category
        self.costPerSoldier = costPerSoldier
        self.moveSpeedMps = moveSpeedMps
        self.baseTurnRateRadPerMin = baseTurnRateRadPerMin
        self.meleeAttack = meleeAttack
        self.meleeDefense = meleeDefense
        self.chargeBonus = chargeBonus
        self.antiCavalryMultiplier = antiCavalryMultiplier
        self.roughTerrainResistance = roughTerrainResistance
        self.baseMoraleResilience = baseMoraleResilience
        self.rangedWeapon = rangedWeapon
    }
}

/// 時代・地域パッケージごとに差し替える指揮4階層の表示ラベル
public struct EraRankLabels: Codable, Equatable, Sendable {
    public let supreme: String
    public let groupLeader: String
    public let officer: String
    public let nco: String

    public init(supreme: String, groupLeader: String, officer: String, nco: String) {
        self.supreme = supreme
        self.groupLeader = groupLeader
        self.officer = officer
        self.nco = nco
    }

    public static let roman = EraRankLabels(
        supreme: "執政官（総司令官）",
        groupLeader: "軍団長（レガトゥス）",
        officer: "士官（トリブヌス）",
        nco: "百人隊長（ケントゥリオ）"
    )

    public static let sengoku = EraRankLabels(
        supreme: "総大将",
        groupLeader: "備大将（武将）",
        officer: "物頭（足軽大将）",
        nco: "小頭"
    )

    public static let medievalScottish = EraRankLabels(
        supreme: "国王・総指揮官",
        groupLeader: "翼長（領主）",
        officer: "中隊長（騎士）",
        nco: "軍曹"
    )
}

/// 時代ごとの開戦合図（全軍一斉作戦発動のシグナル）
public enum EraSignalKind: String, Codable, Hashable, Sendable {
    case tuba     // 古代ローマ：軍用ラッパ（トゥバ）
    case horagai  // 戦国日本：法螺貝
    case horn     // 中世欧州：戦角笛
}

/// 時代別の兵種カタログと編成コスト表
public struct EraRosterCatalog: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let eraName: String
    public let rankLabels: EraRankLabels
    public let battleSignal: EraSignalKind
    public let archetypes: [UnitArchetype]
    public let trainingCostPerMonthPer100Soldiers: Double
    public let messengerCost: Int

    public init(
        id: String,
        eraName: String,
        rankLabels: EraRankLabels,
        battleSignal: EraSignalKind = .tuba,
        archetypes: [UnitArchetype],
        trainingCostPerMonthPer100Soldiers: Double = 4.0,
        messengerCost: Int = 25
    ) {
        self.id = id
        self.eraName = eraName
        self.rankLabels = rankLabels
        self.battleSignal = battleSignal
        self.archetypes = archetypes
        self.trainingCostPerMonthPer100Soldiers = trainingCostPerMonthPer100Soldiers
        self.messengerCost = messengerCost
    }

    public func archetype(id: String) -> UnitArchetype? {
        archetypes.first(where: { $0.id == id })
    }
}

/// 開戦前に選択する初期陣形プリセット
public enum FormationPreset: String, Codable, Hashable, Sendable, CaseIterable {
    case line      // 横陣（標準）
    case kakuyoku  // 鶴翼の陣（両翼包囲）
    case gyorin    // 魚鱗の陣（中央厚め）
    case hoshi     // 鋒矢の陣（一点突破）
    case hoen      // 方円の陣（全周防御）
    case oblique   // 斜線陣（片翼集中）
}

public enum WeatherKind: String, Codable, Hashable, Sendable {
    case clear
    case fog
    case rain
    case heavyRain
}

/// 時刻に応じた戦場天候キーフレーム
public struct WeatherKeyframe: Codable, Equatable, Sendable {
    public let minuteFromMidnight: Int
    public let kind: WeatherKind
    public let visibilityMeters: Double
    public let transmissionModifier: Double  // 霧や嵐で命令伝達が乱れる係数 (0.5〜1.0)
    public let rainIntensity: Double         // 0.0 (乾燥) 〜 1.0 (豪雨)
    public let mudSpeedPenalty: Double       // 0.0 (乾いた地面) 〜 0.35 (ぬかるみ)

    public init(
        minuteFromMidnight: Int,
        kind: WeatherKind,
        visibilityMeters: Double,
        transmissionModifier: Double,
        rainIntensity: Double,
        mudSpeedPenalty: Double
    ) {
        self.minuteFromMidnight = minuteFromMidnight
        self.kind = kind
        self.visibilityMeters = visibilityMeters
        self.transmissionModifier = transmissionModifier
        self.rainIntensity = rainIntensity
        self.mudSpeedPenalty = mudSpeedPenalty
    }

    public static let clearDay = WeatherKeyframe(
        minuteFromMidnight: 360,
        kind: .clear,
        visibilityMeters: 1600,
        transmissionModifier: 1.0,
        rainIntensity: 0.0,
        mudSpeedPenalty: 0.0
    )

    public static let denseFog = WeatherKeyframe(
        minuteFromMidnight: 360,
        kind: .fog,
        visibilityMeters: 320,
        transmissionModifier: 0.72,
        rainIntensity: 0.1,
        mudSpeedPenalty: 0.05
    )

    public static let heavyRain = WeatherKeyframe(
        minuteFromMidnight: 360,
        kind: .heavyRain,
        visibilityMeters: 650,
        transmissionModifier: 0.80,
        rainIntensity: 1.0,
        mudSpeedPenalty: 0.28
    )
}
