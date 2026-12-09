import Foundation
import PompeiusCore

/// Phase 1 MVP 用のプレイアブル・シナリオ定義（同一エンジンでの時代パック入れ替えを実証）
enum BuiltInScenarios {
    static func allScenarios() -> [ScenarioPackage] {
        [pharsalusStyleRomanScenario(), sekigaharaStyleSengokuScenario()]
    }

    // MARK: - シナリオ1：古代ローマ期（高台・河川・森林による側面奇襲と陣形戦）

    static func pharsalusStyleRomanScenario() -> ScenarioPackage {
        let catalog = SampleScenarios.romanCatalog()
        let map = makeTacticalMap(
            originLat: 39.29,
            originLon: 22.38,
            westHillCenter: Vec2(x: 620, y: 1120),
            eastHillCenter: Vec2(x: 2350, y: 620),
            forestCenter: Vec2(x: 1920, y: 1260),
            riverYStart: 420,
            riverYEnd: 680,
            hasFieldFortifications: true
        )

        let playerPlan = ArmyBuildPlan(
            faction: .player,
            supremeCommander: CommanderSpec(name: "執政官 ポンペイウス", rank: .supreme, commandSkill: 0.88, loyalty: 1.0, trainingMonthsWithSubordinates: 24, costPoints: 0),
            initialFormation: .line,
            hqGuardUnit: SampleScenarios.makeUnit(
                name: "本陣親衛隊",
                archetypeID: "roman_legionary",
                soldiers: 300,
                trainingMonths: 24,
                skill: 0.90,
                ncoCount: 4,
                requiredNCOs: 4,
                position: Vec2(x: 560, y: 1080),
                facingRadians: 0
            ),
            groups: [
                CommandGroupBuildSpec(
                    name: "左翼第1軍団",
                    isDirectlyLedBySupreme: false,
                    leader: CommanderSpec(name: "軍団長 グラックス", rank: .groupLeader, commandSkill: 0.84, loyalty: 0.92, trainingMonthsWithSubordinates: 20, costPoints: 80),
                    initialOrder: .advance(sectorID: "left", stance: .advanceAttack, target: .nearestEnemy),
                    units: [
                        SampleScenarios.makeUnit(name: "左翼・重装コホルス", archetypeID: "roman_legionary", soldiers: 450, trainingMonths: 20, skill: 0.84, position: Vec2(x: 1020, y: 560), facingRadians: 0),
                        SampleScenarios.makeUnit(name: "左翼・クレタ弓兵", archetypeID: "cretan_archers", soldiers: 250, trainingMonths: 14, skill: 0.78, position: Vec2(x: 880, y: 600), facingRadians: 0)
                    ]
                ),
                CommandGroupBuildSpec(
                    name: "中央第2軍団",
                    isDirectlyLedBySupreme: true, // 総司令官直轄（兼任）サンプル
                    leader: nil,
                    initialOrder: .holdLine(sectorID: "center"),
                    units: [
                        SampleScenarios.makeUnit(name: "中央・第1コホルス", archetypeID: "roman_legionary", soldiers: 500, trainingMonths: 18, skill: 0.82, position: Vec2(x: 1100, y: 900), facingRadians: 0),
                        SampleScenarios.makeUnit(name: "中央・長槍ファランクス", archetypeID: "phalanx_pikemen", soldiers: 400, trainingMonths: 16, skill: 0.80, position: Vec2(x: 1080, y: 1060), facingRadians: 0)
                    ]
                ),
                CommandGroupBuildSpec(
                    name: "右翼第3軍団",
                    isDirectlyLedBySupreme: false,
                    leader: CommanderSpec(name: "軍団長 ルキウス", rank: .groupLeader, commandSkill: 0.72, loyalty: 0.85, trainingMonthsWithSubordinates: 6, costPoints: 60),
                    initialOrder: .holdLine(sectorID: "right"),
                    units: [
                        SampleScenarios.makeUnit(name: "右翼・補助軽装兵", archetypeID: "auxiliary_light", soldiers: 450, trainingMonths: 4, skill: 0.68, ncoCount: 3, requiredNCOs: 5, position: Vec2(x: 1150, y: 1300), facingRadians: 0),
                        SampleScenarios.makeUnit(name: "右翼・ヌミディア軽騎兵", archetypeID: "numidian_light_cav", soldiers: 220, trainingMonths: 12, skill: 0.80, position: Vec2(x: 1000, y: 1460), facingRadians: 0)
                    ]
                )
            ],
            messengerCount: 5,
            doctrine: .doubleEnvelopment
        )

        let enemyPlan = ArmyBuildPlan(
            faction: .enemy,
            supremeCommander: CommanderSpec(name: "敵総司令官 ハンニバル級", rank: .supreme, commandSkill: 0.90, loyalty: 1.0, trainingMonthsWithSubordinates: 24, costPoints: 0),
            initialFormation: .kakuyoku,
            hqGuardUnit: SampleScenarios.makeUnit(
                name: "敵本陣親衛隊",
                archetypeID: "roman_legionary",
                soldiers: 320,
                trainingMonths: 24,
                skill: 0.90,
                ncoCount: 4,
                requiredNCOs: 4,
                position: Vec2(x: 2480, y: 780),
                facingRadians: .pi
            ),
            groups: [
                CommandGroupBuildSpec(
                    name: "敵北翼長槍軍団",
                    leader: CommanderSpec(name: "敵将 カルロ", rank: .groupLeader, commandSkill: 0.82, loyalty: 0.92, trainingMonthsWithSubordinates: 18),
                    initialOrder: .advance(sectorID: "left", stance: .advanceAttack, target: .nearestEnemy),
                    units: [
                        SampleScenarios.makeUnit(name: "敵北翼・長槍隊", archetypeID: "phalanx_pikemen", soldiers: 480, trainingMonths: 18, position: Vec2(x: 2000, y: 580), facingRadians: .pi),
                        SampleScenarios.makeUnit(name: "敵北翼・弓兵隊", archetypeID: "cretan_archers", soldiers: 260, trainingMonths: 14, position: Vec2(x: 2150, y: 600), facingRadians: .pi)
                    ]
                ),
                CommandGroupBuildSpec(
                    name: "敵中央主力軍団",
                    leader: CommanderSpec(name: "敵将 ハミルカル", rank: .groupLeader, commandSkill: 0.86, loyalty: 0.94, trainingMonthsWithSubordinates: 22),
                    initialOrder: .advance(sectorID: "center", stance: .advanceAttack, target: .nearestEnemy),
                    units: [
                        SampleScenarios.makeUnit(name: "敵中央・重装歩兵", archetypeID: "roman_legionary", soldiers: 540, trainingMonths: 20, position: Vec2(x: 1960, y: 920), facingRadians: .pi),
                        SampleScenarios.makeUnit(name: "敵中央・補助兵", archetypeID: "auxiliary_light", soldiers: 480, trainingMonths: 10, position: Vec2(x: 2020, y: 1090), facingRadians: .pi)
                    ]
                ),
                CommandGroupBuildSpec(
                    name: "敵迂回重騎兵団",
                    leader: CommanderSpec(name: "敵騎兵長 マゴ", rank: .groupLeader, commandSkill: 0.88, loyalty: 0.95, trainingMonthsWithSubordinates: 26),
                    initialOrder: .flank(side: .left, target: .exposedFlank),
                    units: [
                        SampleScenarios.makeUnit(name: "敵・森裏迂回重騎兵", archetypeID: "heavy_cavalry", soldiers: 260, trainingMonths: 24, skill: 0.88, position: Vec2(x: 2180, y: 1380), facingRadians: .pi),
                        SampleScenarios.makeUnit(name: "敵・遊撃軽騎兵", archetypeID: "numidian_light_cav", soldiers: 220, trainingMonths: 18, skill: 0.84, position: Vec2(x: 2240, y: 1520), facingRadians: .pi)
                    ]
                )
            ],
            messengerCount: 5,
            doctrine: .doubleEnvelopment
        )

        return ScenarioPackage(
            id: "pharsalus_roman_v1",
            title: "ファルサルス平原演習（古代ローマ期）",
            eraCatalog: catalog,
            mapData: map,
            weatherTimeline: [
                WeatherKeyframe(minuteFromMidnight: 540, kind: .clear, visibilityMeters: 1550, transmissionModifier: 1.0, rainIntensity: 0.0, mudSpeedPenalty: 0.0),
                WeatherKeyframe(minuteFromMidnight: 720, kind: .fog, visibilityMeters: 700, transmissionModifier: 0.85, rainIntensity: 0.05, mudSpeedPenalty: 0.05)
            ],
            budgetLimit: 8000,
            dayStartMinute: 540,
            sunsetMinute: 1020,
            victoryRules: VictoryRuleSet(armyBreakpointRatio: 0.45, sunsetRule: .casualtyRatioJudge, defenderFaction: .enemy),
            enemyPreset: enemyPlan,
            recommendedPlayerPreset: playerPlan,
            fatigueImpactScale: 0.15
        )
    }

    // MARK: - シナリオ2：戦国期（濃霧開戦 → 鉄砲斉射 → 豪雨＆外様裏切りリスク）

    static func sekigaharaStyleSengokuScenario() -> ScenarioPackage {
        let catalog = SampleScenarios.sengokuCatalog()
        let map = makeTacticalMap(
            originLat: 35.36,
            originLon: 136.46,
            westHillCenter: Vec2(x: 680, y: 880),
            eastHillCenter: Vec2(x: 2280, y: 980),
            forestCenter: Vec2(x: 1580, y: 1360),
            riverYStart: 360,
            riverYEnd: 460,
            hasFieldFortifications: true
        )

        let playerPlan = ArmyBuildPlan(
            faction: .player,
            supremeCommander: CommanderSpec(name: "総大将", rank: .supreme, commandSkill: 0.86, loyalty: 1.0, trainingMonthsWithSubordinates: 20, costPoints: 0),
            initialFormation: .gyorin,
            hqGuardUnit: SampleScenarios.makeUnit(
                name: "本陣馬廻り衆",
                archetypeID: "samurai_heavy",
                soldiers: 300,
                trainingMonths: 24,
                skill: 0.90,
                ncoCount: 4,
                requiredNCOs: 4,
                position: Vec2(x: 560, y: 900),
                facingRadians: 0
            ),
            groups: [
                CommandGroupBuildSpec(
                    name: "先鋒・鉄砲槍備",
                    isDirectlyLedBySupreme: false,
                    leader: CommanderSpec(name: "譜代大将", rank: .groupLeader, commandSkill: 0.85, loyalty: 0.95, trainingMonthsWithSubordinates: 20, costPoints: 80),
                    initialOrder: .advance(sectorID: "center", stance: .advanceAttack, target: .nearestEnemy),
                    units: [
                        SampleScenarios.makeUnit(name: "先鋒・鉄砲足軽隊", archetypeID: "ashigaru_teppo", soldiers: 340, trainingMonths: 18, position: Vec2(x: 1120, y: 780), facingRadians: 0),
                        SampleScenarios.makeUnit(name: "先鋒・長槍足軽隊", archetypeID: "ashigaru_spear", soldiers: 480, trainingMonths: 14, position: Vec2(x: 1040, y: 920), facingRadians: 0)
                    ]
                ),
                CommandGroupBuildSpec(
                    name: "中軍・旗本武者備",
                    isDirectlyLedBySupreme: true,
                    leader: nil,
                    initialOrder: .holdLine(sectorID: "center"),
                    units: [
                        SampleScenarios.makeUnit(name: "旗本・重装武者隊", archetypeID: "samurai_heavy", soldiers: 420, trainingMonths: 22, position: Vec2(x: 980, y: 1080), facingRadians: 0)
                    ]
                ),
                CommandGroupBuildSpec(
                    name: "右翼・外様同盟備（忠誠要注意）",
                    isDirectlyLedBySupreme: false,
                    leader: CommanderSpec(name: "外様大名（日和見）", rank: .groupLeader, commandSkill: 0.74, loyalty: 0.28, trainingMonthsWithSubordinates: 4, costPoints: 45),
                    initialOrder: .holdLine(sectorID: "right"),
                    units: [
                        SampleScenarios.makeUnit(name: "外様・長槍隊", archetypeID: "ashigaru_spear", soldiers: 520, trainingMonths: 6, loyalty: 0.35, ncoCount: 3, requiredNCOs: 5, position: Vec2(x: 1220, y: 1380), facingRadians: 0)
                    ]
                )
            ],
            messengerCount: 5,
            doctrine: .centerBreakthrough
        )

        let enemyPlan = ArmyBuildPlan(
            faction: .enemy,
            supremeCommander: CommanderSpec(name: "敵総大将", rank: .supreme, commandSkill: 0.86, loyalty: 1.0, trainingMonthsWithSubordinates: 20, costPoints: 0),
            initialFormation: .line,
            hqGuardUnit: SampleScenarios.makeUnit(
                name: "敵本陣馬廻り",
                archetypeID: "samurai_heavy",
                soldiers: 300,
                trainingMonths: 22,
                skill: 0.88,
                ncoCount: 4,
                requiredNCOs: 4,
                position: Vec2(x: 2450, y: 920),
                facingRadians: .pi
            ),
            groups: [
                CommandGroupBuildSpec(
                    name: "敵北翼備",
                    leader: CommanderSpec(name: "敵先鋒大将", rank: .groupLeader, commandSkill: 0.82, loyalty: 0.90, trainingMonthsWithSubordinates: 16),
                    initialOrder: .advance(sectorID: "center", stance: .advanceAttack, target: .nearestEnemy),
                    units: [
                        SampleScenarios.makeUnit(name: "敵・鉄砲足軽", archetypeID: "ashigaru_teppo", soldiers: 360, trainingMonths: 16, position: Vec2(x: 1960, y: 740), facingRadians: .pi),
                        SampleScenarios.makeUnit(name: "敵・長槍足軽", archetypeID: "ashigaru_spear", soldiers: 500, trainingMonths: 14, position: Vec2(x: 2020, y: 900), facingRadians: .pi)
                    ]
                ),
                CommandGroupBuildSpec(
                    name: "敵南翼武者備",
                    leader: CommanderSpec(name: "敵南翼大将", rank: .groupLeader, commandSkill: 0.84, loyalty: 0.92, trainingMonthsWithSubordinates: 18),
                    initialOrder: .advance(sectorID: "right", stance: .advanceAttack, target: .nearestEnemy),
                    units: [
                        SampleScenarios.makeUnit(name: "敵・重装武者隊", archetypeID: "samurai_heavy", soldiers: 460, trainingMonths: 18, position: Vec2(x: 2040, y: 1180), facingRadians: .pi),
                        SampleScenarios.makeUnit(name: "敵・南翼足軽隊", archetypeID: "ashigaru_spear", soldiers: 420, trainingMonths: 10, position: Vec2(x: 2060, y: 1340), facingRadians: .pi)
                    ]
                )
            ],
            messengerCount: 5,
            doctrine: .opportunisticCounter
        )

        return ScenarioPackage(
            id: "sekigahara_sengoku_v1",
            title: "関ヶ原・霧雨合戦演習（戦国期）",
            eraCatalog: catalog,
            mapData: map,
            weatherTimeline: [
                WeatherKeyframe(minuteFromMidnight: 540, kind: .fog, visibilityMeters: 420, transmissionModifier: 0.75, rainIntensity: 0.1, mudSpeedPenalty: 0.08),
                WeatherKeyframe(minuteFromMidnight: 580, kind: .clear, visibilityMeters: 1500, transmissionModifier: 1.0, rainIntensity: 0.0, mudSpeedPenalty: 0.05),
                WeatherKeyframe(minuteFromMidnight: 660, kind: .heavyRain, visibilityMeters: 620, transmissionModifier: 0.80, rainIntensity: 0.95, mudSpeedPenalty: 0.28)
            ],
            budgetLimit: 6800,
            dayStartMinute: 540,
            sunsetMinute: 1020,
            victoryRules: VictoryRuleSet(armyBreakpointRatio: 0.45, sunsetRule: .casualtyRatioJudge, defenderFaction: .enemy),
            enemyPreset: enemyPlan,
            recommendedPlayerPreset: playerPlan,
            fatigueImpactScale: 0.15
        )
    }

    // MARK: - 地形メッシュ生成（25m格子: 120x72 = 3000m x 1800m）

    private static func makeTacticalMap(
        originLat: Double,
        originLon: Double,
        westHillCenter: Vec2,
        eastHillCenter: Vec2,
        forestCenter: Vec2,
        riverYStart: Double,
        riverYEnd: Double,
        hasFieldFortifications: Bool
    ) -> BattlefieldMapData {
        let cols = 120
        let rows = 72
        let cellSize = 25.0
        var elevations = Array(repeating: Int16(10), count: cols * rows)
        var terrains = Array(repeating: TerrainCellType.plain, count: cols * rows)

        for r in 0..<rows {
            for c in 0..<cols {
                let p = Vec2(x: (Double(c) + 0.5) * cellSize, y: (Double(r) + 0.5) * cellSize)
                let idx = r * cols + c

                // 2つの丘陵（ガウス地形）
                let dWest = p.distance(to: westHillCenter)
                let hWest = 48.0 * exp(-(dWest * dWest) / (2.0 * 320.0 * 320.0))
                let dEast = p.distance(to: eastHillCenter)
                let hEast = 56.0 * exp(-(dEast * dEast) / (2.0 * 340.0 * 340.0))
                // 中央緩やかなうねり
                let ripple = 6.0 * sin(p.x / 420.0) * cos(p.y / 380.0)
                elevations[idx] = Int16(max(0, (12.0 + hWest + hEast + ripple).rounded()))

                // 森林エリア（視界遮蔽・騎兵減衰）
                let dfx = (p.x - forestCenter.x) / 340.0
                let dfy = (p.y - forestCenter.y) / 250.0
                if dfx * dfx + dfy * dfy < 1.0 {
                    terrains[idx] = .forest
                }

                // 北側を緩やかに蛇行する川（浅瀬あり）
                let t = p.x / (Double(cols) * cellSize)
                let riverY = riverYStart + (riverYEnd - riverYStart) * t + sin(t * .pi * 2.0) * 55.0
                if abs(p.y - riverY) < 30.0 {
                    // 中央付近は渡河できる浅瀬、端は深い川
                    let isFord = (p.x > 1150 && p.x < 1750)
                    terrains[idx] = isFord ? .shallowRiver : .deepRiver
                }

                // 川の南岸に一部湿地帯
                if p.x > 1350 && p.x < 1620 && p.y > riverY + 45 && p.y < riverY + 130 {
                    terrains[idx] = .marsh
                }

                // 野戦築城（中央防衛柵の例）
                if hasFieldFortifications && abs(p.x - 1380) < 18 && p.y > 820 && p.y < 1040 {
                    terrains[idx] = .fieldFortification
                }
            }
        }

        let sectors = [
            BattlefieldSector(id: "left", name: "北翼（川沿い）", center: Vec2(x: 1500, y: 560), radiusMeters: 340, role: .leftWing),
            BattlefieldSector(id: "center", name: "中央平地", center: Vec2(x: 1500, y: 920), radiusMeters: 360, role: .center),
            BattlefieldSector(id: "right", name: "南翼（森林側）", center: Vec2(x: 1500, y: 1340), radiusMeters: 360, role: .rightWing),
            BattlefieldSector(id: "highGround", name: "北東高台", center: eastHillCenter, radiusMeters: 300, role: .highGround)
        ]

        return BattlefieldMapData(
            originLat: originLat,
            originLon: originLon,
            cellSizeMeters: cellSize,
            columns: cols,
            rows: rows,
            elevationsMeters: elevations,
            terrainTypes: terrains,
            sectors: sectors
        )
    }
}
