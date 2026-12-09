import Foundation

/// 4階層の命令伝達・使番移動・裏切り判定・および敵味方共通の軍団長/総司令官ルールベースAI
public enum CommandAndAI {
    public static let messengerSpeedMps: Double = 7.5  // 騎馬伝令：約27km/h (112.5m / 15秒Tick)

    /// 総司令官が直轄（兼任）している戦術集団が多すぎる場合の指揮負担ペナルティ
    public static func directCommandOverloadFactor(groups: [CommandGroupRuntimeState], faction: Faction) -> Double {
        let directCount = groups.filter { $0.faction == faction && $0.isDirectlyLedBySupreme }.count
        if directCount <= 1 { return 1.0 }
        return max(0.55, 1.0 - 0.12 * Double(directCount - 1))
    }

    /// 1つの軍団に部隊を統合しすぎた場合（4部隊以上）の統制スパン負担ペナルティ
    public static func groupSpanOverloadFactor(unitCount: Int) -> Double {
        if unitCount <= 3 { return 1.0 }
        return max(0.70, 1.0 - 0.10 * Double(unitCount - 3))
    }

    // MARK: - 1. 伝令（使番）の移動・到着・確率伝達・裏切り判定

    public static func updateMessengersAndPendingOrders(
        messengers: inout [MessengerInFlight],
        groups: inout [CommandGroupRuntimeState],
        units: inout [TacticalUnitState],
        intelligenceCache: inout [Faction: [UUID: IntelligenceSnapshot]],
        availableMessengers: inout [Faction: Int],
        map: BattlefieldMapData,
        weather: WeatherKeyframe,
        tick: Int,
        minuteFromMidnight: Int,
        tickDurationSeconds: Double,
        rng: inout SeededRNG,
        events: inout [BattleEventLog],
        hqVisibleUnitIDs: Set<UUID>
    ) {
        // 遅延中（orderDelayed）だった保留命令のカウントダウン適用
        for gIdx in groups.indices where groups[gIdx].pendingOrder != nil {
            groups[gIdx].pendingOrderDelayTicks -= 1
            if groups[gIdx].pendingOrderDelayTicks <= 0, let delayed = groups[gIdx].pendingOrder {
                groups[gIdx].currentOrder = delayed
                groups[gIdx].pendingOrder = nil
                groups[gIdx].lastOrderReceivedTick = tick
                events.append(BattleEventLog(
                    tick: tick,
                    minuteFromMidnight: minuteFromMidnight,
                    kind: .orderExecuted,
                    faction: groups[gIdx].faction,
                    visibleToPlayerAtTime: groups[gIdx].faction == .player,
                    summary: "\(groups[gIdx].name) へ遅延していた命令がようやく徹底された。"
                ))
            }
        }

        // 飛行中（移動中）の使番を更新
        var completedIndices: [Int] = []
        for mIdx in messengers.indices {
            let faction = messengers[mIdx].faction
            let hqPos = units.first(where: { $0.faction == faction && $0.containsSupremeCommander })?.position
                ?? Vec2(x: map.widthMeters * 0.5, y: map.heightMeters * 0.5)

            // 宛先座標を最新化
            if messengers[mIdx].isReturning {
                messengers[mIdx].targetPosition = hqPos
            } else {
                switch messengers[mIdx].mission {
                case .deliverOrder(let groupID, _), .reconGroup(let groupID):
                    if let center = groupCenterPosition(groupID: groupID, units: units) {
                        messengers[mIdx].targetPosition = center
                    }
                case .reconSector(let sectorID):
                    if let sector = map.sectors.first(where: { $0.id == sectorID }) {
                        messengers[mIdx].targetPosition = sector.center
                    }
                }
            }

            let speed = messengerSpeedMps * max(0.55, 1.0 - weather.mudSpeedPenalty) * map.terrain(at: messengers[mIdx].position).infantrySpeedMultiplier
            let step = max(25.0, speed * tickDurationSeconds)
            let delta = messengers[mIdx].targetPosition - messengers[mIdx].position
            let dist = delta.length

            if dist <= step {
                messengers[mIdx].position = messengers[mIdx].targetPosition
            } else {
                messengers[mIdx].position = map.clampPosition(messengers[mIdx].position + delta.normalized * step)
            }

            // 敵部隊の間近を通過した場合は伝令討ち取りリスク
            let nearHostile = units.contains { u in
                u.faction != faction && u.isCombatCapable && u.position.distance(to: messengers[mIdx].position) < 55.0
            }
            if nearHostile && rng.chance(0.18) {
                completedIndices.append(mIdx)
                events.append(BattleEventLog(
                    tick: tick,
                    minuteFromMidnight: minuteFromMidnight,
                    kind: .messengerIntercepted,
                    faction: faction,
                    visibleToPlayerAtTime: false,
                    summary: "使番（伝令）が敵部隊に捕捉され討たれた！"
                ))
                continue
            }

            // 目的地到達チェック
            if messengers[mIdx].position.distance(to: messengers[mIdx].targetPosition) <= 15.0 {
                if messengers[mIdx].isReturning {
                    // 本陣帰還：最新報告を反映し使番を待機枠へ戻す
                    if let report = messengers[mIdx].carriedReport {
                        intelligenceCache[faction, default: [:]][report.unitID] = report
                        events.append(BattleEventLog(
                            tick: tick,
                            minuteFromMidnight: minuteFromMidnight,
                            kind: .reconReported,
                            faction: faction,
                            primaryUnitID: report.unitID,
                            visibleToPlayerAtTime: faction == .player,
                            summary: "使番が本陣へ帰還し、現地の正確な戦況を報告した（残兵 \(report.reportedSoldiers) 名）。"
                        ))
                    }
                    availableMessengers[faction, default: 0] += 1
                    completedIndices.append(mIdx)
                } else {
                    // 往路到着処理
                    switch messengers[mIdx].mission {
                    case .deliverOrder(let groupID, let order):
                        if let gIdx = groups.firstIndex(where: { $0.id == groupID && $0.faction == faction }) {
                            deliverOrderToGroup(
                                group: &groups[gIdx],
                                order: order,
                                allGroups: groups,
                                units: &units,
                                weather: weather,
                                tick: tick,
                                minute: minuteFromMidnight,
                                rng: &rng,
                                events: &events
                            )
                        }
                        // 命令伝達後、現地の最新状況を持ち帰るため帰還
                        if let sampleUnit = units.first(where: { $0.groupID == groupID && !$0.isEliminated }) {
                            messengers[mIdx].carriedReport = makeSnapshot(unit: sampleUnit, tick: tick, minute: minuteFromMidnight)
                        }
                        messengers[mIdx].isReturning = true

                    case .reconGroup(let groupID):
                        if let sampleUnit = units.first(where: { $0.groupID == groupID && !$0.isEliminated }) {
                            messengers[mIdx].carriedReport = makeSnapshot(unit: sampleUnit, tick: tick, minute: minuteFromMidnight)
                        }
                        messengers[mIdx].isReturning = true

                    case .reconSector(let sectorID):
                        if let sector = map.sectors.first(where: { $0.id == sectorID }),
                           let spotted = units.first(where: { !$0.isEliminated && $0.position.distance(to: sector.center) <= sector.radiusMeters }) {
                            messengers[mIdx].carriedReport = makeSnapshot(unit: spotted, tick: tick, minute: minuteFromMidnight)
                        }
                        messengers[mIdx].isReturning = true
                    }
                }
            }
        }

        for idx in completedIndices.reversed() {
            messengers.remove(at: idx)
        }

        // 低忠誠度グループの自発的裏切り（寝返り）チェック（1分ごと = 4 Tickごと）
        if tick > 0 && tick % 4 == 0 {
            checkSpontaneousBetrayals(
                groups: &groups,
                units: &units,
                tick: tick,
                minute: minuteFromMidnight,
                rng: &rng,
                events: &events,
                hqVisibleUnitIDs: hqVisibleUnitIDs
            )
        }
    }

    /// 戦術集団長への命令伝達確率（All or Nothing / 遅延 / 誤解 / 裏切り）を判定
    public static func deliverOrderToGroup(
        group: inout CommandGroupRuntimeState,
        order: GroupOrder,
        allGroups: [CommandGroupRuntimeState],
        units: inout [TacticalUnitState],
        weather: WeatherKeyframe,
        tick: Int,
        minute: Int,
        rng: inout SeededRNG,
        events: inout [BattleEventLog]
    ) {
        let overload = directCommandOverloadFactor(groups: allGroups, faction: group.faction)
        let memberCount = units.filter { $0.groupID == group.id && !$0.isEliminated }.count
        let spanFactor = groupSpanOverloadFactor(unitCount: memberCount)
        let combinedOverload = overload * spanFactor

        // 総司令官の直轄（兼任）集団は第2層の伝達遅延・裏切りをスキップ
        if group.isDirectlyLedBySupreme {
            if combinedOverload >= 0.99 || rng.chance(combinedOverload) {
                group.currentOrder = order
                group.pendingOrder = nil
                group.lastOrderReceivedTick = tick
                events.append(BattleEventLog(
                    tick: tick,
                    minuteFromMidnight: minute,
                    kind: .orderExecuted,
                    faction: group.faction,
                    visibleToPlayerAtTime: group.faction == .player,
                    summary: "直轄集団 \(group.name) が命令を即時実行。"
                ))
            } else {
                group.pendingOrder = order
                group.pendingOrderDelayTicks = 4
                events.append(BattleEventLog(
                    tick: tick,
                    minuteFromMidnight: minute,
                    kind: .orderDelayed,
                    faction: group.faction,
                    visibleToPlayerAtTime: group.faction == .player,
                    summary: "総司令官の直轄過多により \(group.name) への指示処理が遅延。"
                ))
            }
            return
        }

        // 部下の集団長（軍団長・備大将）による伝達確率 P_exec
        let leaderSkill = group.leader?.effectiveSkill ?? 0.40
        let leaderMonths = group.leader?.spec.trainingMonthsWithSubordinates ?? 0
        let loyalty = group.leader?.spec.loyalty ?? 0.80
        let trainFactor = CommanderSpec.trainingFactor(months: leaderMonths)
        let loyaltyFactor = 0.55 + 0.45 * loyalty

        let pExec = GeometryMath.clamp(
            leaderSkill * trainFactor * loyaltyFactor * weather.transmissionModifier * combinedOverload,
            min: 0.15,
            max: 0.98
        )

        if rng.chance(pExec) {
            group.currentOrder = order
            group.pendingOrder = nil
            group.lastOrderReceivedTick = tick
            events.append(BattleEventLog(
                tick: tick,
                minuteFromMidnight: minute,
                kind: .orderExecuted,
                faction: group.faction,
                visibleToPlayerAtTime: group.faction == .player,
                summary: "\(group.name) が命令を受領し行動開始（実行確率 \(Int(pExec * 100))%）。",
                metrics: ["pExec": pExec]
            ))
            return
        }

        // 失敗時の分岐：極端な低忠誠なら寝返り判定、それ以外は遅延 / 無視 / 誤解
        if loyalty < 0.45 && !group.hasBetrayed && rng.chance((0.48 - loyalty) * 1.1) {
            executeBetrayal(group: &group, units: &units, tick: tick, minute: minute, events: &events)
            return
        }

        let roll = rng.nextUnitDouble()
        if roll < 0.52 {
            // 遅延
            let delayTicks = Int(rng.nextDouble(in: 4...12).rounded())
            group.pendingOrder = order
            group.pendingOrderDelayTicks = delayTicks
            events.append(BattleEventLog(
                tick: tick,
                minuteFromMidnight: minute,
                kind: .orderDelayed,
                faction: group.faction,
                visibleToPlayerAtTime: false,
                summary: "\(group.name) への命令伝達が混乱により約\(delayTicks * 15 / 60)分遅延。",
                metrics: ["delayTicks": Double(delayTicks), "pExec": pExec]
            ))
        } else if roll < 0.82 {
            // 無視・日和見（現状維持）
            events.append(BattleEventLog(
                tick: tick,
                minuteFromMidnight: minute,
                kind: .orderIgnored,
                faction: group.faction,
                visibleToPlayerAtTime: false,
                summary: "\(group.name) の集団長が命令を保留・日和見（現状維持）。",
                metrics: ["loyalty": loyalty, "pExec": pExec]
            ))
        } else {
            // 誤解（意図と異なるスタンスで動く）
            let misunderstood: GroupOrder = .advance(sectorID: nil, stance: .advanceAttack, target: .nearestEnemy)
            group.currentOrder = misunderstood
            group.lastOrderReceivedTick = tick
            events.append(BattleEventLog(
                tick: tick,
                minuteFromMidnight: minute,
                kind: .orderMisunderstood,
                faction: group.faction,
                visibleToPlayerAtTime: false,
                summary: "\(group.name) が命令を誤認し、独断で最寄りの敵へ前進を開始！",
                metrics: ["pExec": pExec]
            ))
        }
    }

    private static func checkSpontaneousBetrayals(
        groups: inout [CommandGroupRuntimeState],
        units: inout [TacticalUnitState],
        tick: Int,
        minute: Int,
        rng: inout SeededRNG,
        events: inout [BattleEventLog],
        hqVisibleUnitIDs: Set<UUID>
    ) {
        for gIdx in groups.indices {
            guard !groups[gIdx].isDirectlyLedBySupreme,
                  !groups[gIdx].hasBetrayed,
                  let leader = groups[gIdx].leader,
                  leader.isAlive,
                  leader.spec.loyalty < 0.38 else { continue }

            let faction = groups[gIdx].faction
            let myInitial = units.filter { $0.faction == faction }.map(\.initialSoldiers).reduce(0, +)
            let myAlive = units.filter { $0.faction == faction }.map(\.aliveSoldiers).reduce(0, +)
            let aliveRatio = Double(myAlive) / Double(max(1, myInitial))

            // 自軍が押され始めた時（残存85%未満）、忠誠不足に応じて毎分確率で寝返り
            if aliveRatio < 0.85 {
                let pBetray = (0.40 - leader.spec.loyalty) * (0.95 - aliveRatio) * 0.35
                if rng.chance(pBetray) {
                    executeBetrayal(group: &groups[gIdx], units: &units, tick: tick, minute: minute, events: &events)
                }
            }
        }
    }

    private static func executeBetrayal(
        group: inout CommandGroupRuntimeState,
        units: inout [TacticalUnitState],
        tick: Int,
        minute: Int,
        events: inout [BattleEventLog]
    ) {
        let oldFaction = group.faction
        let newFaction = oldFaction.opponent
        group.faction = newFaction
        group.hasBetrayed = true
        group.pendingOrder = nil
        group.currentOrder = .advance(sectorID: nil, stance: .allOutCharge, target: .exposedFlank)

        for i in units.indices where units[i].groupID == group.id {
            units[i].faction = newFaction
            units[i].morale = max(units[i].morale, 0.78)
            units[i].isEngaged = false
            units[i].engagedEnemyIDs.removeAll()
        }

        events.append(BattleEventLog(
            tick: tick,
            minuteFromMidnight: minute,
            kind: .groupBetrayal,
            faction: oldFaction,
            visibleToPlayerAtTime: true,
            summary: "【寝返り】\(group.name) が敵陣営へ寝返り、旧味方の側面へ攻撃を開始した！",
            metrics: ["loyalty": group.leader?.spec.loyalty ?? 0.0]
        ))
    }

    // MARK: - 2. 敵味方共通：戦術集団長AI（抽象コマンド → 各士官コマの具体的割当）

    public static func updateCommandGroupAssignments(
        groups: [CommandGroupRuntimeState],
        units: inout [TacticalUnitState],
        map: BattlefieldMapData,
        rng: inout SeededRNG
    ) {
        for group in groups {
            let memberIndices = units.indices.filter { units[$0].groupID == group.id && units[$0].isCombatCapable }
            guard !memberIndices.isEmpty else { continue }

            let enemies = units.filter { $0.faction != group.faction && $0.isCombatCapable }
            guard !enemies.isEmpty else { continue }

            let groupSkill = group.isDirectlyLedBySupreme ? 0.90 : (group.leader?.effectiveSkill ?? 0.50)

            for (slotIdx, uIdx) in memberIndices.enumerated() {
                let unit = units[uIdx]
                var assignment = unit.assignment
                assignment.allowFriendlyPassThrough = false

                // 現場の未熟部隊による「勝手な深追い（猪突）」判定
                if unit.effectiveTrainingMonths < 6 && !unit.isEngaged && group.currentOrder.primaryStance == .holdGround {
                    if let fleeing = units.first(where: { $0.faction != unit.faction && $0.routingState == .routed && $0.position.distance(to: unit.position) < 160.0 }),
                       rng.chance(0.08) {
                        assignment.stance = .allOutCharge
                        assignment.moveTarget = fleeing.position
                        units[uIdx].assignment = assignment
                        continue
                    }
                }

                switch group.currentOrder {
                case .holdLine(let sectorID):
                    assignment.stance = .holdGround
                    assignment.targetRule = .nearestEnemy
                    let nearest = nearestEnemy(to: unit.position, enemies: enemies)
                    if let sectorID, let sector = map.sectors.first(where: { $0.id == sectorID }),
                       unit.position.distance(to: sector.center) > sector.radiusMeters * 0.75 {
                        let offset = formationOffset(slot: slotIdx, total: memberIndices.count, spacing: 95.0)
                        assignment.moveTarget = map.clampPosition(sector.center + offset)
                    } else {
                        assignment.moveTarget = nil
                    }
                    if let nearest {
                        assignment.desiredFacingRadians = (nearest.position - unit.position).angleRadians
                    }

                case .advance(let sectorID, let stance, let targetRule):
                    assignment.stance = stance
                    assignment.targetRule = targetRule

                    let targetEnemy = selectTargetEnemy(for: unit, rule: targetRule, sectorID: sectorID, map: map, enemies: enemies)
                    if let targetEnemy {
                        // 優秀な集団長ほど、余剰兵力を敵の側面へ自然に回り込ませる
                        let shouldWrap = groupSkill >= 0.65
                            && targetEnemy.isEngaged
                            && !unit.isEngaged
                            && unit.position.distance(to: targetEnemy.position) < 280.0
                        if shouldWrap {
                            let sideSign: Double = (slotIdx % 2 == 0) ? 1.0 : -1.0
                            let perp = Vec2.fromAngle(targetEnemy.facingRadians + (.pi * 0.5 * sideSign))
                            assignment.moveTarget = map.clampPosition(targetEnemy.position + perp * 65.0)
                        } else if unit.archetype.category == .ranged, let weapon = unit.archetype.rangedWeapon, unit.remainingAmmo > 0 {
                            // 投射歩兵は最大射程の75%で停止して射撃
                            let dist = unit.position.distance(to: targetEnemy.position)
                            let idealRange = weapon.maxRangeMeters * 0.75
                            if dist > idealRange {
                                assignment.moveTarget = targetEnemy.position
                            } else if dist < weapon.maxRangeMeters * 0.35 && stance == .skirmish {
                                let away = (unit.position - targetEnemy.position).normalized
                                assignment.moveTarget = map.clampPosition(unit.position + away * 120.0)
                            } else {
                                assignment.moveTarget = nil
                            }
                        } else {
                            assignment.moveTarget = targetEnemy.position
                        }
                        assignment.desiredFacingRadians = (targetEnemy.position - unit.position).angleRadians
                        assignment.preferredTargetUnitID = targetEnemy.id
                    }

                case .flank(let side, let targetRule):
                    assignment.stance = .flankManeuver
                    assignment.targetRule = targetRule
                    if let targetEnemy = selectTargetEnemy(for: unit, rule: targetRule, sectorID: nil, map: map, enemies: enemies) {
                        let sideAngleOffset = (side == .left ? -Double.pi * 0.5 : Double.pi * 0.5)
                        let flankVector = Vec2.fromAngle(targetEnemy.facingRadians + sideAngleOffset)
                        let flankStaging = map.clampPosition(targetEnemy.position + flankVector * 170.0)
                        // 既に敵の側面側へ回り込んでいればそのまま突入、まだ正面側なら大回り経由
                        let currentArc = GeometryMath.contactArc(
                            defenderPosition: targetEnemy.position,
                            defenderFacingRadians: targetEnemy.facingRadians,
                            attackerPosition: unit.position
                        )
                        if currentArc != .front || unit.position.distance(to: flankStaging) < 85.0 {
                            assignment.moveTarget = targetEnemy.position
                            assignment.stance = .allOutCharge
                        } else {
                            assignment.moveTarget = flankStaging
                        }
                        assignment.desiredFacingRadians = (targetEnemy.position - unit.position).angleRadians
                    }

                case .commitReserve(let supportGroupID):
                    assignment.stance = .advanceAttack
                    assignment.allowFriendlyPassThrough = true
                    if let pressuredAlly = units
                        .filter({ $0.groupID == supportGroupID && !$0.isEliminated })
                        .min(by: { $0.morale < $1.morale }) {
                        assignment.moveTarget = pressuredAlly.position
                        assignment.desiredFacingRadians = pressuredAlly.facingRadians
                    } else if let nearest = nearestEnemy(to: unit.position, enemies: enemies) {
                        assignment.moveTarget = nearest.position
                    }

                case .withdraw:
                    assignment.stance = .withdraw
                    assignment.allowFriendlyPassThrough = true
                    let retreatVec = group.faction == .player ? Vec2(x: -220, y: 0) : Vec2(x: 220, y: 0)
                    assignment.moveTarget = map.clampPosition(unit.position + retreatVec)
                    if let nearest = nearestEnemy(to: unit.position, enemies: enemies) {
                        assignment.desiredFacingRadians = (nearest.position - unit.position).angleRadians
                    }

                case .rally:
                    assignment.stance = .holdGround
                    assignment.moveTarget = nil
                    if let nearest = nearestEnemy(to: unit.position, enemies: enemies) {
                        assignment.desiredFacingRadians = (nearest.position - unit.position).angleRadians
                    }
                }

                units[uIdx].assignment = assignment
            }
        }
    }

    // MARK: - 3. 敵総司令官AI（本陣視界＋伝令情報のみを参照するフェアな戦略判断）

    public static func evaluateEnemySupremeAI(
        doctrine: SupremeDoctrine,
        groups: [CommandGroupRuntimeState],
        units: [TacticalUnitState],
        visibleEnemyPositions: [Vec2],
        availableMessengers: Int,
        tick: Int,
        dispatchOrder: (UUID, GroupOrder) -> Void
    ) {
        // 8 Tick（2分）ごとに大局判断
        guard tick > 0 && tick % 8 == 0 && availableMessengers > 0 else { return }

        let enemyGroups = groups.filter { $0.faction == .enemy }
        guard !enemyGroups.isEmpty else { return }

        switch doctrine {
        case .defensiveTerrain:
            // 基本は holdLine 維持。いずれかの集団が強く押された場合のみ待機集団を予備投入
            let pressured = enemyGroups.first { g in
                let ms = units.filter { $0.groupID == g.id && $0.isCombatCapable }
                let avgMorale = ms.isEmpty ? 1.0 : ms.map(\.morale).reduce(0, +) / Double(ms.count)
                return avgMorale < 0.55
            }
            if let pressured,
               let reserve = enemyGroups.first(where: { $0.id != pressured.id && $0.currentOrder.primaryStance == .holdGround }) {
                let reserveEngaged = units.contains { $0.groupID == reserve.id && $0.isEngaged }
                if !reserveEngaged && (tick - reserve.lastOrderReceivedTick) >= 16 {
                    dispatchOrder(reserve.id, .commitReserve(supportGroupID: pressured.id))
                }
            }

        case .doubleEnvelopment:
            // 騎兵・翼集団に flank を維持させ、視界内の敵へ圧力をかける
            guard !visibleEnemyPositions.isEmpty else { return }
            for group in enemyGroups where (tick - group.lastOrderReceivedTick) >= 24 {
                let hasCavalry = units.contains { $0.groupID == group.id && $0.archetype.category.isCavalry && $0.isCombatCapable }
                if hasCavalry && group.currentOrder.primaryStance != .flankManeuver {
                    dispatchOrder(group.id, .flank(side: .right, target: .exposedFlank))
                    return
                }
            }

        case .centerBreakthrough:
            for group in enemyGroups where (tick - group.lastOrderReceivedTick) >= 24 {
                if group.currentOrder.primaryStance == .holdGround {
                    dispatchOrder(group.id, .advance(sectorID: "center", stance: .allOutCharge, target: .nearestEnemy))
                    return
                }
            }

        case .opportunisticCounter:
            // 序盤（30分未満）は守り、中盤以降に一斉攻勢
            if tick >= 120 {
                for group in enemyGroups where group.currentOrder.primaryStance == .holdGround && (tick - group.lastOrderReceivedTick) >= 20 {
                    dispatchOrder(group.id, .advance(sectorID: nil, stance: .advanceAttack, target: .nearestEnemy))
                    return
                }
            }
        }
    }

    // MARK: - Helpers

    public static func groupCenterPosition(groupID: UUID, units: [TacticalUnitState]) -> Vec2? {
        let members = units.filter { $0.groupID == groupID && !$0.isEliminated }
        guard !members.isEmpty else { return nil }
        let sum = members.reduce(Vec2.zero) { $0 + $1.position }
        return sum / Double(members.count)
    }

    private static func nearestEnemy(to pos: Vec2, enemies: [TacticalUnitState]) -> TacticalUnitState? {
        enemies.min(by: { $0.position.distance(to: pos) < $1.position.distance(to: pos) })
    }

    private static func selectTargetEnemy(
        for unit: TacticalUnitState,
        rule: TargetRule,
        sectorID: String?,
        map: BattlefieldMapData,
        enemies: [TacticalUnitState]
    ) -> TacticalUnitState? {
        let sectorCenter = sectorID.flatMap { id in map.sectors.first(where: { $0.id == id })?.center }

        return enemies.min { a, b in
            scoreTarget(a, for: unit, rule: rule, sectorCenter: sectorCenter)
                < scoreTarget(b, for: unit, rule: rule, sectorCenter: sectorCenter)
        }
    }

    private static func scoreTarget(
        _ enemy: TacticalUnitState,
        for unit: TacticalUnitState,
        rule: TargetRule,
        sectorCenter: Vec2?
    ) -> Double {
        var cost = enemy.position.distance(to: unit.position)
        if let sectorCenter {
            cost += enemy.position.distance(to: sectorCenter) * 0.45
        }
        switch rule {
        case .nearestEnemy:
            break
        case .exposedFlank:
            let arc = GeometryMath.contactArc(defenderPosition: enemy.position, defenderFacingRadians: enemy.facingRadians, attackerPosition: unit.position)
            if arc == .flank { cost -= 220.0 }
            if arc == .rear  { cost -= 320.0 }
            if enemy.isEngaged { cost -= 140.0 }
        case .rangedPriority:
            if enemy.archetype.category == .ranged { cost -= 450.0 }
        case .enemyHQ:
            if enemy.containsSupremeCommander { cost -= 900.0 }
        }
        return cost
    }

    private static func formationOffset(slot: Int, total: Int, spacing: Double) -> Vec2 {
        let centered = Double(slot) - Double(total - 1) * 0.5
        return Vec2(x: 0, y: centered * spacing)
    }

    private static func makeSnapshot(unit: TacticalUnitState, tick: Int, minute: Int) -> IntelligenceSnapshot {
        IntelligenceSnapshot(
            observedTick: tick,
            minuteFromMidnight: minute,
            unitID: unit.id,
            reportedPosition: unit.position,
            reportedFacingRadians: unit.facingRadians,
            reportedSoldiers: unit.aliveSoldiers,
            reportedMorale: unit.morale,
            reportedOfficerAlive: unit.officer.isAlive,
            reportedAliveNCOs: unit.aliveSubOfficerCount,
            reportedRoutingState: unit.routingState
        )
    }
}
