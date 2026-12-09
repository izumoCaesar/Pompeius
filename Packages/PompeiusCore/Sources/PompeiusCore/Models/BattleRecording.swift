import Foundation

public enum SunsetRule: String, Codable, Hashable, Sendable {
    case defenderWins          // 日没まで耐えれば防衛側（敵または味方）勝利
    case casualtyRatioJudge    // 残存兵力比・損耗効率で判定決着
}

public struct VictoryRuleSet: Codable, Equatable, Sendable {
    /// 全軍崩壊ライン（健在有効兵力が初期兵力のこの割合未満で敗北）
    public let armyBreakpointRatio: Double
    public let sunsetRule: SunsetRule
    public let defenderFaction: Faction

    public init(
        armyBreakpointRatio: Double = 0.45,
        sunsetRule: SunsetRule = .casualtyRatioJudge,
        defenderFaction: Faction = .enemy
    ) {
        self.armyBreakpointRatio = GeometryMath.clamp(armyBreakpointRatio, min: 0.10, max: 0.80)
        self.sunsetRule = sunsetRule
        self.defenderFaction = defenderFaction
    }
}

/// 戦場到着の主導権（敵が先に布陣済みか、自軍が先着して地形を選べるか）
public enum DeploymentInitiative: String, Codable, Hashable, Sendable {
    case enemyDeployedFirst  // 敵布陣が見えた上で自軍の対策を練る
    case playerDeployedFirst // 自軍が先に地形を押さえる（敵初期配置は開戦まで不明）
}

/// 開戦前に総司令官へ届く「ざっくりした敵戦力の偵察報告」
public struct EnemyReconReport: Codable, Equatable, Sendable {
    public let estimatedMinSoldiers: Int
    public let estimatedMaxSoldiers: Int
    public let observedCategories: [UnitCategory]
    public let intelNoteJA: String
    public let intelNoteEN: String

    public init(
        estimatedMinSoldiers: Int,
        estimatedMaxSoldiers: Int,
        observedCategories: [UnitCategory],
        intelNoteJA: String,
        intelNoteEN: String
    ) {
        self.estimatedMinSoldiers = estimatedMinSoldiers
        self.estimatedMaxSoldiers = estimatedMaxSoldiers
        self.observedCategories = observedCategories
        self.intelNoteJA = intelNoteJA
        self.intelNoteEN = intelNoteEN
    }
}

/// 時代・戦場ごとに差し替えるシナリオパッケージ本体
public struct ScenarioPackage: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let eraCatalog: EraRosterCatalog
    public let mapData: BattlefieldMapData
    public let weatherTimeline: [WeatherKeyframe]
    public let budgetLimit: Int
    public let dayStartMinute: Int
    public let sunsetMinute: Int
    public let victoryRules: VictoryRuleSet
    public let deploymentInitiative: DeploymentInitiative
    public let enemyReconReport: EnemyReconReport?
    /// 自軍が保有する「支配下の将官（軍団長候補）ロスター」
    public let availableGroupLeaders: [CommanderSpec]
    public let enemyPreset: ArmyBuildPlan
    public let recommendedPlayerPreset: ArmyBuildPlan
    /// 疲労の影響係数（MVP初期は 0.0 で無効化、Phase 2 で 0.30 等へ有効化可能）
    public let fatigueImpactScale: Double

    public init(
        id: String,
        title: String,
        eraCatalog: EraRosterCatalog,
        mapData: BattlefieldMapData,
        weatherTimeline: [WeatherKeyframe] = [.clearDay],
        budgetLimit: Int,
        dayStartMinute: Int = 540, // 09:00
        sunsetMinute: Int = 1080,  // 18:00
        victoryRules: VictoryRuleSet = VictoryRuleSet(),
        deploymentInitiative: DeploymentInitiative = .enemyDeployedFirst,
        enemyReconReport: EnemyReconReport? = nil,
        availableGroupLeaders: [CommanderSpec] = [],
        enemyPreset: ArmyBuildPlan,
        recommendedPlayerPreset: ArmyBuildPlan,
        fatigueImpactScale: Double = 0.0
    ) {
        self.id = id
        self.title = title
        self.eraCatalog = eraCatalog
        self.mapData = mapData
        self.weatherTimeline = weatherTimeline.isEmpty ? [.clearDay] : weatherTimeline
        self.budgetLimit = budgetLimit
        self.dayStartMinute = dayStartMinute
        self.sunsetMinute = sunsetMinute
        self.victoryRules = victoryRules
        self.deploymentInitiative = deploymentInitiative
        self.enemyReconReport = enemyReconReport
        self.availableGroupLeaders = availableGroupLeaders
        self.enemyPreset = enemyPreset
        self.recommendedPlayerPreset = recommendedPlayerPreset
        self.fatigueImpactScale = fatigueImpactScale
    }
}

/// 使番（伝令）の任務種別
public enum MessengerMission: Codable, Equatable, Sendable {
    case deliverOrder(groupID: UUID, order: GroupOrder)
    case reconGroup(groupID: UUID)
    case reconSector(sectorID: String)
}

/// 戦場を移動中の伝令（使番）
public struct MessengerInFlight: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let faction: Faction
    public let mission: MessengerMission
    public var position: Vec2
    public var targetPosition: Vec2
    public var isReturning: Bool
    public var dispatchedTick: Int
    public var carriedReport: IntelligenceSnapshot?

    public init(
        id: UUID = UUID(),
        faction: Faction,
        mission: MessengerMission,
        position: Vec2,
        targetPosition: Vec2,
        dispatchedTick: Int
    ) {
        self.id = id
        self.faction = faction
        self.mission = mission
        self.position = position
        self.targetPosition = targetPosition
        self.isReturning = false
        self.dispatchedTick = dispatchedTick
        self.carriedReport = nil
    }
}

/// 伝令によって本陣へ持ち帰られた時点の戦況スナップショット（古い情報表現用）
public struct IntelligenceSnapshot: Codable, Equatable, Sendable {
    public let observedTick: Int
    public let minuteFromMidnight: Int
    public let unitID: UUID
    public let reportedPosition: Vec2
    public let reportedFacingRadians: Double
    public let reportedSoldiers: Int
    public let reportedMorale: Double
    public let reportedOfficerAlive: Bool
    public let reportedAliveNCOs: Int
    public let reportedRoutingState: RoutingState

    public init(
        observedTick: Int,
        minuteFromMidnight: Int,
        unitID: UUID,
        reportedPosition: Vec2,
        reportedFacingRadians: Double,
        reportedSoldiers: Int,
        reportedMorale: Double,
        reportedOfficerAlive: Bool,
        reportedAliveNCOs: Int,
        reportedRoutingState: RoutingState
    ) {
        self.observedTick = observedTick
        self.minuteFromMidnight = minuteFromMidnight
        self.unitID = unitID
        self.reportedPosition = reportedPosition
        self.reportedFacingRadians = reportedFacingRadians
        self.reportedSoldiers = reportedSoldiers
        self.reportedMorale = reportedMorale
        self.reportedOfficerAlive = reportedOfficerAlive
        self.reportedAliveNCOs = reportedAliveNCOs
        self.reportedRoutingState = reportedRoutingState
    }
}

public enum BattleEventKind: String, Codable, Hashable, Sendable {
    case battleStarted
    case battleSignalSounded
    case orderDispatched
    case orderExecuted
    case orderDelayed
    case orderIgnored
    case orderMisunderstood
    case messengerIntercepted
    case reconReported
    case flankAttack
    case rearAttack
    case officerKilled
    case ncoKilled
    case supremeCommanderKilled
    case unitShaken
    case unitRouted
    case routingContagion
    case groupBetrayal
    case battleEnded
}

/// 感想戦年表・将来のAI参謀講評にそのまま渡せる構造化イベントログ
public struct BattleEventLog: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let tick: Int
    public let minuteFromMidnight: Int
    public let kind: BattleEventKind
    public let faction: Faction?
    public let primaryUnitID: UUID?
    public let secondaryUnitID: UUID?
    public let visibleToPlayerAtTime: Bool
    public let summary: String
    public let metrics: [String: Double]

    public init(
        id: UUID = UUID(),
        tick: Int,
        minuteFromMidnight: Int,
        kind: BattleEventKind,
        faction: Faction? = nil,
        primaryUnitID: UUID? = nil,
        secondaryUnitID: UUID? = nil,
        visibleToPlayerAtTime: Bool = true,
        summary: String,
        metrics: [String: Double] = [:]
    ) {
        self.id = id
        self.tick = tick
        self.minuteFromMidnight = minuteFromMidnight
        self.kind = kind
        self.faction = faction
        self.primaryUnitID = primaryUnitID
        self.secondaryUnitID = secondaryUnitID
        self.visibleToPlayerAtTime = visibleToPlayerAtTime
        self.summary = summary
        self.metrics = metrics
    }
}

/// 感想戦リプレイ用の軽量ユニット状態（1分ごと等に記録）
public struct UnitSnapshot: Codable, Equatable, Sendable {
    public let unitID: UUID
    public let faction: Faction
    public let position: Vec2
    public let facingRadians: Double
    public let aliveSoldiers: Int
    public let morale: Double
    public let routingState: RoutingState
    public let commandEfficiency: Double
}

public struct TickSnapshot: Codable, Equatable, Sendable {
    public let tick: Int
    public let minuteFromMidnight: Int
    public let playerAliveSoldiers: Int
    public let enemyAliveSoldiers: Int
    public let playerCombatCapableSoldiers: Int
    public let enemyCombatCapableSoldiers: Int
    public let units: [UnitSnapshot]
}

public enum VictoryReason: String, Codable, Hashable, Sendable {
    case supremeCommanderKilled
    case armyCollapsed
    case sunsetDefenderVictory
    case sunsetCasualtyRatio
    case draw
}

public struct BattleOutcome: Codable, Equatable, Sendable {
    public let winner: Faction?
    public let reason: VictoryReason
    public let finalTick: Int
    public let finalMinuteFromMidnight: Int
    public let playerInitialSoldiers: Int
    public let playerRemainingSoldiers: Int
    public let enemyInitialSoldiers: Int
    public let enemyRemainingSoldiers: Int

    public var playerCasualties: Int { playerInitialSoldiers - playerRemainingSoldiers }
    public var enemyCasualties: Int { enemyInitialSoldiers - enemyRemainingSoldiers }

    /// 全戦闘を通じたプレイヤー側の損耗割合（0.50で互角、0.25で相手75:自分25の圧勝）
    public var playerShareOfTotalCasualties: Double {
        let total = playerCasualties + enemyCasualties
        guard total > 0 else { return 0.5 }
        return Double(playerCasualties) / Double(total)
    }
}

/// 感想戦リプレイ＆AI参謀講評API送信用の完全レコード
public struct BattleRecording: Codable, Equatable, Sendable {
    public let scenarioID: String
    public let scenarioTitle: String
    public let randomSeed: UInt64
    public let playerBuild: ArmyBuildPlan
    public let snapshots: [TickSnapshot]
    public let events: [BattleEventLog]
    public let outcome: BattleOutcome
}
