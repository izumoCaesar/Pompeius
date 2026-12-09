import Foundation

/// 連続座標での移動・自律回頭・衝突押し合い・味方すり抜け・疲労更新を担当
public enum PhysicsAndMovement {
    public static func updateMovementAndTurning(
        units: inout [TacticalUnitState],
        map: BattlefieldMapData,
        weather: WeatherKeyframe,
        fatigueImpactScale: Double,
        tickDurationSeconds: Double,
        rng: inout SeededRNG
    ) {
        let count = units.count

        // 1. 個別ユニットの回頭・移動・疲労計算
        for i in 0..<count {
            guard !units[i].isEliminated else { continue }

            if units[i].disorderTicks > 0 {
                units[i].disorderTicks -= 1
            }

            let maxTurn = units[i].maxTurnRadiansPerTick(tickDurationSeconds: tickDurationSeconds)

            // 潰走中のユニット：敵から離れる方向（自陣後方）へ全力逃走
            if units[i].routingState == .routed {
                let retreatDir = units[i].faction == .player ? Vec2(x: -1, y: 0) : Vec2(x: 1, y: 0)
                let fleeAngle = retreatDir.angleRadians
                units[i].facingRadians = GeometryMath.rotateTowards(current: units[i].facingRadians, target: fleeAngle, maxDelta: maxTurn * 2.0)
                let speed = effectiveMoveSpeed(unit: units[i], map: map, weather: weather, fatigueImpactScale: fatigueImpactScale) * 1.20
                let nextPos = map.clampPosition(units[i].position + Vec2.fromAngle(units[i].facingRadians) * (speed * tickDurationSeconds))
                if !map.terrain(at: nextPos).isImpassable {
                    units[i].position = nextPos
                }
                units[i].fatigue = min(1.0, units[i].fatigue + 0.015)
                continue
            }

            // 側面・背後奇襲への自律回頭（士官の現場反射神経）
            if let threatAngle = units[i].autonomousThreatAngle {
                if units[i].reactionDelayTicks > 0 {
                    units[i].reactionDelayTicks -= 1
                } else {
                    units[i].facingRadians = GeometryMath.rotateTowards(
                        current: units[i].facingRadians,
                        target: threatAngle,
                        maxDelta: maxTurn
                    )
                }
            }

            // 白兵拘束中（isEngaged）は原則その場固定（withdraw 計画後退のみ緩やかに離脱可能）
            if units[i].isEngaged {
                if units[i].assignment.stance == .withdraw {
                    let backDir = Vec2.fromAngle(units[i].facingRadians + .pi)
                    let step = effectiveMoveSpeed(unit: units[i], map: map, weather: weather, fatigueImpactScale: fatigueImpactScale) * 0.35 * tickDurationSeconds
                    let nextPos = map.clampPosition(units[i].position + backDir * step)
                    if !map.terrain(at: nextPos).isImpassable {
                        units[i].position = nextPos
                    }
                } else if units[i].autonomousThreatAngle == nil, let enemyID = units[i].engagedEnemyIDs.first,
                          let enemy = units.first(where: { $0.id == enemyID }) {
                    let toEnemy = (enemy.position - units[i].position).angleRadians
                    units[i].facingRadians = GeometryMath.rotateTowards(current: units[i].facingRadians, target: toEnemy, maxDelta: maxTurn)
                }
                units[i].fatigue = min(1.0, units[i].fatigue + 0.012)
                continue
            }

            // 動揺（shaken）状態は前進不可（防御待機か後退のみ）
            if units[i].routingState == .shaken && units[i].assignment.stance != .withdraw {
                if let desiredAngle = units[i].assignment.desiredFacingRadians {
                    units[i].facingRadians = GeometryMath.rotateTowards(current: units[i].facingRadians, target: desiredAngle, maxDelta: maxTurn)
                }
                units[i].fatigue = max(0.0, units[i].fatigue - 0.003)
                continue
            }

            // 非交戦時の通常移動・回頭
            if let targetPos = units[i].assignment.moveTarget {
                let delta = targetPos - units[i].position
                let dist = delta.length

                if dist > 10.0 {
                    let moveAngle = delta.angleRadians
                    let speedBase = effectiveMoveSpeed(unit: units[i], map: map, weather: weather, fatigueImpactScale: fatigueImpactScale)
                    let stanceMult: Double = switch units[i].assignment.stance {
                    case .allOutCharge:  1.25
                    case .flankManeuver: 1.12
                    case .withdraw:      0.65
                    default:             1.00
                    }

                    // 計画後退は正面を保ったまま後ろへ下がる
                    if units[i].assignment.stance == .withdraw {
                        if let keepFace = units[i].assignment.desiredFacingRadians {
                            units[i].facingRadians = GeometryMath.rotateTowards(current: units[i].facingRadians, target: keepFace, maxDelta: maxTurn)
                        }
                        let step = min(dist, speedBase * stanceMult * tickDurationSeconds)
                        let nextPos = map.clampPosition(units[i].position + delta.normalized * step)
                        if !map.terrain(at: nextPos).isImpassable {
                            units[i].position = nextPos
                        }
                    } else {
                        // まず目標方向へ向く。向きが大きくズレている間は速度が落ちる
                        units[i].facingRadians = GeometryMath.rotateTowards(current: units[i].facingRadians, target: moveAngle, maxDelta: maxTurn)
                        let angleError = abs(GeometryMath.shortestAngleDelta(from: units[i].facingRadians, to: moveAngle))
                        let alignmentFactor = max(0.25, cos(min(.pi * 0.5, angleError)))
                        let step = min(dist, speedBase * stanceMult * alignmentFactor * tickDurationSeconds)
                        let rawNextPos = map.clampPosition(units[i].position + Vec2.fromAngle(units[i].facingRadians) * step)
                        let nextPos = clampAgainstEnemyOvershoot(
                            moverIndex: i,
                            from: units[i].position,
                            to: rawNextPos,
                            units: units
                        )
                        if !map.terrain(at: nextPos).isImpassable {
                            let movedDist = units[i].position.distance(to: nextPos)
                            units[i].position = nextPos
                            if units[i].assignment.stance == .allOutCharge || units[i].archetype.category.isCavalry {
                                units[i].isCharging = alignmentFactor > 0.85 && (movedDist > 12.0 || dist <= 85.0)
                            }
                        }
                    }

                    units[i].fatigue = min(1.0, units[i].fatigue + (units[i].assignment.stance == .allOutCharge ? 0.010 : 0.004))
                } else {
                    // 目標地点到達：指定された向きへ整列して休息
                    units[i].isCharging = false
                    if let desiredFace = units[i].assignment.desiredFacingRadians {
                        units[i].facingRadians = GeometryMath.rotateTowards(current: units[i].facingRadians, target: desiredFace, maxDelta: maxTurn)
                    }
                    units[i].fatigue = max(0.0, units[i].fatigue - 0.006)
                }
            } else {
                // 待機中：指定方向へ向きを揃え、疲労を回復
                units[i].isCharging = false
                if let desiredFace = units[i].assignment.desiredFacingRadians {
                    units[i].facingRadians = GeometryMath.rotateTowards(current: units[i].facingRadians, target: desiredFace, maxDelta: maxTurn)
                }
                units[i].fatigue = max(0.0, units[i].fatigue - 0.008)
            }
        }

        // 2. 物理衝突・押し合い（ソフト分離）と「味方すり抜け」処理
        resolveCollisions(units: &units, map: map, rng: &rng)
    }

    /// 高速ユニット（騎兵突撃等）が1 Tickの移動で敵の中心を突き抜けて側面判定が壊れるのを防ぐ接触クランプ
    private static func clampAgainstEnemyOvershoot(
        moverIndex: Int,
        from start: Vec2,
        to end: Vec2,
        units: [TacticalUnitState]
    ) -> Vec2 {
        let mover = units[moverIndex]
        let moveVec = end - start
        let moveLen = moveVec.length
        guard moveLen > 1e-4 else { return end }
        let dir = moveVec / moveLen

        var bestT = moveLen
        for j in 0..<units.count where j != moverIndex {
            let other = units[j]
            guard other.faction != mover.faction, other.isCombatCapable else { continue }

            let stopDist = (mover.collisionRadiusMeters + other.collisionRadiusMeters) * 0.92
            let toOther = other.position - start
            let proj = toOther.dot(dir)
            guard proj > 0 else { continue }

            let closestPoint = start + dir * min(proj, moveLen)
            let perpDist = other.position.distance(to: closestPoint)
            guard perpDist < stopDist else { continue }

            // 円との最初の接触点までの移動距離を算出
            let backOffset = sqrt(max(0.0, stopDist * stopDist - perpDist * perpDist))
            let contactT = max(0.0, proj - backOffset)
            if contactT < bestT {
                bestT = contactT
            }
        }
        return start + dir * bestT
    }

    private static func effectiveMoveSpeed(
        unit: TacticalUnitState,
        map: BattlefieldMapData,
        weather: WeatherKeyframe,
        fatigueImpactScale: Double
    ) -> Double {
        let terrain = map.terrain(at: unit.position)
        let terrainMult: Double
        if unit.archetype.category.isCavalry {
            terrainMult = terrain.infantrySpeedMultiplier * terrain.cavalryExtraPenalty
        } else {
            let penalty = (1.0 - min(1.0, terrain.infantrySpeedMultiplier)) * (1.0 - unit.archetype.roughTerrainResistance * 0.5)
            terrainMult = max(0.25, 1.0 - penalty)
        }
        let weatherMult = max(0.55, 1.0 - weather.mudSpeedPenalty)
        let fatigueMult = max(0.60, 1.0 - unit.fatigue * fatigueImpactScale)
        // 現場発揮率（下士官充足・訓練期間）が移動効率にも直結
        let cmdMult = 0.65 + 0.35 * unit.commandEfficiency
        return unit.archetype.moveSpeedMps * terrainMult * weatherMult * fatigueMult * cmdMult
    }

    private static func resolveCollisions(
        units: inout [TacticalUnitState],
        map: BattlefieldMapData,
        rng: inout SeededRNG
    ) {
        let count = units.count
        for i in 0..<count {
            guard !units[i].isEliminated else { continue }
            for j in (i + 1)..<count {
                guard !units[j].isEliminated else { continue }

                let delta = units[j].position - units[i].position
                let dist = delta.length
                let minDist = (units[i].collisionRadiusMeters + units[j].collisionRadiusMeters) * 0.85
                guard dist < minDist else { continue }

                // 味方同士の「すり抜け」条件（予備隊交代・計画後退・潰走）
                let sameFaction = units[i].faction == units[j].faction
                let passThroughAllowed = sameFaction && (
                    units[i].assignment.allowFriendlyPassThrough ||
                    units[j].assignment.allowFriendlyPassThrough ||
                    units[i].routingState == .routed ||
                    units[j].routingState == .routed
                )

                if passThroughAllowed {
                    // すり抜けは許可するが、双方の隊列が一時的に乱れる（disorder）
                    units[i].disorderTicks = max(units[i].disorderTicks, 2)
                    units[j].disorderTicks = max(units[j].disorderTicks, 2)
                    continue
                }

                // 押し合い分離（完全重複時は微小ランダム方向へ逃がす）
                let dir: Vec2
                if dist > 1e-4 {
                    dir = delta / dist
                } else {
                    dir = Vec2.fromAngle(rng.nextDouble(in: 0...(2.0 * .pi)))
                }
                let push = (minDist - dist) * 0.48
                let newI = map.clampPosition(units[i].position - dir * push)
                let newJ = map.clampPosition(units[j].position + dir * push)
                if !map.terrain(at: newI).isImpassable { units[i].position = newI }
                if !map.terrain(at: newJ).isImpassable { units[j].position = newJ }
            }
        }
    }
}
