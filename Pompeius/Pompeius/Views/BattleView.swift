import PompeiusCore
import SwiftUI

/// 画面②：横画面バトル画面（選択軍団ハイライト＆番号連動・実寸/規模強調切替・高コントラストHUD）
struct BattleView: View {
    @Bindable var store: GameStore

    var body: some View {
        if let engine = store.engine {
            let s = store.strings
            let groupNums = store.playerGroupNumberMap()

            HStack(spacing: 0) {
                // MARK: 左 70%：戦術マップ＋上部高コントラストHUD
                ZStack(alignment: .top) {
                    TacticalMapView(
                        mapData: engine.scenario.mapData,
                        liveEngine: engine,
                        selectedUnitID: store.selectedUnitID,
                        selectedGroupID: store.selectedGroupID,
                        groupNumbers: groupNums,
                        unitDisplayScale: store.unitDisplayScale,
                        godView: store.showGodViewInBattleDebug,
                        isHQMoveMode: store.isMovingHQMode,
                        tickVersion: store.tickVersion,
                        reviewSnapshot: nil,
                        reviewUnitMeta: [:],
                        onUnitTapped: { unitID in
                            store.selectedUnitID = unitID
                            if let tapped = engine.units.first(where: { $0.id == unitID }), tapped.faction == .player {
                                store.selectedGroupID = tapped.groupID
                            }
                            store.rightPanelTab = .unitDetail
                        },
                        onMapTappedForHQMove: { worldPos in
                            store.movePlayerHQ(to: worldPos)
                        }
                    )
                    .ignoresSafeArea(edges: [.vertical, .leading])

                    battleTopHUD(engine: engine, strings: s)
                        .padding(.horizontal, 8)
                        .padding(.top, 6)

                    if store.isMovingHQMode {
                        VStack {
                            Spacer()
                            Text(s.t("Tap anywhere on map to relocate HQ", "マップ上の移動先をタップして本陣を移動"))
                                .font(.caption.bold())
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Color.orange.opacity(0.95), in: Capsule())
                                .foregroundStyle(.black)
                                .padding(.bottom, 12)
                        }
                    } else if engine.outcome == nil && engine.playerBattlePhase == .standoff {
                        // 対陣待機フェーズ：天候や敵の動きを見極め、好きなタイミングで開戦合図（ラッパ／法螺貝）を鳴らす
                        VStack {
                            Spacer()
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.t("STANDOFF — HOLDING INITIAL POSITIONS", "対陣待機中 — 初期陣地で迎撃待機"))
                                        .font(.caption2.weight(.black))
                                        .foregroundStyle(.orange)
                                    Text(s.t("Watch the Sun Clock & weather, then signal all corps to execute your battle plan.", "太陽時計と天候の変化を見ながら、好機で開戦合図を鳴らしてください"))
                                        .font(.system(size: 10))
                                        .foregroundStyle(.white.opacity(0.85))
                                }
                                Button {
                                    store.soundBattleSignal()
                                } label: {
                                    Label(s.signalButtonTitle(engine.scenario.eraCatalog.battleSignal), systemImage: "megaphone.fill")
                                        .font(.caption.weight(.black))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 9)
                                        .background(Color.orange, in: RoundedRectangle(cornerRadius: 9))
                                        .foregroundStyle(.black)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.orange.opacity(0.85), lineWidth: 1.5))
                            .padding(.bottom, 10)
                        }
                    }

                    if let outcome = engine.outcome {
                        VStack {
                            Spacer()
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.outcomeHeadline(outcome))
                                        .font(.headline.bold())
                                    Text(s.t(
                                        "Casualty Ratio: \(Int(outcome.playerShareOfTotalCasualties * 100))% vs \(Int((1 - outcome.playerShareOfTotalCasualties) * 100))% (Men \(outcome.playerRemainingSoldiers) / \(outcome.enemyRemainingSoldiers))",
                                        "損耗比 自 \(Int(outcome.playerShareOfTotalCasualties * 100))% : 敵 \(Int((1 - outcome.playerShareOfTotalCasualties) * 100))%（残兵 自 \(outcome.playerRemainingSoldiers) / 敵 \(outcome.enemyRemainingSoldiers)）"
                                    ))
                                    .font(.caption2.monospacedDigit())
                                }
                                Button {
                                    store.openPostBattleReview()
                                } label: {
                                    Text(s.t("Open AAR →", "感想戦 (AAR) へ →"))
                                        .font(.caption.bold())
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(Color.orange, in: RoundedRectangle(cornerRadius: 8))
                                        .foregroundStyle(.black)
                                }
                            }
                            .padding(10)
                            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.orange, lineWidth: 1.5))
                            .padding(.bottom, 12)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // MARK: 右 30%：総司令部パネル
                VStack(spacing: 8) {
                    Picker("Panel", selection: $store.rightPanelTab) {
                        ForEach(CommandPanelTab.allCases, id: \.self) { tab in
                            Text(s.panelTabLabel(tab)).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 8)
                    .padding(.top, 8)

                    switch store.rightPanelTab {
                    case .orders:
                        ordersPanel(engine: engine, groupNums: groupNums, strings: s)
                    case .unitDetail:
                        unitDetailPanel(engine: engine, strings: s)
                    case .logs:
                        logsPanel(engine: engine, strings: s)
                    }

                    HStack(spacing: 6) {
                        Button {
                            store.openPostBattleReview()
                        } label: {
                            Text(s.t("AAR", "感想戦 (AAR)"))
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(Color.orange.opacity(0.22), in: RoundedRectangle(cornerRadius: 6))
                        }
                        Button {
                            store.returnToPreparation()
                        } label: {
                            Text(s.t("Roster", "編成へ"))
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(Color.secondary.opacity(0.2), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                }
                .frame(width: 256)
                .background(Color(uiColor: .secondarySystemBackground))
            }
        }
    }

    private func battleTopHUD(engine: SimulationEngine, strings s: AppStrings) -> some View {
        let pAlive = engine.units.filter { $0.faction == .player }.map(\.aliveSoldiers).reduce(0, +)
        let eAlive = engine.units.filter { $0.faction == .enemy }.map(\.aliveSoldiers).reduce(0, +)

        return HStack(spacing: 8) {
            // 天候予報色分け付きの半円「太陽アーク時計（Sun-Arc Dial）」
            SunClockDialView(
                dayStartMinute: engine.scenario.dayStartMinute,
                sunsetMinute: engine.scenario.sunsetMinute,
                currentMinute: engine.currentMinuteFromMidnight,
                weatherTimeline: engine.scenario.weatherTimeline,
                speedLabel: s.speedScaleDescription(store.speedMultiplier)
            )

            Divider().background(.white.opacity(0.3)).frame(height: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(s.weatherName(engine.currentWeather.kind)) · \(Int(engine.currentWeather.visibilityMeters))m")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.82))
                HStack {
                    Text("\(s.t("F", "自")) \(pAlive)")
                        .foregroundStyle(.cyan)
                    Spacer()
                    Text("\(s.t("E", "敵")) \(store.showGodViewInBattleDebug ? "\(eAlive)" : "~\(Int((Double(eAlive)/100.0).rounded())*100)")")
                        .foregroundStyle(.red)
                }
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                GeometryReader { g in
                    let total = max(1, pAlive + eAlive)
                    HStack(spacing: 0) {
                        Color.blue.frame(width: g.size.width * CGFloat(pAlive) / CGFloat(total))
                        Color.red
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 5)
            }
            .frame(width: 112)

            Spacer(minLength: 4)

            HStack(spacing: 3) {
                Button {
                    store.togglePause()
                } label: {
                    Image(systemName: store.isPaused ? "play.fill" : "pause.fill")
                        .font(.caption2.bold())
                        .frame(width: 26, height: 24)
                        .background(Color.orange, in: RoundedRectangle(cornerRadius: 6))
                        .foregroundStyle(.black)
                }

                ForEach([1, 2, 4, 8, 16], id: \.self) { mult in
                    Button {
                        store.setSpeed(mult)
                    } label: {
                        Text("\(mult)x")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(store.speedMultiplier == mult ? .black : .white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 5)
                            .background(store.speedMultiplier == mult ? Color.orange.opacity(0.9) : Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                    }
                }
            }

            // 実寸 / 規模強調 切替ボタン
            Button {
                store.unitDisplayScale = (store.unitDisplayScale == .emphasized) ? .realScale : .emphasized
            } label: {
                Text(store.unitDisplayScale == .emphasized ? s.t("Scaled", "強調") : s.t("Real", "実寸"))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 5))
            }

            // 視界確認トグル
            Button {
                store.showGodViewInBattleDebug.toggle()
            } label: {
                Image(systemName: store.showGodViewInBattleDebug ? "eye.fill" : "cloud.fog.fill")
                    .font(.caption2)
                    .foregroundStyle(.white)
                    .padding(5)
                    .background(store.showGodViewInBattleDebug ? Color.purple.opacity(0.65) : Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 10))
    }

    private func ordersPanel(engine: SimulationEngine, groupNums: [UUID: Int], strings s: AppStrings) -> some View {
        let playerGroups = engine.groups.filter { $0.faction == .player && !$0.name.contains("本陣") }
        let messengersLeft = engine.availableMessengers[.player] ?? 0

        return VStack(spacing: 6) {
            HStack {
                Label("\(s.t("Messengers", "使番")): \(messengersLeft)", systemImage: "figure.equestrian.sports")
                    .font(.caption2.bold())
                    .foregroundStyle(messengersLeft > 0 ? .orange : .red)
                Spacer()
                Button {
                    store.isMovingHQMode.toggle()
                } label: {
                    Text(store.isMovingHQMode ? s.t("Cancel", "中止") : s.t("Move HQ", "本陣移動"))
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(store.isMovingHQMode ? Color.orange : Color.secondary.opacity(0.25), in: Capsule())
                        .foregroundStyle(store.isMovingHQMode ? .black : .primary)
                }
            }
            .padding(.horizontal, 8)

            ScrollView {
                VStack(spacing: 7) {
                    ForEach(playerGroups) { group in
                        let isSelected = store.selectedGroupID == group.id
                        let num = groupNums[group.id]
                        let members = engine.units.filter { $0.groupID == group.id && !$0.isEliminated }

                        VStack(alignment: .leading, spacing: 6) {
                            Button {
                                store.selectedGroupID = isSelected ? nil : group.id
                            } label: {
                                HStack(spacing: 6) {
                                    if let num {
                                        Text("\(num)")
                                            .font(.system(size: 10, weight: .black, design: .monospaced))
                                            .frame(width: 18, height: 18)
                                            .background(isSelected ? Color.yellow : Color.blue.opacity(0.55), in: Circle())
                                            .foregroundStyle(isSelected ? .black : .white)
                                    }
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(group.name)
                                            .font(.caption.bold())
                                        Text(group.isDirectlyLedBySupreme ? s.t("Dual-Hat (Supreme)", "総司令官が兼任") : (group.leader?.spec.name ?? ""))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(s.orderLabel(group.currentOrder))
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.blue.opacity(0.22), in: Capsule())
                                }
                            }
                            .buttonStyle(.plain)

                            if isSelected {
                                // 所属部隊の簡易一覧（マップ上の黄色ハイライト部隊と完全一致）
                                Text(members.map { "\($0.name)(\($0.aliveSoldiers))" }.joined(separator: " / "))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.yellow)
                                    .lineLimit(2)

                                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                                    cmdButton(s.t("Advance", "前進攻勢"), groupID: group.id, order: .advance(sectorID: nil, stance: .advanceAttack, target: .nearestEnemy))
                                    cmdButton(s.t("Hold Line", "守備維持"), groupID: group.id, order: .holdLine(sectorID: nil))
                                    cmdButton(s.t("Flank Left", "左翼迂回"), groupID: group.id, order: .flank(side: .left, target: .exposedFlank))
                                    cmdButton(s.t("Flank Right", "右翼迂回"), groupID: group.id, order: .flank(side: .right, target: .exposedFlank))
                                    cmdButton(s.t("Charge", "突撃"), groupID: group.id, order: .advance(sectorID: nil, stance: .allOutCharge, target: .nearestEnemy))
                                    cmdButton(s.t("Withdraw", "計画後退"), groupID: group.id, order: .withdraw)
                                    cmdButton(s.t("Rally", "再編"), groupID: group.id, order: .rally)
                                    Button {
                                        store.dispatchRecon(to: group.id)
                                    } label: {
                                        Text(s.t("Recon", "使番偵察"))
                                            .font(.caption2.bold())
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 5)
                                            .background(Color.orange.opacity(0.25), in: RoundedRectangle(cornerRadius: 5))
                                    }
                                    .disabled(messengersLeft == 0)
                                }
                            }
                        }
                        .padding(8)
                        .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelected ? Color.yellow.opacity(0.85) : Color.clear, lineWidth: 1.5))
                    }
                }
                .padding(.horizontal, 8)
            }
        }
    }

    private func cmdButton(_ title: String, groupID: UUID, order: GroupOrder) -> some View {
        Button {
            store.issueOrder(to: groupID, order: order)
        } label: {
            Text(title)
                .font(.caption2.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(Color.blue.opacity(0.2), in: RoundedRectangle(cornerRadius: 5))
        }
    }

    private func unitDetailPanel(engine: SimulationEngine, strings s: AppStrings) -> some View {
        let visibleIDs = store.showGodViewInBattleDebug ? Set(engine.units.map(\.id)) : engine.visibleUnitIDsFromHQ(for: .player)
        return ScrollView {
            if let uid = store.selectedUnitID, let unit = engine.units.first(where: { $0.id == uid }) {
                let isVisible = visibleIDs.contains(unit.id)
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(unit.name)
                            .font(.caption.bold())
                        Spacer()
                        Text(unit.faction == .player ? s.t("Friendly", "自軍") : s.t("Enemy", "敵軍"))
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(unit.faction == .player ? Color.blue.opacity(0.25) : Color.red.opacity(0.25), in: Capsule())
                    }

                    if !isVisible && unit.faction == .enemy {
                        Text(s.t("Outside HQ Line of Sight (Fog of War).", "本陣からの視界外（戦場の霧）です。"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        detailRow(s.t("Type", "兵種"), s.archetypeName(unit.archetype))
                        detailRow(s.t("Strength", "現在兵数"), "\(unit.aliveSoldiers) / \(unit.initialSoldiers)")
                        detailRow(s.t("Morale", "士気 / 状態"), "\(Int(unit.morale * 100))% (\(s.routingLabel(unit.routingState)))")
                        detailRow(s.t("Cmd Efficiency", "命令発揮率"), "\(Int(unit.commandEfficiency * 100))%")
                        detailRow(s.t("Training", "訓練期間"), "\(unit.effectiveTrainingMonths)\(s.t("m", "ヶ月"))")
                        detailRow(s.t("NCOs", "下士官残数"), "\(unit.aliveSubOfficerCount) / \(unit.requiredSubOfficerCount)")
                        detailRow(s.t("Officer", "士官"), unit.officer.isAlive ? s.t("Active", "健在") : s.t("KIA", "戦死"))
                        if unit.archetype.rangedWeapon != nil {
                            detailRow(s.t("Ammo", "残弾薬"), "\(unit.remainingAmmo)")
                        }
                        detailRow(s.t("Fatigue", "疲労度"), "\(Int(unit.fatigue * 100))%")
                    }
                }
                .padding(10)
            } else {
                Text(s.t("Tap any unit on map to inspect.", "マップ上の部隊をタップして詳細を表示"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(12)
            }
        }
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.caption2.monospacedDigit().bold())
        }
        .padding(.vertical, 2)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func logsPanel(engine: SimulationEngine, strings s: AppStrings) -> some View {
        let filtered = engine.events.filter { store.showGodViewInBattleDebug || $0.visibleToPlayerAtTime }.reversed()
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 5) {
                ForEach(Array(filtered.prefix(40))) { ev in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(GameStore.formatClock(minuteFromMidnight: ev.minuteFromMidnight))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(s.formatEvent(ev, units: engine.units))
                            .font(.caption2)
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 6))
                }
            }
            .padding(.horizontal, 8)
        }
    }
}
