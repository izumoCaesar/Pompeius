import Foundation

/// 戦闘進行フェーズ（対陣待機 → 開戦合図による一斉発動）
public enum BattlePhase: String, Codable, Hashable, Sendable {
    case standoff // 対陣・待機中（天候や敵の動きを見極め、開戦合図を待つ）
    case engaged  // 作戦開始済み
}

/// UI非依存の純粋Swift戦術シミュレーションエンジン（1 Tick = 15秒）
public struct SimulationEngine: Sendable {
    public static let tickDurationSeconds: Double = 15.0
    public static let ticksPerMinute: Int = 4

    public let scenario: ScenarioPackage
    public let randomSeed: UInt64
    public let playerBuild: ArmyBuildPlan
    public let enemyBuild: ArmyBuildPlan

    public private(set) var currentTick: Int = 0
    public private(set) var playerBattlePhase: BattlePhase = .engaged
    public private(set) var groups: [CommandGroupRuntimeState] = []
    public private(set) var units: [TacticalUnitState] = []
    public private(set) var messengers: [MessengerInFlight] = []
    public private(set) var availableMessengers: [Faction: Int] = [:]
    public private(set) var intelligenceCache: [Faction: [UUID: IntelligenceSnapshot]] = [.player: [:], .enemy: [:]]
    public private(set) var events: [BattleEventLog] = []
    public private(set) var snapshots: [TickSnapshot] = []
    public private(set) var outcome: BattleOutcome?

    private var rng: SeededRNG
    private let playerInitialSoldiers: Int
    private let enemyInitialSoldiers: Int
    private var supremeAlive: [Faction: Bool] = [.player: true, .enemy: true]

    public var currentMinuteFromMidnight: Int {
        scenario.dayStartMinute + (currentTick / Self.ticksPerMinute)
    }

    public var currentWeather: WeatherKeyframe {
        let minute = currentMinuteFromMidnight
        return scenario.weatherTimeline
            .filter { $0.minuteFromMidnight <= minute }
            .max(by: { $0.minuteFromMidnight < $1.minuteFromMidnight })
            ?? scenario.weatherTimeline.first
            ?? .clearDay
    }

    public var isFinished: Bool {
        outcome != nil
    }

    public init(
        scenario: ScenarioPackage,
        playerBuild: ArmyBuildPlan? = nil,
        enemyBuild: ArmyBuildPlan? = nil,
        seed: UInt64 = 42,
        startInStandoff: Bool = false
    ) {
        self.scenario = scenario
        self.randomSeed = seed
        self.playerBuild = playerBuild ?? scenario.recommendedPlayerPreset
        self.enemyBuild = enemyBuild ?? scenario.enemyPreset
        self.playerBattlePhase = startInStandoff ? .standoff : .engaged
        self.rng = SeededRNG(seed: seed)

        var builtGroups: [CommandGroupRuntimeState] = []
        var builtUnits: [TacticalUnitState] = []

        func materializeArmy(_ plan: ArmyBuildPlan) -> Int {
            var totalSoldiers = 0

            // 本陣グループ（総司令官直轄・不退転）
            let hqGroupID = UUID(uuidString: plan.faction == .player ? "00000000-0000-0000-0000-000000000001" : "00000000-0000-0000-0000-000000000002")!
            let hqGroup = CommandGroupRuntimeState(
                id: hqGroupID,
                name: "\(plan.faction == .player ? "自軍" : "敵軍")本陣",
                faction: plan.faction,
                isDirectlyLedBySupreme: true,
                leader: OfficerRuntimeState(spec: plan.supremeCommander),
                currentOrder: .holdLine(sectorID: nil)
            )
            builtGroups.append(hqGroup)

            if let hqArch = scenario.eraCatalog.archetype(id: plan.hqGuardUnit.archetypeID) ?? scenario.eraCatalog.archetypes.first {
                let hqUnit = TacticalUnitState(
                    id: plan.hqGuardUnit.id,
                    name: plan.hqGuardUnit.name,
                    faction: plan.faction,
                    groupID: hqGroupID,
                    archetype: hqArch,
                    officer: OfficerRuntimeState(spec: plan.hqGuardUnit.officer),
                    subOfficers: plan.hqGuardUnit.subOfficers.map { OfficerRuntimeState(spec: $0) },
                    requiredSubOfficerCount: plan.hqGuardUnit.requiredSubOfficerCount,
                    initialSoldiers: plan.hqGuardUnit.initialSoldiers,
                    position: scenario.mapData.clampPosition(plan.hqGuardUnit.initialPosition),
                    facingRadians: plan.hqGuardUnit.initialFacingRadians,
                    isUnbreakable: true,
                    containsSupremeCommander: true,
                    initialMorale: 0.95
                )
                builtUnits.append(hqUnit)
                totalSoldiers += hqUnit.initialSoldiers
            }

            // 通常戦術集団（第2層）と配下コマ（第3層）
            for groupSpec in plan.groups {
                let leaderState = groupSpec.leader.map { OfficerRuntimeState(spec: $0) }
                // 対陣モード開始時は、自軍の前線集団は開戦合図までその場で待機(holdLine)し、予定作戦を保持する
                let activeStartOrder: GroupOrder = (startInStandoff && plan.faction == .player)
                    ? .holdLine(sectorID: nil)
                    : groupSpec.initialOrder
                let groupRuntime = CommandGroupRuntimeState(
                    id: groupSpec.id,
                    name: groupSpec.name,
                    faction: plan.faction,
                    isDirectlyLedBySupreme: groupSpec.isDirectlyLedBySupreme,
                    leader: leaderState,
                    currentOrder: activeStartOrder,
                    plannedInitialOrder: groupSpec.initialOrder
                )
                builtGroups.append(groupRuntime)

                for unitSpec in groupSpec.units {
                    guard let arch = scenario.eraCatalog.archetype(id: unitSpec.archetypeID) ?? scenario.eraCatalog.archetypes.first else {
                        continue
                    }
                    let unit = TacticalUnitState(
                        id: unitSpec.id,
                        name: unitSpec.name,
                        faction: plan.faction,
                        groupID: groupSpec.id,
                        archetype: arch,
                        officer: OfficerRuntimeState(spec: unitSpec.officer),
                        subOfficers: unitSpec.subOfficers.map { OfficerRuntimeState(spec: $0) },
                        requiredSubOfficerCount: unitSpec.requiredSubOfficerCount,
                        initialSoldiers: unitSpec.initialSoldiers,
                        position: scenario.mapData.clampPosition(unitSpec.initialPosition),
                        facingRadians: unitSpec.initialFacingRadians
                    )
                    builtUnits.append(unit)
                    totalSoldiers += unit.initialSoldiers
                }
            }
            return totalSoldiers
        }

        self.playerInitialSoldiers = materializeArmy(self.playerBuild)
        self.enemyInitialSoldiers = materializeArmy(self.enemyBuild)
        self.groups = builtGroups
        self.units = builtUnits
        self.availableMessengers = [
            .player: self.playerBuild.messengerCount,
            .enemy: self.enemyBuild.messengerCount
        ]

        // 初期割当と開戦記録
        CommandAndAI.updateCommandGroupAssignments(groups: self.groups, units: &self.units, map: scenario.mapData, rng: &self.rng)
        self.events.append(BattleEventLog(
            tick: 0,
            minuteFromMidnight: scenario.dayStartMinute,
            kind: .battleStarted,
            visibleToPlayerAtTime: true,
            summary: "\(scenario.title) 開戦（自軍 \(playerInitialSoldiers) 名 vs 敵軍 \(enemyInitialSoldiers) 名）"
        ))
        self.snapshots.append(makeTickSnapshot())
    }

    // MARK: - Player / Supreme Commander Public Actions

    /// 開戦合図（軍用ラッパ / 法螺貝 / 角笛）を鳴らし、対陣中の全軍団へ予定作戦を一斉発動させる（使番消費ゼロ）
    public mutating func soundBattleSignal(faction: Faction = .player) {
        guard !isFinished else { return }
        if faction == .player {
            guard playerBattlePhase == .standoff else { return }
            playerBattlePhase = .engaged
        }

        let signalLabel: String = switch scenario.eraCatalog.battleSignal {
        case .tuba:    "軍用ラッパ（トゥバ）"
        case .horagai: "法螺貝"
        case .horn:    "戦角笛"
        }

        events.append(BattleEventLog(
            tick: currentTick,
            minuteFromMidnight: currentMinuteFromMidnight,
            kind: .battleSignalSounded,
            faction: faction,
            visibleToPlayerAtTime: true,
            summary: "\(signalLabel)が響き渡る！全軍、事前の作戦行動を一斉開始！"
        ))

        for gIdx in groups.indices where groups[gIdx].faction == faction && !groups[gIdx].name.contains("本陣") {
            let planned = groups[gIdx].plannedInitialOrder
            if groups[gIdx].isDirectlyLedBySupreme {
                groups[gIdx].currentOrder = planned
                groups[gIdx].lastOrderReceivedTick = currentTick
            } else {
                // 集団長の技量と共同訓練期間に応じて出足にわずかな差（0〜2 Tick = 0〜30秒）が生じる
                let skill = groups[gIdx].leader?.effectiveSkill ?? 0.5
                let train = CommanderSpec.trainingFactor(months: groups[gIdx].leader?.spec.trainingMonthsWithSubordinates ?? 0)
                let readiness = skill * train
                if readiness >= 0.72 {
                    groups[gIdx].currentOrder = planned
                    groups[gIdx].lastOrderReceivedTick = currentTick
                } else {
                    groups[gIdx].pendingOrder = planned
                    groups[gIdx].pendingOrderDelayTicks = readiness >= 0.52 ? 1 : 2
                }
            }
        }
        CommandAndAI.updateCommandGroupAssignments(groups: groups, units: &units, map: scenario.mapData, rng: &rng)
    }

    /// 総司令官から戦術集団長へ抽象コマンドを発令（使番を1名派遣、直轄集団は即時処理）
    @discardableResult
    public mutating func issueGroupOrder(
        faction: Faction = .player,
        groupID: UUID,
        order: GroupOrder
    ) -> Bool {
        guard !isFinished else { return false }
        guard let gIdx = groups.firstIndex(where: { $0.id == groupID && $0.faction == faction }) else {
            return false
        }

        // 直轄集団は使番不要で即時判定
        if groups[gIdx].isDirectlyLedBySupreme {
            CommandAndAI.deliverOrderToGroup(
                group: &groups[gIdx],
                order: order,
                allGroups: groups,
                units: &units,
                weather: currentWeather,
                tick: currentTick,
                minute: currentMinuteFromMidnight,
                rng: &rng,
                events: &events
            )
            CommandAndAI.updateCommandGroupAssignments(groups: groups, units: &units, map: scenario.mapData, rng: &rng)
            return true
        }

        guard availableMessengers[faction, default: 0] > 0 else { return false }
        guard let hqPos = units.first(where: { $0.faction == faction && $0.containsSupremeCommander })?.position,
              let targetPos = CommandAndAI.groupCenterPosition(groupID: groupID, units: units) else {
            return false
        }

        availableMessengers[faction, default: 0] -= 1
        let messenger = MessengerInFlight(
            faction: faction,
            mission: .deliverOrder(groupID: groupID, order: order),
            position: hqPos,
            targetPosition: targetPos,
            dispatchedTick: currentTick
        )
        messengers.append(messenger)
        events.append(BattleEventLog(
            tick: currentTick,
            minuteFromMidnight: currentMinuteFromMidnight,
            kind: .orderDispatched,
            faction: faction,
            visibleToPlayerAtTime: faction == .player,
            summary: "\(groups[gIdx].name) へ向けて命令の使番を派遣。"
        ))
        return true
    }

    /// 使番（斥候）を派遣して指定集団またはセクターの最新情報を取得する
    @discardableResult
    public mutating func dispatchRecon(faction: Faction = .player, mission: MessengerMission) -> Bool {
        guard !isFinished else { return false }
        guard availableMessengers[faction, default: 0] > 0 else { return false }
        guard let hqPos = units.first(where: { $0.faction == faction && $0.containsSupremeCommander })?.position else {
            return false
        }

        let targetPos: Vec2
        switch mission {
        case .reconGroup(let groupID):
            guard let center = CommandAndAI.groupCenterPosition(groupID: groupID, units: units) else { return false }
            targetPos = center
        case .reconSector(let sectorID):
            guard let sector = scenario.mapData.sectors.first(where: { $0.id == sectorID }) else { return false }
            targetPos = sector.center
        case .deliverOrder:
            return false
        }

        availableMessengers[faction, default: 0] -= 1
        messengers.append(MessengerInFlight(
            faction: faction,
            mission: mission,
            position: hqPos,
            targetPosition: targetPos,
            dispatchedTick: currentTick
        ))
        return true
    }

    /// 総司令部（本陣ユニット）の移動指示
    public mutating func moveHQ(faction: Faction = .player, to position: Vec2) {
        guard !isFinished else { return }
        if let hqIdx = units.firstIndex(where: { $0.faction == faction && $0.containsSupremeCommander }) {
            units[hqIdx].assignment.moveTarget = scenario.mapData.clampPosition(position)
            units[hqIdx].assignment.stance = .advanceAttack
        }
    }

    // MARK: - Fog of War / Line of Sight Query

    /// 本陣（総司令部）から現在直接目視できているユニットID集合を返す
    public func visibleUnitIDsFromHQ(for faction: Faction = .player) -> Set<UUID> {
        guard let hq = units.first(where: { $0.faction == faction && $0.containsSupremeCommander }) else {
            return []
        }
        let maxVis = currentWeather.visibilityMeters
        var result: Set<UUID> = [hq.id]
        for unit in units where !unit.isEliminated {
            if scenario.mapData.hasLineOfSight(from: hq.position, to: unit.position, maxVisibilityMeters: maxVis) {
                result.insert(unit.id)
            }
        }
        return result
    }

    // MARK: - Core Simulation Tick (15秒ステップ)

    /// 戦場時間を 1 Tick（15秒）進める
    public mutating func step() {
        guard !isFinished else { return }
        currentTick += 1
        let minute = currentMinuteFromMidnight
        let weather = currentWeather
        let playerVisibleIDs = visibleUnitIDsFromHQ(for: .player)

        // 1. 伝令（使番）移動・遅延命令適用・裏切り判定
        CommandAndAI.updateMessengersAndPendingOrders(
            messengers: &messengers,
            groups: &groups,
            units: &units,
            intelligenceCache: &intelligenceCache,
            availableMessengers: &availableMessengers,
            map: scenario.mapData,
            weather: weather,
            tick: currentTick,
            minuteFromMidnight: minute,
            tickDurationSeconds: Self.tickDurationSeconds,
            rng: &rng,
            events: &events,
            hqVisibleUnitIDs: playerVisibleIDs
        )

        // 2. 敵総司令官AI（本陣視界内の敵のみを参照）
        let enemyVisibleIDs = visibleUnitIDsFromHQ(for: .enemy)
        let enemySpottedPlayerPositions = units
            .filter { $0.faction == .player && enemyVisibleIDs.contains($0.id) }
            .map(\.position)
        var pendingEnemyOrders: [(UUID, GroupOrder)] = []
        CommandAndAI.evaluateEnemySupremeAI(
            doctrine: enemyBuild.doctrine,
            groups: groups,
            units: units,
            visibleEnemyPositions: enemySpottedPlayerPositions,
            availableMessengers: availableMessengers[.enemy, default: 0],
            tick: currentTick,
            dispatchOrder: { groupID, order in
                pendingEnemyOrders.append((groupID, order))
            }
        )
        for (groupID, order) in pendingEnemyOrders {
            _ = issueGroupOrder(faction: .enemy, groupID: groupID, order: order)
        }

        // 3. 敵味方共通：戦術集団長AIによる配下コマ割当更新（1分ごと = 4 Tickごと）
        if currentTick % Self.ticksPerMinute == 0 {
            CommandAndAI.updateCommandGroupAssignments(groups: groups, units: &units, map: scenario.mapData, rng: &rng)
        }

        // 4. 物理移動・自律回頭・衝突押し合い・味方すり抜け
        PhysicsAndMovement.updateMovementAndTurning(
            units: &units,
            map: scenario.mapData,
            weather: weather,
            fatigueImpactScale: scenario.fatigueImpactScale,
            tickDurationSeconds: Self.tickDurationSeconds,
            rng: &rng
        )

        // 5. 白兵戦・投射戦・指揮官戦死・士気＆潰走・敗走連鎖
        let eventCountBeforeCombat = events.count
        CombatResolver.resolveCombatTick(
            units: &units,
            map: scenario.mapData,
            weather: weather,
            fatigueImpactScale: scenario.fatigueImpactScale,
            tick: currentTick,
            minuteFromMidnight: minute,
            rng: &rng,
            events: &events,
            hqVisibleUnitIDs: playerVisibleIDs
        )

        // 総司令官戦死イベントを検知
        for event in events[eventCountBeforeCombat...] where event.kind == .supremeCommanderKilled {
            if let killedFaction = event.faction {
                supremeAlive[killedFaction] = false
            }
        }

        // 6. 感想戦スナップショット記録（30秒ごと = 2 Tickごと：0.5倍速リプレイでも滑らかに表示）
        if currentTick % 2 == 0 {
            snapshots.append(makeTickSnapshot())
        }

        // 7. 勝敗判定
        evaluateVictoryConditions()
    }

    /// 決着（または最大Tick）まで高速ヘッドレス実行
    @discardableResult
    public mutating func runUntilFinished(maxTicks: Int = 3200) -> BattleOutcome {
        while !isFinished && currentTick < maxTicks {
            step()
        }
        if let outcome { return outcome }
        // maxTicks到達時は強制的に日没判定
        let fallback = buildOutcome(winner: nil, reason: .draw)
        self.outcome = fallback
        return fallback
    }

    /// 感想戦リプレイ＆AI参謀講評用の完全JSONレコードを生成
    public func makeBattleRecording() -> BattleRecording {
        let finalOutcome = outcome ?? buildOutcome(winner: nil, reason: .draw)
        return BattleRecording(
            scenarioID: scenario.id,
            scenarioTitle: scenario.title,
            randomSeed: randomSeed,
            playerBuild: playerBuild,
            snapshots: snapshots,
            events: events,
            outcome: finalOutcome
        )
    }

    // MARK: - Victory Conditions

    private mutating func evaluateVictoryConditions() {
        // 1. 総司令官戦死
        let pAlive = supremeAlive[.player] ?? true
        let eAlive = supremeAlive[.enemy] ?? true
        if !pAlive && !eAlive {
            finalizeBattle(winner: nil, reason: .supremeCommanderKilled, text: "両軍総司令官が相討ちとなった！")
            return
        } else if !eAlive {
            finalizeBattle(winner: .player, reason: .supremeCommanderKilled, text: "敵総司令官を討ち取り、自軍の勝利！")
            return
        } else if !pAlive {
            finalizeBattle(winner: .enemy, reason: .supremeCommanderKilled, text: "自軍総司令官が戦死し、敗北となった。")
            return
        }

        // 2. 全軍崩壊ライン（Army Breakpoint）
        let playerCapable = units.filter { $0.faction == .player && $0.isCombatCapable }.map(\.aliveSoldiers).reduce(0, +)
        let enemyCapable = units.filter { $0.faction == .enemy && $0.isCombatCapable }.map(\.aliveSoldiers).reduce(0, +)
        let playerRatio = Double(playerCapable) / Double(max(1, playerInitialSoldiers))
        let enemyRatio = Double(enemyCapable) / Double(max(1, enemyInitialSoldiers))

        let breakpoint = scenario.victoryRules.armyBreakpointRatio
        if playerRatio < breakpoint && enemyRatio < breakpoint {
            let winner: Faction? = playerRatio > enemyRatio ? .player : (enemyRatio > playerRatio ? .enemy : nil)
            finalizeBattle(winner: winner, reason: .armyCollapsed, text: "両軍が崩壊ラインに達し、残存率の優劣で決着。")
            return
        } else if enemyRatio < breakpoint {
            finalizeBattle(winner: .player, reason: .armyCollapsed, text: "敵軍が全軍崩壊ラインを下回り総崩れ！自軍の勝利。")
            return
        } else if playerRatio < breakpoint {
            finalizeBattle(winner: .enemy, reason: .armyCollapsed, text: "自軍が全軍崩壊ラインを下回り総崩れとなった。")
            return
        }

        // 3. 日没判定
        if currentMinuteFromMidnight >= scenario.sunsetMinute {
            switch scenario.victoryRules.sunsetRule {
            case .defenderWins:
                let def = scenario.victoryRules.defenderFaction
                finalizeBattle(winner: def, reason: .sunsetDefenderVictory, text: "日没を迎え、防衛側が守り切った。")
            case .casualtyRatioJudge:
                let playerRemaining = units.filter { $0.faction == .player }.map(\.aliveSoldiers).reduce(0, +)
                let enemyRemaining = units.filter { $0.faction == .enemy }.map(\.aliveSoldiers).reduce(0, +)
                let pLossRate = 1.0 - Double(playerRemaining) / Double(max(1, playerInitialSoldiers))
                let eLossRate = 1.0 - Double(enemyRemaining) / Double(max(1, enemyInitialSoldiers))
                if abs(pLossRate - eLossRate) < 0.05 {
                    finalizeBattle(winner: nil, reason: .draw, text: "日没により両軍撤収。損耗伯仲で引き分け。")
                } else if pLossRate < eLossRate {
                    finalizeBattle(winner: .player, reason: .sunsetCasualtyRatio, text: "日没判定：損耗比率で上回り自軍の戦術的勝利。")
                } else {
                    finalizeBattle(winner: .enemy, reason: .sunsetCasualtyRatio, text: "日没判定：損耗比率で劣り自軍の敗北。")
                }
            }
        }
    }

    private mutating func finalizeBattle(winner: Faction?, reason: VictoryReason, text: String) {
        let result = buildOutcome(winner: winner, reason: reason)
        self.outcome = result
        snapshots.append(makeTickSnapshot())
        events.append(BattleEventLog(
            tick: currentTick,
            minuteFromMidnight: currentMinuteFromMidnight,
            kind: .battleEnded,
            faction: winner,
            visibleToPlayerAtTime: true,
            summary: text,
            metrics: [
                "playerCasualties": Double(result.playerCasualties),
                "enemyCasualties": Double(result.enemyCasualties),
                "playerCasualtyShare": result.playerShareOfTotalCasualties
            ]
        ))
    }

    private func buildOutcome(winner: Faction?, reason: VictoryReason) -> BattleOutcome {
        let playerRemaining = units.filter { $0.faction == .player }.map(\.aliveSoldiers).reduce(0, +)
        let enemyRemaining = units.filter { $0.faction == .enemy }.map(\.aliveSoldiers).reduce(0, +)
        return BattleOutcome(
            winner: winner,
            reason: reason,
            finalTick: currentTick,
            finalMinuteFromMidnight: currentMinuteFromMidnight,
            playerInitialSoldiers: playerInitialSoldiers,
            playerRemainingSoldiers: playerRemaining,
            enemyInitialSoldiers: enemyInitialSoldiers,
            enemyRemainingSoldiers: enemyRemaining
        )
    }

    private func makeTickSnapshot() -> TickSnapshot {
        let pAlive = units.filter { $0.faction == .player }.map(\.aliveSoldiers).reduce(0, +)
        let eAlive = units.filter { $0.faction == .enemy }.map(\.aliveSoldiers).reduce(0, +)
        let pCapable = units.filter { $0.faction == .player && $0.isCombatCapable }.map(\.aliveSoldiers).reduce(0, +)
        let eCapable = units.filter { $0.faction == .enemy && $0.isCombatCapable }.map(\.aliveSoldiers).reduce(0, +)
        return TickSnapshot(
            tick: currentTick,
            minuteFromMidnight: currentMinuteFromMidnight,
            playerAliveSoldiers: pAlive,
            enemyAliveSoldiers: eAlive,
            playerCombatCapableSoldiers: pCapable,
            enemyCombatCapableSoldiers: eCapable,
            units: units.map {
                UnitSnapshot(
                    unitID: $0.id,
                    faction: $0.faction,
                    position: $0.position,
                    facingRadians: $0.facingRadians,
                    aliveSoldiers: $0.aliveSoldiers,
                    morale: $0.morale,
                    routingState: $0.routingState,
                    commandEfficiency: $0.commandEfficiency
                )
            }
        )
    }
}
