import Foundation
import XCTest
@testable import PompeiusCore

final class PompeiusCoreTests: XCTestCase {

    // MARK: - Helper Builders

    private func makeDuelScenario(
        map: BattlefieldMapData = .flatPlain(),
        weather: [WeatherKeyframe] = [.clearDay],
        playerUnits: [UnitBuildSpec],
        enemyUnits: [UnitBuildSpec],
        playerOrder: GroupOrder = .advance(sectorID: nil, stance: .advanceAttack, target: .nearestEnemy),
        enemyOrder: GroupOrder = .advance(sectorID: nil, stance: .advanceAttack, target: .nearestEnemy),
        playerGroupLeader: CommanderSpec? = nil,
        playerDirect: Bool = true,
        enemyDirect: Bool = true,
        catalog: EraRosterCatalog = SampleScenarios.romanCatalog(),
        breakpoint: Double = 0.45
    ) -> ScenarioPackage {
        let pGroup = CommandGroupBuildSpec(
            name: "自軍主力",
            isDirectlyLedBySupreme: playerDirect,
            leader: playerGroupLeader ?? CommanderSpec(name: "自軍軍団長", rank: .groupLeader, commandSkill: 0.85, loyalty: 0.92, trainingMonthsWithSubordinates: 18),
            initialOrder: playerOrder,
            units: playerUnits
        )
        let eGroup = CommandGroupBuildSpec(
            name: "敵軍主力",
            isDirectlyLedBySupreme: enemyDirect,
            leader: CommanderSpec(name: "敵軍軍団長", rank: .groupLeader, commandSkill: 0.85, loyalty: 0.92, trainingMonthsWithSubordinates: 18),
            initialOrder: enemyOrder,
            units: enemyUnits
        )
        let hqArchID = catalog.archetypes.first!.id
        let playerBuild = ArmyBuildPlan(
            faction: .player,
            supremeCommander: CommanderSpec(name: "自軍総司令官", rank: .supreme, commandSkill: 0.88, loyalty: 1.0, trainingMonthsWithSubordinates: 24),
            initialFormation: .line,
            hqGuardUnit: SampleScenarios.makeUnit(
                name: "自軍本陣",
                archetypeID: hqArchID,
                soldiers: 300,
                trainingMonths: 24,
                position: Vec2(x: 200, y: 900),
                facingRadians: 0
            ),
            groups: [pGroup],
            messengerCount: 5,
            doctrine: .centerBreakthrough
        )
        let enemyBuild = ArmyBuildPlan(
            faction: .enemy,
            supremeCommander: CommanderSpec(name: "敵軍総司令官", rank: .supreme, commandSkill: 0.88, loyalty: 1.0, trainingMonthsWithSubordinates: 24),
            initialFormation: .line,
            hqGuardUnit: SampleScenarios.makeUnit(
                name: "敵軍本陣",
                archetypeID: hqArchID,
                soldiers: 300,
                trainingMonths: 24,
                position: Vec2(x: 2800, y: 900),
                facingRadians: .pi
            ),
            groups: [eGroup],
            messengerCount: 5,
            doctrine: .defensiveTerrain
        )
        return ScenarioPackage(
            id: "test_duel",
            title: "力学検証シナリオ",
            eraCatalog: catalog,
            mapData: map,
            weatherTimeline: weather,
            budgetLimit: 10_000,
            victoryRules: VictoryRuleSet(armyBreakpointRatio: breakpoint),
            enemyPreset: enemyBuild,
            recommendedPlayerPreset: playerBuild
        )
    }

    // MARK: - 1. 完全再現性テスト (SeededRNG)

    func testDeterministicReplayWithSameSeed() {
        let pUnit = SampleScenarios.makeUnit(name: "ローマ第1隊", archetypeID: "roman_legionary", soldiers: 500, trainingMonths: 18, position: Vec2(x: 1350, y: 900), facingRadians: 0)
        let eUnit = SampleScenarios.makeUnit(name: "敵第1隊", archetypeID: "roman_legionary", soldiers: 500, trainingMonths: 18, position: Vec2(x: 1550, y: 900), facingRadians: .pi)
        let scenario = makeDuelScenario(playerUnits: [pUnit], enemyUnits: [eUnit])

        var engineA = SimulationEngine(scenario: scenario, seed: 20261209)
        var engineB = SimulationEngine(scenario: scenario, seed: 20261209)

        let outA = engineA.runUntilFinished(maxTicks: 400)
        let outB = engineB.runUntilFinished(maxTicks: 400)

        XCTAssertEqual(outA, outB, "同一シードでは勝敗・残存兵数・終了Tickが完全一致すること")
        XCTAssertEqual(engineA.events.count, engineB.events.count)
        XCTAssertEqual(engineA.snapshots.count, engineB.snapshots.count)
    }

    // MARK: - 2. 正面 50:50 vs 側面 25:75 損耗比率の100戦統計検証

    func testFrontal50_50AndFlank25_75CasualtyRatioOver100Trials() {
        // --- A. 正面 vs 正面（100戦・各12Tick = 3分間の白兵削り合い） ---
        var frontalPlayerLossSum = 0
        var frontalEnemyLossSum = 0

        let frontP = SampleScenarios.makeUnit(name: "味方正面", archetypeID: "roman_legionary", soldiers: 500, trainingMonths: 18, position: Vec2(x: 1475, y: 900), facingRadians: 0)
        let frontE = SampleScenarios.makeUnit(name: "敵正面", archetypeID: "roman_legionary", soldiers: 500, trainingMonths: 18, position: Vec2(x: 1525, y: 900), facingRadians: .pi)
        let frontScenario = makeDuelScenario(playerUnits: [frontP], enemyUnits: [frontE], breakpoint: 0.10)

        for seed in 1...100 {
            var engine = SimulationEngine(scenario: frontScenario, seed: UInt64(seed))
            for _ in 0..<12 { engine.step() }
            let pAlive = engine.units.first(where: { $0.name == "味方正面" })!.aliveSoldiers
            let eAlive = engine.units.first(where: { $0.name == "敵正面" })!.aliveSoldiers
            frontalPlayerLossSum += (500 - pAlive)
            frontalEnemyLossSum += (500 - eAlive)
        }

        let frontalPlayerShare = Double(frontalPlayerLossSum) / Double(frontalPlayerLossSum + frontalEnemyLossSum)
        print(String(format: "[100戦検証] 正面衝突 損耗比: 自軍 %.1f%% : 敵軍 %.1f%%", frontalPlayerShare * 100, (1 - frontalPlayerShare) * 100))
        XCTAssertTrue((0.46...0.54).contains(frontalPlayerShare), "正面同条件の損耗比は50:50付近へ収束すること (実測: \(frontalPlayerShare))")

        // --- B. 正面 vs 側面（敵が北を向いた状態へ、自軍が東側=側面から突入：100戦・反応前の初動6Tick） ---
        var flankAttackerLossSum = 0
        var flankDefenderLossSum = 0

        // 敵は北(-pi/2)向き、味方は東から西(pi)へ側面突入（接触角90° = .flank・両軍まったく同スペック18ヶ月）
        let flankP = SampleScenarios.makeUnit(name: "側面攻撃隊", archetypeID: "roman_legionary", soldiers: 500, trainingMonths: 18, position: Vec2(x: 1550, y: 900), facingRadians: .pi)
        let flankE = SampleScenarios.makeUnit(name: "側面被弾隊", archetypeID: "roman_legionary", soldiers: 500, trainingMonths: 18, position: Vec2(x: 1500, y: 900), facingRadians: -.pi / 2)
        let flankScenario = makeDuelScenario(
            playerUnits: [flankP],
            enemyUnits: [flankE],
            playerOrder: .advance(sectorID: nil, stance: .advanceAttack, target: .nearestEnemy),
            enemyOrder: .holdLine(sectorID: nil),
            breakpoint: 0.10
        )

        for seed in 101...200 {
            var engine = SimulationEngine(scenario: flankScenario, seed: UInt64(seed))
            // 反応遅延・回頭完了前の純粋側面接触フェーズ（初動3Tick）を計測
            for _ in 0..<3 { engine.step() }
            let pAlive = engine.units.first(where: { $0.name == "側面攻撃隊" })!.aliveSoldiers
            let eAlive = engine.units.first(where: { $0.name == "側面被弾隊" })!.aliveSoldiers
            flankAttackerLossSum += (500 - pAlive)
            flankDefenderLossSum += (500 - eAlive)
        }

        let flankAttackerShare = Double(flankAttackerLossSum) / Double(flankAttackerLossSum + flankDefenderLossSum)
        let flankDefenderShare = 1.0 - flankAttackerShare
        print(String(format: "[100戦検証] 純粋側面攻撃(同練度) 損耗比: 攻撃側 %.1f%% : 側面被弾側 %.1f%%", flankAttackerShare * 100, flankDefenderShare * 100))
        XCTAssertTrue((0.21...0.29).contains(flankAttackerShare), "純粋な同条件側面攻撃の損耗割合は25%帯（21〜29%）へ収束すること (実測: \(flankAttackerShare))")
        XCTAssertTrue((0.71...0.79).contains(flankDefenderShare), "純粋な同条件側面被弾の損耗割合は75%帯（71〜79%）へ収束すること (実測: \(flankDefenderShare))")
    }

    // MARK: - 3. 高低差（標高差 +50m）による有利の100戦検証

    func testElevationAdvantageOver100Trials() {
        let slopeMap = BattlefieldMapData.eastWestSlope(westElevation: 50, eastElevation: 0)
        // 左（西 x=1470）が高台+50m、右（東 x=1530）が低地0m
        let highP = SampleScenarios.makeUnit(name: "高台部隊", archetypeID: "roman_legionary", soldiers: 500, trainingMonths: 18, position: Vec2(x: 1475, y: 900), facingRadians: 0)
        let lowE = SampleScenarios.makeUnit(name: "低地部隊", archetypeID: "roman_legionary", soldiers: 500, trainingMonths: 18, position: Vec2(x: 1525, y: 900), facingRadians: .pi)
        let scenario = makeDuelScenario(map: slopeMap, playerUnits: [highP], enemyUnits: [lowE], playerOrder: .holdLine(sectorID: nil))

        var highWins = 0
        var totalPlayerShare = 0.0
        for seed in 1...100 {
            var engine = SimulationEngine(scenario: scenario, seed: UInt64(seed))
            let outcome = engine.runUntilFinished(maxTicks: 400)
            if outcome.winner == .player { highWins += 1 }
            totalPlayerShare += outcome.playerShareOfTotalCasualties
        }

        let avgShare = totalPlayerShare / 100.0
        print(String(format: "[100戦検証] 高台(+50m) vs 低地(0m): 高台勝率 %d%% / 高台損耗割合 %.1f%%", highWins, avgShare * 100))
        XCTAssertGreaterThanOrEqual(highWins, 75, "標高+50mの高台側は明確に勝率優位になること")
        XCTAssertLessThan(avgShare, 0.43, "高台側の損耗割合が明確に低くなること")
    }

    // MARK: - 4. 訓練期間 & 下士官充足率（4階層現場層）の100戦検証

    func testTrainingMonthsAndNCOSufficiencyImpactOver100Trials() {
        // 同じ兵数500・同じ重装歩兵でも、古参(訓練24ヶ月・下士官5/5) vs 新兵(訓練1ヶ月・下士官2/5)
        let veteran = SampleScenarios.makeUnit(name: "古参軍団兵", archetypeID: "roman_legionary", soldiers: 500, trainingMonths: 24, skill: 0.88, ncoCount: 5, requiredNCOs: 5, position: Vec2(x: 1465, y: 900), facingRadians: 0)
        let recruits = SampleScenarios.makeUnit(name: "急造新兵隊", archetypeID: "roman_legionary", soldiers: 500, trainingMonths: 1, skill: 0.65, ncoCount: 2, requiredNCOs: 5, position: Vec2(x: 1535, y: 900), facingRadians: .pi)
        let scenario = makeDuelScenario(playerUnits: [veteran], enemyUnits: [recruits])

        var veteranWins = 0
        var avgVeteranCasualtyShare = 0.0
        for seed in 1...100 {
            var engine = SimulationEngine(scenario: scenario, seed: UInt64(seed))
            let outcome = engine.runUntilFinished(maxTicks: 400)
            if outcome.winner == .player { veteranWins += 1 }
            avgVeteranCasualtyShare += outcome.playerShareOfTotalCasualties
        }
        avgVeteranCasualtyShare /= 100.0
        print(String(format: "[100戦検証] 古参(24m・下士官5/5) vs 新兵(1m・下士官2/5): 古参勝率 %d%% / 古参損耗比 %.1f%%", veteranWins, avgVeteranCasualtyShare * 100))
        XCTAssertGreaterThanOrEqual(veteranWins, 90, "同じ兵数でも訓練期間と下士官充足の差で古参が圧倒すること")
        XCTAssertLessThan(avgVeteranCasualtyShare, 0.35)

        // 下士官が戦死すると兵士が残っていても commandEfficiency が激減することを直接検証
        var unit = TacticalUnitState(
            id: UUID(),
            name: "検証部隊",
            faction: .player,
            groupID: UUID(),
            archetype: SampleScenarios.romanCatalog().archetypes[0],
            officer: OfficerRuntimeState(spec: veteran.officer),
            subOfficers: veteran.subOfficers.map { OfficerRuntimeState(spec: $0) },
            requiredSubOfficerCount: 5,
            initialSoldiers: 500,
            position: .zero,
            facingRadians: 0
        )
        let fullEff = unit.commandEfficiency
        unit.subOfficers[0].isAlive = false
        unit.subOfficers[1].isAlive = false
        unit.subOfficers[2].isAlive = false
        let degradedEff = unit.commandEfficiency
        XCTAssertLessThan(degradedEff, fullEff * 0.65, "下士官の戦死により兵数500のままでも発揮率が大幅に低下すること")
    }

    // MARK: - 5. 総司令官直轄（兼任）と指揮負担ペナルティ・伝令派遣検証

    func testDirectSupremeCommandAndOverloadPenalty() {
        let u1 = SampleScenarios.makeUnit(name: "第1隊", archetypeID: "roman_legionary", soldiers: 400, trainingMonths: 12, position: Vec2(x: 900, y: 900), facingRadians: 0)
        let e1 = SampleScenarios.makeUnit(name: "敵隊", archetypeID: "roman_legionary", soldiers: 400, trainingMonths: 12, position: Vec2(x: 2000, y: 900), facingRadians: .pi)

        // 非直轄（軍団長あり）：命令発令で使番が消費され、即時には切り替わらない
        let delegatedScenario = makeDuelScenario(playerUnits: [u1], enemyUnits: [e1], playerOrder: .holdLine(sectorID: nil), playerDirect: false)
        var delegatedEngine = SimulationEngine(scenario: delegatedScenario, seed: 7)
        let groupID = delegatedEngine.groups.first(where: { $0.name == "自軍主力" })!.id
        let beforeMessengers = delegatedEngine.availableMessengers[.player]!
        let issued = delegatedEngine.issueGroupOrder(groupID: groupID, order: .advance(sectorID: nil, stance: .allOutCharge, target: .nearestEnemy))
        XCTAssertTrue(issued)
        XCTAssertEqual(delegatedEngine.availableMessengers[.player], beforeMessengers - 1, "部下の軍団長への命令は使番を1名消費すること")
        XCTAssertEqual(delegatedEngine.groups.first(where: { $0.id == groupID })?.currentOrder, .holdLine(sectorID: nil), "使番が到着するまで命令は未反映であること")

        // 直轄（総司令官兼任）：使番消費ゼロ・即時実行
        let directScenario = makeDuelScenario(playerUnits: [u1], enemyUnits: [e1], playerOrder: .holdLine(sectorID: nil), playerDirect: true)
        var directEngine = SimulationEngine(scenario: directScenario, seed: 7)
        let directGroupID = directEngine.groups.first(where: { $0.name == "自軍主力" })!.id
        let directMessengersBefore = directEngine.availableMessengers[.player]!
        XCTAssertTrue(directEngine.issueGroupOrder(groupID: directGroupID, order: .flank(side: .right, target: .exposedFlank)))
        XCTAssertEqual(directEngine.availableMessengers[.player], directMessengersBefore, "直轄集団は使番を消費しないこと")

        // 直轄過多ペナルティ検証（1集団なら1.0、4集団直轄なら大幅ペナルティ）
        let fakeDirectGroups = (0..<4).map { idx in
            CommandGroupRuntimeState(id: UUID(), name: "直轄\(idx)", faction: .player, isDirectlyLedBySupreme: true, leader: nil, currentOrder: .holdLine(sectorID: nil))
        }
        XCTAssertEqual(CommandAndAI.directCommandOverloadFactor(groups: Array(fakeDirectGroups.prefix(1)), faction: .player), 1.0, accuracy: 0.001)
        XCTAssertLessThanOrEqual(CommandAndAI.directCommandOverloadFactor(groups: fakeDirectGroups, faction: .player), 0.65)
    }

    // MARK: - 6. 戦国カタログ：鉄砲の直射（味方遮蔽）＆ 雨天ペナルティ vs 弓の曲射

    func testTeppoDirectLineOfFireAndRainPenaltyVsBowArc() {
        let sengoku = SampleScenarios.sengokuCatalog()
        // 味方歩兵が鉄砲隊と敵の間に立っている場合、直射の鉄砲は射線が塞がれて撃てない
        let teppo = SampleScenarios.makeUnit(name: "鉄砲隊", archetypeID: "ashigaru_teppo", soldiers: 300, trainingMonths: 12, position: Vec2(x: 1000, y: 900), facingRadians: 0)
        let blocker = SampleScenarios.makeUnit(name: "前衛槍隊", archetypeID: "ashigaru_spear", soldiers: 400, trainingMonths: 12, position: Vec2(x: 1050, y: 900), facingRadians: 0)
        let enemy = SampleScenarios.makeUnit(name: "敵武者", archetypeID: "samurai_heavy", soldiers: 400, trainingMonths: 12, position: Vec2(x: 1110, y: 900), facingRadians: .pi)

        let blockedScenario = makeDuelScenario(
            playerUnits: [teppo, blocker],
            enemyUnits: [enemy],
            playerOrder: .holdLine(sectorID: nil),
            enemyOrder: .holdLine(sectorID: nil),
            catalog: sengoku
        )
        var blockedEngine = SimulationEngine(scenario: blockedScenario, seed: 99)
        let initialAmmo = blockedEngine.units.first(where: { $0.name == "鉄砲隊" })!.remainingAmmo
        for _ in 0..<6 { blockedEngine.step() }
        let afterBlockedAmmo = blockedEngine.units.first(where: { $0.name == "鉄砲隊" })!.remainingAmmo
        XCTAssertEqual(afterBlockedAmmo, initialAmmo, "直射武器（鉄砲）は味方が射線上にいると発砲できないこと")

        // 射線が通った状態での「晴れ vs 豪雨」比較
        let clearScenario = makeDuelScenario(weather: [.clearDay], playerUnits: [teppo], enemyUnits: [enemy], playerOrder: .holdLine(sectorID: nil), enemyOrder: .holdLine(sectorID: nil), catalog: sengoku)
        let rainScenario = makeDuelScenario(weather: [.heavyRain], playerUnits: [teppo], enemyUnits: [enemy], playerOrder: .holdLine(sectorID: nil), enemyOrder: .holdLine(sectorID: nil), catalog: sengoku)

        var clearLosses = 0
        var rainLosses = 0
        for seed in 1...30 {
            var eClear = SimulationEngine(scenario: clearScenario, seed: UInt64(seed))
            var eRain = SimulationEngine(scenario: rainScenario, seed: UInt64(seed))
            for _ in 0..<12 {
                eClear.step()
                eRain.step()
            }
            clearLosses += (400 - eClear.units.first(where: { $0.name == "敵武者" })!.aliveSoldiers)
            rainLosses += (400 - eRain.units.first(where: { $0.name == "敵武者" })!.aliveSoldiers)
        }
        print("[天候検証] 鉄砲斉射30戦 敵損耗合計: 晴れ \(clearLosses) 名 vs 豪雨 \(rainLosses) 名")
        XCTAssertGreaterThan(clearLosses, rainLosses * 2, "豪雨時は鉄砲の損耗出力が晴天時の半分以下に落ち込むこと")

        // 曲射（弓兵）は味方の頭越しに発射できること
        let archer = SampleScenarios.makeUnit(name: "クレタ弓兵", archetypeID: "cretan_archers", soldiers: 300, trainingMonths: 12, position: Vec2(x: 1000, y: 900), facingRadians: 0)
        let romanBlocker = SampleScenarios.makeUnit(name: "前衛軍団兵", archetypeID: "roman_legionary", soldiers: 400, trainingMonths: 12, position: Vec2(x: 1060, y: 900), facingRadians: 0)
        let romanEnemy = SampleScenarios.makeUnit(name: "敵歩兵", archetypeID: "roman_legionary", soldiers: 400, trainingMonths: 12, position: Vec2(x: 1140, y: 900), facingRadians: .pi)
        let arcScenario = makeDuelScenario(playerUnits: [archer, romanBlocker], enemyUnits: [romanEnemy], playerOrder: .holdLine(sectorID: nil), enemyOrder: .holdLine(sectorID: nil))
        var arcEngine = SimulationEngine(scenario: arcScenario, seed: 55)
        let bowAmmoBefore = arcEngine.units.first(where: { $0.name == "クレタ弓兵" })!.remainingAmmo
        for _ in 0..<6 { arcEngine.step() }
        XCTAssertLessThan(arcEngine.units.first(where: { $0.name == "クレタ弓兵" })!.remainingAmmo, bowAmmoBefore, "曲射武器（弓）は味方越しに射撃できること")
    }

    // MARK: - 7. 軍団長の裏切り（寝返り）検証

    func testLowLoyaltyGroupBetrayalFlipsFaction() {
        let traitorLeader = CommanderSpec(name: "日和見の軍団長", rank: .groupLeader, commandSkill: 0.70, loyalty: 0.10, trainingMonthsWithSubordinates: 2)
        let leftUnit = SampleScenarios.makeUnit(name: "左翼外様部隊", archetypeID: "auxiliary_light", soldiers: 450, trainingMonths: 3, loyalty: 0.20, position: Vec2(x: 1100, y: 650), facingRadians: 0)
        let enemyUnit = SampleScenarios.makeUnit(name: "敵主力", archetypeID: "roman_legionary", soldiers: 600, trainingMonths: 18, position: Vec2(x: 1350, y: 900), facingRadians: .pi)
        let scenario = makeDuelScenario(
            playerUnits: [leftUnit],
            enemyUnits: [enemyUnit],
            playerOrder: .holdLine(sectorID: nil),
            playerGroupLeader: traitorLeader,
            playerDirect: false,
            breakpoint: 0.15
        )

        var betrayedAtLeastOnce = false
        for seed in 1...40 {
            var engine = SimulationEngine(scenario: scenario, seed: UInt64(seed))
            let groupID = engine.groups.first(where: { $0.name == "自軍主力" })!.id
            _ = engine.issueGroupOrder(groupID: groupID, order: .advance(sectorID: nil, stance: .allOutCharge, target: .nearestEnemy))
            for _ in 0..<60 {
                engine.step()
                if engine.events.contains(where: { $0.kind == .groupBetrayal }) {
                    betrayedAtLeastOnce = true
                    XCTAssertEqual(engine.groups.first(where: { $0.id == groupID })?.faction, .enemy)
                    XCTAssertEqual(engine.units.first(where: { $0.name == "左翼外様部隊" })?.faction, .enemy)
                    break
                }
            }
            if betrayedAtLeastOnce { break }
        }
        XCTAssertTrue(betrayedAtLeastOnce, "忠誠度が極端に低い戦術集団は命令失敗または劣勢時に敵陣営へ寝返ること")
    }

    // MARK: - 8. 予算検証 & 感想戦 BattleRecording の完全JSONエンコード/デコード

    func testBudgetValidatorAndBattleRecordingJSONRoundTrip() throws {
        let catalog = SampleScenarios.romanCatalog()
        let pUnit = SampleScenarios.makeUnit(name: "ローマ重装隊", archetypeID: "roman_legionary", soldiers: 450, trainingMonths: 12, position: Vec2(x: 1300, y: 900), facingRadians: 0)
        let eUnit = SampleScenarios.makeUnit(name: "敵部隊", archetypeID: "auxiliary_light", soldiers: 550, trainingMonths: 4, position: Vec2(x: 1650, y: 900), facingRadians: .pi)
        let scenario = makeDuelScenario(playerUnits: [pUnit], enemyUnits: [eUnit])

        let budget = BudgetValidator.evaluate(plan: scenario.recommendedPlayerPreset, catalog: catalog, budgetLimit: 3000)
        XCTAssertGreaterThan(budget.soldierCost, 0)
        XCTAssertGreaterThan(budget.trainingCost, 0)
        XCTAssertTrue(budget.isWithinBudget)

        var engine = SimulationEngine(scenario: scenario, seed: 12345)
        _ = engine.runUntilFinished(maxTicks: 400)
        let recording = engine.makeBattleRecording()

        XCTAssertFalse(recording.snapshots.isEmpty)
        XCTAssertFalse(recording.events.isEmpty)

        // 将来のAI参謀講評APIへそのまま送信できるJSON互換性を保証
        let encoder = JSONEncoder()
        let jsonData = try encoder.encode(recording)
        let decoded = try JSONDecoder().decode(BattleRecording.self, from: jsonData)
        XCTAssertEqual(decoded.outcome, recording.outcome)
        XCTAssertEqual(decoded.events.count, recording.events.count)
        print("[JSON検証] 感想戦ログJSONサイズ: \(jsonData.count / 1024) KB (イベント \(recording.events.count) 件 / スナップショット \(recording.snapshots.count) フレーム)")
    }

    // MARK: - 9. 兵種相性：長槍ファランクス vs 重騎兵（正面撃退 vs 側面崩壊）

    func testPikemenAntiCavalryFrontVsFlank() {
        // 正面衝突：長槍(400)が重騎兵(250)の突撃を正面から迎撃 → 重騎兵が撃退・敗走し大損耗
        let pikesFront = SampleScenarios.makeUnit(name: "長槍隊", archetypeID: "phalanx_pikemen", soldiers: 400, trainingMonths: 18, position: Vec2(x: 1450, y: 900), facingRadians: 0)
        let cavFront = SampleScenarios.makeUnit(name: "重騎兵", archetypeID: "heavy_cavalry", soldiers: 250, trainingMonths: 18, position: Vec2(x: 1580, y: 900), facingRadians: .pi)
        let frontScenario = makeDuelScenario(
            playerUnits: [pikesFront],
            enemyUnits: [cavFront],
            playerOrder: .holdLine(sectorID: nil),
            enemyOrder: .advance(sectorID: nil, stance: .allOutCharge, target: .nearestEnemy),
            breakpoint: 0.60
        )

        var cavRoutedCount = 0
        var frontPikeLosses = 0
        var frontCavLosses = 0
        for seed in 1...40 {
            var engine = SimulationEngine(scenario: frontScenario, seed: UInt64(seed))
            for _ in 0..<90 {
                engine.step()
                if engine.isFinished { break }
            }
            let pikes = engine.units.first(where: { $0.name == "長槍隊" })!
            let cav = engine.units.first(where: { $0.name == "重騎兵" })!
            if cav.routingState == .routed || cav.isEliminated { cavRoutedCount += 1 }
            frontPikeLosses += (400 - pikes.aliveSoldiers)
            frontCavLosses += (250 - cav.aliveSoldiers)
        }
        let cavFrontLossShare = Double(frontCavLosses) / Double(max(1, frontPikeLosses + frontCavLosses))

        // 側面奇襲：北を向く長槍(400)の側面へ重騎兵(250)が突入 → 鈍足回頭のせいで長槍側が大損耗
        let pikesFlanked = SampleScenarios.makeUnit(name: "長槍隊", archetypeID: "phalanx_pikemen", soldiers: 400, trainingMonths: 18, position: Vec2(x: 1500, y: 900), facingRadians: -.pi / 2)
        let cavFlanking = SampleScenarios.makeUnit(name: "重騎兵", archetypeID: "heavy_cavalry", soldiers: 250, trainingMonths: 18, position: Vec2(x: 1575, y: 900), facingRadians: .pi)
        let flankScenario = makeDuelScenario(
            playerUnits: [pikesFlanked],
            enemyUnits: [cavFlanking],
            playerOrder: .holdLine(sectorID: nil),
            enemyOrder: .advance(sectorID: nil, stance: .allOutCharge, target: .nearestEnemy),
            breakpoint: 0.10
        )

        var pikeFlankLosses = 0
        var cavFlankLosses = 0
        for seed in 1...40 {
            var engine = SimulationEngine(scenario: flankScenario, seed: UInt64(seed))
            for _ in 0..<6 { engine.step() }
            pikeFlankLosses += (400 - engine.units.first(where: { $0.name == "長槍隊" })!.aliveSoldiers)
            cavFlankLosses += (250 - engine.units.first(where: { $0.name == "重騎兵" })!.aliveSoldiers)
        }
        let pikeShareWhenFlanked = Double(pikeFlankLosses) / Double(max(1, pikeFlankLosses + cavFlankLosses))
        print(String(format: "[兵種相性] 長槍 vs 重騎兵: 正面迎撃での騎兵敗走率 %d%% (騎兵損耗割合 %.1f%%) / 側面奇襲時の長槍損耗割合 %.1f%%", Int(Double(cavRoutedCount) / 40.0 * 100), cavFrontLossShare * 100, pikeShareWhenFlanked * 100))

        XCTAssertGreaterThanOrEqual(cavRoutedCount, 32, "長槍は正面からの騎兵突撃を高確率で撃退・敗走させること")
        XCTAssertGreaterThan(cavFrontLossShare, 0.65, "正面迎撃では騎兵側が圧倒的な損耗を受けること")
        XCTAssertGreaterThan(pikeShareWhenFlanked, 0.72, "同じ長槍でも側面を突かれると回頭が遅く重騎兵に大損耗させられること")
    }

    // MARK: - 10. 対陣フェーズ → 開戦合図（ラッパ／法螺貝）の一斉発動検証

    func testStandoffPhaseAndBattleSignalTrigger() {
        let pUnit = SampleScenarios.makeUnit(name: "待機軍団兵", archetypeID: "roman_legionary", soldiers: 450, trainingMonths: 20, position: Vec2(x: 900, y: 900), facingRadians: 0)
        let eUnit = SampleScenarios.makeUnit(name: "敵高台隊", archetypeID: "roman_legionary", soldiers: 450, trainingMonths: 20, position: Vec2(x: 2100, y: 900), facingRadians: .pi)
        let scenario = makeDuelScenario(
            playerUnits: [pUnit],
            enemyUnits: [eUnit],
            playerOrder: .advance(sectorID: nil, stance: .advanceAttack, target: .nearestEnemy),
            enemyOrder: .holdLine(sectorID: nil),
            playerDirect: false
        )

        var engine = SimulationEngine(scenario: scenario, seed: 77, startInStandoff: true)
        XCTAssertEqual(engine.playerBattlePhase, .standoff)
        let startPos = engine.units.first(where: { $0.name == "待機軍団兵" })!.position
        let messengersBefore = engine.availableMessengers[.player]!

        // 対陣中は2分（8 Tick）経っても自軍は初期陣地で待機したまま動かず、時刻だけ進む
        for _ in 0..<8 { engine.step() }
        let posAfterWait = engine.units.first(where: { $0.name == "待機軍団兵" })!.position
        XCTAssertLessThan(posAfterWait.distance(to: startPos), 5.0, "開戦合図前の対陣中は自軍が前進しないこと")
        XCTAssertEqual(engine.currentMinuteFromMidnight, scenario.dayStartMinute + 2)

        // 軍用ラッパを吹くと使番消費ゼロで予定作戦（前進攻勢）が一斉発動する
        engine.soundBattleSignal(faction: .player)
        XCTAssertEqual(engine.playerBattlePhase, .engaged)
        XCTAssertEqual(engine.availableMessengers[.player], messengersBefore, "全軍への開戦合図は使番を消費しないこと")
        XCTAssertTrue(engine.events.contains(where: { $0.kind == .battleSignalSounded }))

        for _ in 0..<12 { engine.step() }
        let posAfterSignal = engine.units.first(where: { $0.name == "待機軍団兵" })!.position
        XCTAssertGreaterThan(posAfterSignal.x, startPos.x + 120.0, "開戦合図後に部隊が予定作戦通り前進を開始すること")
    }

    // MARK: - 11. 軍団統合スパン負担ペナルティ & 領地由来ロック検証

    func testGroupSpanOverloadAndLeaderLock() {
        XCTAssertEqual(CommandAndAI.groupSpanOverloadFactor(unitCount: 2), 1.0, accuracy: 0.001)
        XCTAssertEqual(CommandAndAI.groupSpanOverloadFactor(unitCount: 3), 1.0, accuracy: 0.001)
        XCTAssertEqual(CommandAndAI.groupSpanOverloadFactor(unitCount: 4), 0.90, accuracy: 0.001)
        XCTAssertEqual(CommandAndAI.groupSpanOverloadFactor(unitCount: 5), 0.80, accuracy: 0.001)

        let lockedGroup = CommandGroupBuildSpec(
            name: "外様大名備",
            isDirectlyLedBySupreme: false,
            isLeaderLocked: true,
            leader: CommanderSpec(name: "外様大名", rank: .groupLeader, commandSkill: 0.74, loyalty: 0.28, trainingMonthsWithSubordinates: 4),
            initialOrder: .holdLine(sectorID: nil),
            units: []
        )
        XCTAssertTrue(lockedGroup.isLeaderLocked)
    }
}
