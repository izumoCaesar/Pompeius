import Foundation

/// 古代ローマ時代・戦国時代などの標準カタログと検証用ビルダー
public enum SampleScenarios {
    /// 6基本兵種をすべて網羅した古代ローマ時代カタログ
    public static func romanCatalog() -> EraRosterCatalog {
        let pilum = RangedWeaponSpec(
            name: "ピルム（投槍）",
            trajectory: .direct,
            maxRangeMeters: 35,
            minRangeMeters: 12,
            initialAmmoPerSoldier: 2,
            reloadTicks: 2,
            firepower: 28,
            armorPiercing: 0.45,
            moraleShock: 0.03,
            rainPenalty: 0.0
        )
        let bow = RangedWeaponSpec(
            name: "複合弓",
            trajectory: .arc,
            maxRangeMeters: 180,
            minRangeMeters: 25,
            initialAmmoPerSoldier: 24,
            reloadTicks: 2,
            firepower: 19,
            armorPiercing: 0.20,
            moraleShock: 0.015,
            rainPenalty: 0.35
        )
        return EraRosterCatalog(
            id: "era_roman_republic",
            eraName: "古代地中海・共和政ローマ期",
            rankLabels: .roman,
            battleSignal: .tuba,
            archetypes: [
                UnitArchetype(
                    id: "roman_legionary",
                    displayName: "ローマ重装軍団兵",
                    category: .heavyInfantry,
                    costPerSoldier: 2.2,
                    moveSpeedMps: 1.35,
                    baseTurnRateRadPerMin: 1.4,
                    meleeAttack: 42,
                    meleeDefense: 44,
                    chargeBonus: 0.15,
                    antiCavalryMultiplier: 1.15,
                    roughTerrainResistance: 0.55,
                    baseMoraleResilience: 1.25,
                    rangedWeapon: pilum
                ),
                UnitArchetype(
                    id: "auxiliary_light",
                    displayName: "補助軽装歩兵（雑兵）",
                    category: .lightInfantry,
                    costPerSoldier: 0.9,
                    moveSpeedMps: 1.65,
                    baseTurnRateRadPerMin: 2.1,
                    meleeAttack: 24,
                    meleeDefense: 22,
                    chargeBonus: 0.05,
                    antiCavalryMultiplier: 1.0,
                    roughTerrainResistance: 0.85,
                    baseMoraleResilience: 0.78
                ),
                UnitArchetype(
                    id: "phalanx_pikemen",
                    displayName: "長槍ファランクス",
                    category: .pikemen,
                    costPerSoldier: 1.8,
                    moveSpeedMps: 1.10,
                    baseTurnRateRadPerMin: 0.45, // 回頭が極めて遅い
                    meleeAttack: 36,
                    meleeDefense: 46,
                    chargeBonus: 0.05,
                    antiCavalryMultiplier: 2.35, // 正面の騎兵突撃に絶大な威力
                    roughTerrainResistance: 0.25,
                    baseMoraleResilience: 1.05
                ),
                UnitArchetype(
                    id: "cretan_archers",
                    displayName: "クレタ弓兵隊",
                    category: .ranged,
                    costPerSoldier: 1.5,
                    moveSpeedMps: 1.60,
                    baseTurnRateRadPerMin: 2.2,
                    meleeAttack: 14,
                    meleeDefense: 14,
                    chargeBonus: 0.0,
                    antiCavalryMultiplier: 1.0,
                    roughTerrainResistance: 0.80,
                    baseMoraleResilience: 0.82,
                    rangedWeapon: bow
                ),
                UnitArchetype(
                    id: "numidian_light_cav",
                    displayName: "ヌミディア軽騎兵",
                    category: .lightCavalry,
                    costPerSoldier: 2.6,
                    moveSpeedMps: 4.80,
                    baseTurnRateRadPerMin: 2.8,
                    meleeAttack: 30,
                    meleeDefense: 24,
                    chargeBonus: 0.45,
                    antiCavalryMultiplier: 1.0,
                    roughTerrainResistance: 0.40,
                    baseMoraleResilience: 0.92
                ),
                UnitArchetype(
                    id: "heavy_cavalry",
                    displayName: "重装騎兵（ヘタイロイ級）",
                    category: .heavyCavalry,
                    costPerSoldier: 4.0,
                    moveSpeedMps: 4.10,
                    baseTurnRateRadPerMin: 1.9,
                    meleeAttack: 48,
                    meleeDefense: 38,
                    chargeBonus: 0.90,
                    antiCavalryMultiplier: 1.0,
                    roughTerrainResistance: 0.20,
                    baseMoraleResilience: 1.15
                )
            ]
        )
    }

    /// 鉄砲（直射・雨で大幅減衰）を含む戦国時代カタログ（同一エンジン実証用）
    public static func sengokuCatalog() -> EraRosterCatalog {
        let teppo = RangedWeaponSpec(
            name: "火縄銃（鉄砲）",
            trajectory: .direct,
            maxRangeMeters: 130,
            minRangeMeters: 15,
            initialAmmoPerSoldier: 14,
            reloadTicks: 3,
            firepower: 38,
            armorPiercing: 0.80,
            moraleShock: 0.06,
            rainPenalty: 0.82 // 雨天で劇的に威力・発射率低下
        )
        return EraRosterCatalog(
            id: "era_sengoku",
            eraName: "日本戦国時代（関ヶ原期）",
            rankLabels: .sengoku,
            battleSignal: .horagai,
            archetypes: [
                UnitArchetype(
                    id: "samurai_heavy",
                    displayName: "重装武者隊",
                    category: .heavyInfantry,
                    costPerSoldier: 2.5,
                    moveSpeedMps: 1.35,
                    baseTurnRateRadPerMin: 1.5,
                    meleeAttack: 44,
                    meleeDefense: 42,
                    chargeBonus: 0.20,
                    antiCavalryMultiplier: 1.1,
                    roughTerrainResistance: 0.65,
                    baseMoraleResilience: 1.25
                ),
                UnitArchetype(
                    id: "ashigaru_spear",
                    displayName: "長槍足軽隊",
                    category: .pikemen,
                    costPerSoldier: 1.1,
                    moveSpeedMps: 1.40,
                    baseTurnRateRadPerMin: 0.70,
                    meleeAttack: 28,
                    meleeDefense: 32,
                    chargeBonus: 0.05,
                    antiCavalryMultiplier: 2.10,
                    roughTerrainResistance: 0.60,
                    baseMoraleResilience: 0.85
                ),
                UnitArchetype(
                    id: "ashigaru_teppo",
                    displayName: "鉄砲足軽隊",
                    category: .ranged,
                    costPerSoldier: 1.9,
                    moveSpeedMps: 1.45,
                    baseTurnRateRadPerMin: 1.8,
                    meleeAttack: 14,
                    meleeDefense: 16,
                    chargeBonus: 0.0,
                    antiCavalryMultiplier: 1.0,
                    roughTerrainResistance: 0.70,
                    baseMoraleResilience: 0.85,
                    rangedWeapon: teppo
                )
            ]
        )
    }

    /// 簡易ユニットビルド生成ヘルパー
    public static func makeUnit(
        name: String,
        archetypeID: String,
        soldiers: Int,
        trainingMonths: Int,
        skill: Double = 0.80,
        loyalty: Double = 0.90,
        ncoCount: Int = 5,
        requiredNCOs: Int = 5,
        position: Vec2,
        facingRadians: Double
    ) -> UnitBuildSpec {
        let officer = CommanderSpec(
            name: "\(name)・士官",
            rank: .officer,
            commandSkill: skill,
            loyalty: loyalty,
            trainingMonthsWithSubordinates: trainingMonths,
            costPoints: 40
        )
        let ncos = (0..<ncoCount).map { idx in
            CommanderSpec(
                name: "\(name)・下士官\(idx + 1)",
                rank: .nco,
                commandSkill: skill,
                loyalty: loyalty,
                trainingMonthsWithSubordinates: trainingMonths,
                costPoints: 15
            )
        }
        return UnitBuildSpec(
            name: name,
            archetypeID: archetypeID,
            initialSoldiers: soldiers,
            officer: officer,
            subOfficers: ncos,
            requiredSubOfficerCount: requiredNCOs,
            initialPosition: position,
            initialFacingRadians: facingRadians
        )
    }
}
