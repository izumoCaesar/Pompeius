import Foundation

/// 戦闘（白兵・投射・向き/高低差補正・指揮官戦死・士気/潰走・敗走連鎖）の計算エンジン
public enum CombatResolver {
    public static let tickDurationSeconds: Double = 15.0

    /// 1 Tick分の白兵戦・投射戦・指揮官戦死・士気＆潰走を一括解決する
    public static func resolveCombatTick(
        units: inout [TacticalUnitState],
        map: BattlefieldMapData,
        weather: WeatherKeyframe,
        fatigueImpactScale: Double,
        tick: Int,
        minuteFromMidnight: Int,
        rng: inout SeededRNG,
        events: inout [BattleEventLog],
        hqVisibleUnitIDs: Set<UUID>
    ) {
        // 1. 白兵戦の拘束ペアと接触判定を更新
        let unitCount = units.count
        for i in 0..<unitCount {
            units[i].isEngaged = false
            units[i].engagedEnemyIDs.removeAll(keepingCapacity: true)
            if units[i].reloadCooldownTicks > 0 {
                units[i].reloadCooldownTicks -= 1
            }
        }

        // 各ユニットがこのTickに受ける蓄積ダメージ・士気打撃・最大脅威角
        var pendingLosses = Array(repeating: 0, count: unitCount)
        var pendingMoraleLoss = Array(repeating: 0.0, count: unitCount)
        var worstArc = Array(repeating: ContactArc.front, count: unitCount)
        var worstThreatAngle: [Double?] = Array(repeating: nil, count: unitCount)
        var incomingEnemySoldiers = Array(repeating: 0, count: unitCount)

        // 2. 白兵戦（近接交戦）の解決
        for i in 0..<unitCount {
            guard !units[i].isEliminated else { continue }
            for j in (i + 1)..<unitCount {
                guard !units[j].isEliminated else { continue }
                guard units[i].faction != units[j].faction else { continue }

                let dist = units[i].position.distance(to: units[j].position)
                let meleeReach = units[i].collisionRadiusMeters + units[j].collisionRadiusMeters + 12.0
                guard dist <= meleeReach else { continue }

                // 少なくとも片方が戦闘可能なら白兵接触
                if units[i].isCombatCapable && units[j].isCombatCapable {
                    units[i].isEngaged = true
                    units[j].isEngaged = true
                    units[i].engagedEnemyIDs.append(units[j].id)
                    units[j].engagedEnemyIDs.append(units[i].id)
                }

                incomingEnemySoldiers[i] += units[j].aliveSoldiers
                incomingEnemySoldiers[j] += units[i].aliveSoldiers

                // i -> j の打撃
                if units[i].isCombatCapable {
                    let resultIJ = computeMeleeStrike(
                        attacker: units[i],
                        defender: units[j],
                        map: map,
                        fatigueImpactScale: fatigueImpactScale,
                        rng: &rng
                    )
                    pendingLosses[j] += resultIJ.casualties
                    pendingMoraleLoss[j] += resultIJ.moraleShock
                    updateWorstThreat(
                        defenderIndex: j,
                        arc: resultIJ.arcOnDefender,
                        threatFrom: units[i].position,
                        defenderPos: units[j].position,
                        worstArc: &worstArc,
                        worstThreatAngle: &worstThreatAngle
                    )
                    logFlankOrRearIfNotable(
                        arc: resultIJ.arcOnDefender,
                        attacker: units[i],
                        defender: units[j],
                        tick: tick,
                        minute: minuteFromMidnight,
                        events: &events,
                        visibleIDs: hqVisibleUnitIDs
                    )
                }

                // j -> i の打撃
                if units[j].isCombatCapable {
                    let resultJI = computeMeleeStrike(
                        attacker: units[j],
                        defender: units[i],
                        map: map,
                        fatigueImpactScale: fatigueImpactScale,
                        rng: &rng
                    )
                    pendingLosses[i] += resultJI.casualties
                    pendingMoraleLoss[i] += resultJI.moraleShock
                    updateWorstThreat(
                        defenderIndex: i,
                        arc: resultJI.arcOnDefender,
                        threatFrom: units[j].position,
                        defenderPos: units[i].position,
                        worstArc: &worstArc,
                        worstThreatAngle: &worstThreatAngle
                    )
                    logFlankOrRearIfNotable(
                        arc: resultJI.arcOnDefender,
                        attacker: units[j],
                        defender: units[i],
                        tick: tick,
                        minute: minuteFromMidnight,
                        events: &events,
                        visibleIDs: hqVisibleUnitIDs
                    )
                }
            }
        }

        // 3. 投射戦（弓・強弩・鉄砲・投槍）の解決
        for i in 0..<unitCount {
            guard units[i].isCombatCapable,
                  !units[i].isEngaged,
                  let weapon = units[i].archetype.rangedWeapon,
                  units[i].remainingAmmo > 0,
                  units[i].reloadCooldownTicks == 0 else { continue }

            guard let targetIdx = selectRangedTarget(
                shooterIndex: i,
                weapon: weapon,
                units: units,
                map: map,
                weather: weather
            ) else { continue }

            let strike = computeRangedVolley(
                shooter: units[i],
                target: units[targetIdx],
                weapon: weapon,
                map: map,
                weather: weather,
                fatigueImpactScale: fatigueImpactScale,
                rng: &rng
            )

            // 弾薬消費・リロード設定
            let spent = min(units[i].remainingAmmo, max(1, units[i].aliveSoldiers))
            units[i].remainingAmmo -= spent
            units[i].reloadCooldownTicks = weapon.reloadTicks

            pendingLosses[targetIdx] += strike.casualties
            pendingMoraleLoss[targetIdx] += strike.moraleShock

            // 曲射で白兵交戦中の敵を撃った場合の軽微な誤射（フレンドリーファイア）
            if weapon.trajectory == .arc && units[targetIdx].isEngaged && strike.casualties > 0 {
                if let engagedAllyID = units[targetIdx].engagedEnemyIDs.first,
                   let allyIdx = units.firstIndex(where: { $0.id == engagedAllyID && $0.faction == units[i].faction }) {
                    let ffLosses = stochasticRound(Double(strike.casualties) * 0.12, rng: &rng)
                    pendingLosses[allyIdx] += ffLosses
                    pendingMoraleLoss[allyIdx] += Double(ffLosses) / Double(units[allyIdx].initialSoldiers) * 0.8
                }
            }
        }

        // 4. 損耗適用・指揮官戦死判定・士気/潰走/敗走連鎖の解決
        var newlyRoutedIndices: [Int] = []

        for i in 0..<unitCount {
            guard !units[i].isEliminated else { continue }
            let losses = min(units[i].aliveSoldiers, pendingLosses[i])
            let prevSoldiers = units[i].aliveSoldiers
            units[i].aliveSoldiers -= losses
            units[i].lastReceivedThreatArc = worstArc[i]

            // 突撃フラグは交戦後消費
            if units[i].isEngaged {
                units[i].isCharging = false
            }

            // 側面・背後からの奇襲に対する自律反応タイマー設定
            if let threatAngle = worstThreatAngle[i], worstArc[i] != .front {
                if units[i].autonomousThreatAngle == nil {
                    // 訓練度・発揮率が低いほど反応が遅れる（新兵: 4〜6 Tick = 60〜90秒, 古参: 1〜2 Tick = 15〜30秒）
                    let delaySeconds = 75.0 * max(0.2, 1.15 - units[i].commandEfficiency)
                    units[i].reactionDelayTicks = max(1, Int((delaySeconds / tickDurationSeconds).rounded()))
                }
                units[i].autonomousThreatAngle = threatAngle
            } else if !units[i].isEngaged {
                units[i].autonomousThreatAngle = nil
                units[i].reactionDelayTicks = 0
            }

            // 直近3分間（12 Tick）の急損耗ウィンドウ更新
            units[i].recentLossesWindow.append(losses)
            if units[i].recentLossesWindow.count > 12 {
                units[i].recentLossesWindow.removeFirst()
            }

            // 指揮官・下士官・総司令官の戦死判定
            if losses > 0 || (units[i].containsSupremeCommander && units[i].isEngaged) {
                resolveOfficerCasualties(
                    unit: &units[i],
                    losses: losses,
                    prevSoldiers: prevSoldiers,
                    arc: worstArc[i],
                    incomingEnemySoldiers: incomingEnemySoldiers[i],
                    tick: tick,
                    minute: minuteFromMidnight,
                    rng: &rng,
                    events: &events,
                    visibleIDs: hqVisibleUnitIDs
                )
            }

            // 士気変化の適用（現実的な会戦の粘り強さに調整）
            if losses > 0 || units[i].isEngaged {
                let casualtyMoraleDrop = (Double(losses) / Double(units[i].initialSoldiers))
                    * 1.05
                    * worstArc[i].moraleShockMultiplier
                    / units[i].archetype.baseMoraleResilience
                let sustainedFlankShock = (units[i].isEngaged && worstArc[i] == .flank) ? 0.016
                    : ((units[i].isEngaged && worstArc[i] == .rear) ? 0.030 : 0.0)
                units[i].morale = GeometryMath.clamp(
                    units[i].morale - casualtyMoraleDrop - pendingMoraleLoss[i] - sustainedFlankShock,
                    min: 0.0,
                    max: 1.0
                )
            } else if units[i].routingState != .routed {
                // 非交戦時の緩やかな士気回復
                let rallyBoost = units[i].assignment.stance == .holdGround ? 0.004 : 0.0025
                units[i].morale = GeometryMath.clamp(units[i].morale + rallyBoost, min: 0.0, max: 1.0)
            }

            // 潰走・動揺判定（本陣 isUnbreakable は絶対に潰走しない）
            if !units[i].isUnbreakable && !units[i].isEliminated {
                let prevState = units[i].routingState
                let recentLossSum = units[i].recentLossesWindow.reduce(0, +)
                let preWindowSoldiers = max(1, units[i].aliveSoldiers + recentLossSum)
                let recentLossRatio = Double(recentLossSum) / Double(preWindowSoldiers)

                if prevState != .routed {
                    let shockRoutTriggered = recentLossRatio >= 0.28
                        && !rng.chance(units[i].morale * CommanderSpec.trainingFactor(months: units[i].effectiveTrainingMonths))

                    if units[i].morale < 0.20 || shockRoutTriggered {
                        units[i].routingState = .routed
                        units[i].isEngaged = false
                        newlyRoutedIndices.append(i)
                        events.append(BattleEventLog(
                            tick: tick,
                            minuteFromMidnight: minuteFromMidnight,
                            kind: .unitRouted,
                            faction: units[i].faction,
                            primaryUnitID: units[i].id,
                            visibleToPlayerAtTime: hqVisibleUnitIDs.contains(units[i].id),
                            summary: "\(units[i].name) が潰走！（残兵 \(units[i].aliveSoldiers) / 士気 \(Int(units[i].morale * 100))%）",
                            metrics: ["aliveSoldiers": Double(units[i].aliveSoldiers), "morale": units[i].morale]
                        ))
                    } else if units[i].morale < 0.40 && prevState == .normal {
                        units[i].routingState = .shaken
                        events.append(BattleEventLog(
                            tick: tick,
                            minuteFromMidnight: minuteFromMidnight,
                            kind: .unitShaken,
                            faction: units[i].faction,
                            primaryUnitID: units[i].id,
                            visibleToPlayerAtTime: hqVisibleUnitIDs.contains(units[i].id),
                            summary: "\(units[i].name) が動揺状態に陥った。",
                            metrics: ["morale": units[i].morale]
                        ))
                    } else if units[i].morale >= 0.50 && prevState == .shaken {
                        units[i].routingState = .normal
                    }
                }
            }
        }

        // 5. 敗走連鎖（Routing Contagion）：味方の潰走を目撃した近隣の未熟部隊が士気低下
        for routedIdx in newlyRoutedIndices {
            let routedUnit = units[routedIdx]
            for otherIdx in 0..<unitCount where otherIdx != routedIdx {
                guard units[otherIdx].faction == routedUnit.faction,
                      units[otherIdx].isCombatCapable,
                      !units[otherIdx].isUnbreakable else { continue }
                let dist = units[otherIdx].position.distance(to: routedUnit.position)
                guard dist <= 170.0 else { continue }

                let trainFactor = CommanderSpec.trainingFactor(months: units[otherIdx].effectiveTrainingMonths)
                let contagionDrop = 0.14 * max(0.2, 1.2 - trainFactor) * (1.0 - dist / 220.0)
                units[otherIdx].morale = max(0.0, units[otherIdx].morale - contagionDrop)

                if units[otherIdx].morale < 0.20 {
                    units[otherIdx].routingState = .routed
                    events.append(BattleEventLog(
                        tick: tick,
                        minuteFromMidnight: minuteFromMidnight,
                        kind: .routingContagion,
                        faction: units[otherIdx].faction,
                        primaryUnitID: units[otherIdx].id,
                        secondaryUnitID: routedUnit.id,
                        visibleToPlayerAtTime: hqVisibleUnitIDs.contains(units[otherIdx].id),
                        summary: "\(routedUnit.name) の敗走が波及し、\(units[otherIdx].name) も連鎖潰走！",
                        metrics: ["distanceMeters": dist]
                    ))
                }
            }
        }
    }

    // MARK: - Melee Calculation (正面50:50 / 側面25:75 / 背後14:86 の中核数式)

    private struct StrikeResult {
        let casualties: Int
        let moraleShock: Double
        let arcOnDefender: ContactArc
    }

    private static func computeMeleeStrike(
        attacker: TacticalUnitState,
        defender: TacticalUnitState,
        map: BattlefieldMapData,
        fatigueImpactScale: Double,
        rng: inout SeededRNG
    ) -> StrikeResult {
        // 防御側から見た攻撃側の方向（正面/側面/背後）
        let arcOnDefender = GeometryMath.contactArc(
            defenderPosition: defender.position,
            defenderFacingRadians: defender.facingRadians,
            attackerPosition: attacker.position
        )
        // 攻撃側から見た防御側の方向（攻撃側自身が側面・背後を向いている場合は攻撃出力が激減）
        let arcOnAttacker = GeometryMath.contactArc(
            defenderPosition: attacker.position,
            defenderFacingRadians: attacker.facingRadians,
            attackerPosition: defender.position
        )

        // 基礎兵力スケール（正面幅の制約による緩やかな準線形スケール）
        let attackerScale = pow(Double(attacker.aliveSoldiers), 0.75)
        let fatigueFactor = max(0.55, 1.0 - attacker.fatigue * fatigueImpactScale)

        // 角度による倍率：
        // 正面 vs 正面: attacker側 1.00 * 1.00 = 1.00 / defender側 1.00 * 1.00 = 1.00 -> 50 : 50
        // 正面 vs 側面: attacker側 1.00 * 1.35 = 1.35 / defender側 0.45 * 1.00 = 0.45 -> 75 : 25
        // 正面 vs 背後: attacker側 1.00 * 1.60 = 1.60 / defender側 0.25 * 1.00 = 0.25 -> 86.5 : 13.5
        let outgoingFacingEff = arcOnAttacker.defenderMultiplier
        let incomingExposureMult = arcOnDefender.attackerMultiplier

        // 計画後退（withdraw）中は側面・背後の露出ペナルティを部分緩和
        let effectiveExposure: Double
        if defender.routingState == .routed {
            effectiveExposure = 1.95  // 潰走中の追撃は一方的損耗
        } else if defender.assignment.stance == .withdraw && arcOnDefender != .front {
            effectiveExposure = 1.0 + (incomingExposureMult - 1.0) * 0.5
        } else {
            effectiveExposure = incomingExposureMult
        }

        // 高低差補正（標高差40mで最大 ±25%）
        let elevDiff = map.elevation(at: attacker.position) - map.elevation(at: defender.position)
        let elevationMod = GeometryMath.clamp(1.0 + (elevDiff / 40.0) * 0.25, min: 0.75, max: 1.25)

        // 地形防御補正（野戦柵・森・浅瀬等）
        let defenderTerrain = map.terrain(at: defender.position)
        let terrainDefense = defenderTerrain.defenseBonusMultiplier

        // 悪路での騎兵・重装ペナルティ
        let attackerTerrain = map.terrain(at: attacker.position)
        let roughMod: Double
        if attacker.archetype.category.isCavalry {
            roughMod = attackerTerrain.cavalryExtraPenalty
        } else {
            let baseRough = attackerTerrain.infantrySpeedMultiplier
            roughMod = 1.0 - (1.0 - min(1.0, baseRough)) * (1.0 - attacker.archetype.roughTerrainResistance)
        }

        // 対騎兵（長槍）＆突撃ボーナス
        var antiCavMod = 1.0
        var chargeMod = 1.0
        if defender.archetype.category.isCavalry && attacker.archetype.antiCavalryMultiplier > 1.0 && arcOnAttacker == .front {
            antiCavMod = attacker.archetype.antiCavalryMultiplier
        }
        if attacker.isCharging && arcOnAttacker == .front {
            let negatedByPikes = defender.archetype.antiCavalryMultiplier > 1.3 && arcOnDefender == .front
            if !negatedByPikes {
                chargeMod = 1.0 + attacker.archetype.chargeBonus
            }
        }

        // 攻撃力 vs 防御力比
        let attackPower = attacker.archetype.meleeAttack * attacker.commandEfficiency * fatigueFactor * roughMod * antiCavMod * chargeMod
        let defenseValue = max(12.0, defender.archetype.meleeDefense * terrainDefense * (defender.routingState == .routed ? 0.55 : 1.0))

        // 15秒Tickあたりの基準係数（500 vs 500の正面戦が15〜30分かけてジリジリ削り合う会戦ペース）
        let baseRate = 0.017
        let variance = rng.nextDouble(in: 0.85...1.15)
        let expected = baseRate * attackerScale * (attackPower / defenseValue) * outgoingFacingEff * effectiveExposure * elevationMod * variance

        let casualties = stochasticRound(expected, rng: &rng)
        let extraShock = (chargeMod > 1.15 ? 0.024 : 0.0)
        return StrikeResult(casualties: casualties, moraleShock: extraShock, arcOnDefender: arcOnDefender)
    }

    // MARK: - Ranged Calculation (弓・強弩・鉄砲・投槍 ＆ 直射/曲射 ＆ 天候)

    private static func selectRangedTarget(
        shooterIndex: Int,
        weapon: RangedWeaponSpec,
        units: [TacticalUnitState],
        map: BattlefieldMapData,
        weather: WeatherKeyframe
    ) -> Int? {
        let shooter = units[shooterIndex]
        let effectiveMaxRange = min(weapon.maxRangeMeters, weather.visibilityMeters)

        var bestIndex: Int?
        var bestScore = -Double.infinity

        for j in 0..<units.count {
            let target = units[j]
            guard target.faction != shooter.faction, !target.isEliminated else { continue }
            let dist = shooter.position.distance(to: target.position)
            guard dist >= weapon.minRangeMeters && dist <= effectiveMaxRange else { continue }

            // 射界は概ね正面±75°以内
            let toTarget = (target.position - shooter.position).normalized
            let cosAngle = Vec2.fromAngle(shooter.facingRadians).dot(toTarget)
            guard cosAngle >= 0.25 else { continue }

            // 視線チェック
            guard map.hasLineOfSight(from: shooter.position, to: target.position, maxVisibilityMeters: weather.visibilityMeters) else {
                continue
            }

            // 直射武器（鉄砲・強弩・投槍）は射線上に味方がいると発射不可
            if weapon.trajectory == .direct {
                let blockedByAlly = units.enumerated().contains { idx, ally in
                    guard idx != shooterIndex, ally.faction == shooter.faction, !ally.isEliminated else { return false }
                    let d = GeometryMath.distancePointToSegment(point: ally.position, segA: shooter.position, segB: target.position)
                    return d < ally.collisionRadiusMeters * 0.78
                }
                if blockedByAlly { continue }
            }

            var score = 1000.0 - dist
            if shooter.assignment.targetRule == .rangedPriority && target.archetype.category == .ranged {
                score += 400.0
            } else if shooter.assignment.targetRule == .enemyHQ && target.containsSupremeCommander {
                score += 600.0
            }
            if target.routingState == .routed {
                score -= 250.0
            }

            if score > bestScore {
                bestScore = score
                bestIndex = j
            }
        }
        return bestIndex
    }

    private static func computeRangedVolley(
        shooter: TacticalUnitState,
        target: TacticalUnitState,
        weapon: RangedWeaponSpec,
        map: BattlefieldMapData,
        weather: WeatherKeyframe,
        fatigueImpactScale: Double,
        rng: inout SeededRNG
    ) -> (casualties: Int, moraleShock: Double) {
        let shooterScale = pow(Double(shooter.aliveSoldiers), 0.72)
        let rainFactor = max(0.08, 1.0 - weapon.rainPenalty * weather.rainIntensity)
        let fatigueFactor = max(0.65, 1.0 - shooter.fatigue * fatigueImpactScale)

        let elevDiff = map.elevation(at: shooter.position) - map.elevation(at: target.position)
        let elevationMod = GeometryMath.clamp(1.0 + (elevDiff / 45.0) * 0.20, min: 0.80, max: 1.25)

        let arcOnTarget = GeometryMath.contactArc(
            defenderPosition: target.position,
            defenderFacingRadians: target.facingRadians,
            attackerPosition: shooter.position
        )
        let angleMod = arcOnTarget == .front ? 1.0 : (arcOnTarget == .flank ? 1.25 : 1.40)

        let cover = map.terrain(at: target.position).defenseBonusMultiplier
        // 貫通力が高い武器（鉄砲・強弩）は敵の防御力を大きく無視
        let effectiveArmor = max(10.0, target.archetype.meleeDefense * (1.0 - weapon.armorPiercing * 0.65) * cover)
        let engagedPenalty = (weapon.trajectory == .arc && target.isEngaged) ? 0.65 : 1.0

        let variance = rng.nextDouble(in: 0.82...1.18)
        let expected = 0.028 * shooterScale * (weapon.firepower * shooter.commandEfficiency * rainFactor * fatigueFactor / effectiveArmor)
            * elevationMod * angleMod * engagedPenalty * variance

        let casualties = stochasticRound(expected, rng: &rng)
        let shock = weapon.moraleShock * rainFactor * (casualties > 0 ? 1.0 : 0.25) / target.archetype.baseMoraleResilience
        return (casualties, shock)
    }

    // MARK: - Officer / NCO / Supreme Commander Casualty Rolls

    private static func resolveOfficerCasualties(
        unit: inout TacticalUnitState,
        losses: Int,
        prevSoldiers: Int,
        arc: ContactArc,
        incomingEnemySoldiers: Int,
        tick: Int,
        minute: Int,
        rng: inout SeededRNG,
        events: inout [BattleEventLog],
        visibleIDs: Set<UUID>
    ) {
        let lossFraction = Double(losses) / Double(max(1, prevSoldiers))
        let riskMult = arc.officerCasualtyRiskMultiplier

        // 下士官（百人隊長クラス）の戦死判定
        for idx in unit.subOfficers.indices where unit.subOfficers[idx].isAlive {
            let pKill = min(0.35, lossFraction * 1.35 * riskMult)
            if rng.chance(pKill) {
                unit.subOfficers[idx].isAlive = false
                unit.morale = max(0.0, unit.morale - 0.05)
                events.append(BattleEventLog(
                    tick: tick,
                    minuteFromMidnight: minute,
                    kind: .ncoKilled,
                    faction: unit.faction,
                    primaryUnitID: unit.id,
                    visibleToPlayerAtTime: false, // 下士官の戦死は遠望では分からず伝令・感想戦で判明
                    summary: "\(unit.name) の \(unit.subOfficers[idx].spec.name) が戦死（残存下士官 \(unit.aliveSubOfficerCount)/\(unit.requiredSubOfficerCount)）",
                    metrics: ["commandEfficiency": unit.commandEfficiency]
                ))
            }
        }

        // 士官（コマ指揮官）の戦死判定
        if unit.officer.isAlive {
            let pOfficerKill = min(0.25, lossFraction * 0.75 * riskMult)
            if rng.chance(pOfficerKill) {
                unit.officer.isAlive = false
                unit.morale = max(0.0, unit.morale - 0.16)
                events.append(BattleEventLog(
                    tick: tick,
                    minuteFromMidnight: minute,
                    kind: .officerKilled,
                    faction: unit.faction,
                    primaryUnitID: unit.id,
                    visibleToPlayerAtTime: false,
                    summary: "\(unit.name) の指揮官 \(unit.officer.spec.name) が戦死！命令発揮率が \(Int(unit.commandEfficiency * 100))% へ低下。",
                    metrics: ["commandEfficiency": unit.commandEfficiency]
                ))
            }
        }

        // 総司令官の戦死判定（本陣ユニット交戦時：兵数劣勢が大きいほど戦死確率が急上昇）
        if unit.containsSupremeCommander {
            if unit.aliveSoldiers <= 0 {
                events.append(BattleEventLog(
                    tick: tick,
                    minuteFromMidnight: minute,
                    kind: .supremeCommanderKilled,
                    faction: unit.faction,
                    primaryUnitID: unit.id,
                    visibleToPlayerAtTime: true,
                    summary: "\(unit.name) が全滅し、総司令官が討ち取られた！",
                    metrics: ["incomingEnemySoldiers": Double(incomingEnemySoldiers)]
                ))
            } else if unit.isEngaged || losses > 0 {
                let disadvantageRatio = Double(max(1, incomingEnemySoldiers)) / Double(max(1, unit.aliveSoldiers))
                // 兵数優位なら極めて低い確率、攻撃側が上回ると急上昇
                let baseRisk = disadvantageRatio > 1.0
                    ? 0.006 * pow(disadvantageRatio, 1.65) * riskMult
                    : 0.0012 * disadvantageRatio * riskMult
                let pSupremeKill = GeometryMath.clamp(baseRisk + lossFraction * 0.40, min: 0.0, max: 0.35)
                if rng.chance(pSupremeKill) {
                    events.append(BattleEventLog(
                        tick: tick,
                        minuteFromMidnight: minute,
                        kind: .supremeCommanderKilled,
                        faction: unit.faction,
                        primaryUnitID: unit.id,
                        visibleToPlayerAtTime: true,
                        summary: "本陣乱戦の中、総司令官が戦死！（本陣残兵 \(unit.aliveSoldiers) vs 敵攻勢 \(incomingEnemySoldiers)）",
                        metrics: ["disadvantageRatio": disadvantageRatio]
                    ))
                }
            }
        }
    }

    // MARK: - Helpers

    private static func updateWorstThreat(
        defenderIndex: Int,
        arc: ContactArc,
        threatFrom: Vec2,
        defenderPos: Vec2,
        worstArc: inout [ContactArc],
        worstThreatAngle: inout [Double?]
    ) {
        let rank: (ContactArc) -> Int = { $0 == .front ? 0 : ($0 == .flank ? 1 : 2) }
        if rank(arc) > rank(worstArc[defenderIndex]) {
            worstArc[defenderIndex] = arc
            worstThreatAngle[defenderIndex] = (threatFrom - defenderPos).angleRadians
        }
    }

    private static func logFlankOrRearIfNotable(
        arc: ContactArc,
        attacker: TacticalUnitState,
        defender: TacticalUnitState,
        tick: Int,
        minute: Int,
        events: inout [BattleEventLog],
        visibleIDs: Set<UUID>
    ) {
        guard arc != .front else { return }
        // 毎Tickのログスパムを防ぐため、同一防御側への直近記録が8Tick以内でなければ記録
        let kind: BattleEventKind = arc == .flank ? .flankAttack : .rearAttack
        let recentlyLogged = events.reversed().prefix(12).contains {
            $0.kind == kind && $0.primaryUnitID == defender.id && (tick - $0.tick) < 8
        }
        guard !recentlyLogged else { return }

        let label = arc == .flank ? "側面" : "背後"
        events.append(BattleEventLog(
            tick: tick,
            minuteFromMidnight: minute,
            kind: kind,
            faction: attacker.faction,
            primaryUnitID: defender.id,
            secondaryUnitID: attacker.id,
            visibleToPlayerAtTime: visibleIDs.contains(defender.id),
            summary: "\(attacker.name) が \(defender.name) の\(label)を突いた！",
            metrics: ["attackerEfficiency": attacker.commandEfficiency, "defenderEfficiency": defender.commandEfficiency]
        ))
    }

    public static func stochasticRound(_ value: Double, rng: inout SeededRNG) -> Int {
        guard value > 0 else { return 0 }
        let floorVal = floor(value)
        let frac = value - floorVal
        return Int(floorVal) + (rng.chance(frac) ? 1 : 0)
    }
}
