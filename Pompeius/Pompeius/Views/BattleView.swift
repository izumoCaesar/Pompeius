import PompeiusCore
import SwiftUI

/// 画面②：iPhone横画面バトル画面（左70% SpriteKit 2D戦術マップ＆霧 / 右30% 総司令部パネル）
struct BattleView: View {
    @Bindable var store: GameStore

    var body: some View {
        if let engine = store.engine {
            HStack(spacing: 0) {
                // MARK: 左 70%：戦術マップ＋上部半透明HUD
                ZStack(alignment: .top) {
                    TacticalMapView(
                        mapData: engine.scenario.mapData,
                        liveEngine: engine,
                        selectedUnitID: store.selectedUnitID,
                        godView: store.showGodViewInBattleDebug,
                        isHQMoveMode: store.isMovingHQMode,
                        tickVersion: store.tickVersion,
                        reviewSnapshot: nil,
                        reviewUnitMeta: [:],
                        onUnitTapped: { unitID in
                            store.selectedUnitID = unitID
                            store.rightPanelTab = .unitDetail
                        },
                        onMapTappedForHQMove: { worldPos in
                            store.movePlayerHQ(to: worldPos)
                        }
                    )
                    .ignoresSafeArea(edges: [.vertical, .leading])

                    // 上部HUDバー
                    battleTopHUD(engine: engine)
                        .padding(.horizontal, 10)
                        .padding(.top, 6)

                    // 本陣移動モード案内バナー
                    if store.isMovingHQMode {
                        VStack {
                            Spacer()
                            Text("マップ上の移動先をタップして本陣を移動（キャンセルは右パネル）")
                                .font(.caption.bold())
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Color.orange.opacity(0.92), in: Capsule())
                                .foregroundStyle(.black)
                                .padding(.bottom, 12)
                        }
                    }

                    // 決着オーバーレイバナー
                    if let outcome = engine.outcome {
                        VStack {
                            Spacer()
                            HStack(spacing: 14) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(outcomeTitle(outcome))
                                        .font(.headline.bold())
                                    Text("損耗比 自軍 \(Int(outcome.playerShareOfTotalCasualties * 100))% : 敵軍 \(Int((1 - outcome.playerShareOfTotalCasualties) * 100))%（残兵 自 \(outcome.playerRemainingSoldiers) / 敵 \(outcome.enemyRemainingSoldiers)）")
                                        .font(.caption.monospacedDigit())
                                }
                                Button {
                                    store.openPostBattleReview()
                                } label: {
                                    Text("感想戦（神の視点）へ →")
                                        .font(.subheadline.bold())
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(Color.orange, in: RoundedRectangle(cornerRadius: 8))
                                        .foregroundStyle(.black)
                                }
                            }
                            .padding(12)
                            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.orange, lineWidth: 1.5))
                            .padding(.bottom, 14)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // MARK: 右 30%：総司令部パネル（抽象コマンド・部隊詳細・伝令ログ）
                VStack(spacing: 8) {
                    // タブ切替
                    Picker("パネル", selection: $store.rightPanelTab) {
                        ForEach(CommandPanelTab.allCases, id: \.self) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 8)
                    .padding(.top, 8)

                    switch store.rightPanelTab {
                    case .orders:
                        ordersPanel(engine: engine)
                    case .unitDetail:
                        unitDetailPanel(engine: engine)
                    case .logs:
                        logsPanel(engine: engine)
                    }

                    // 下部アクション（感想戦へ・編成へ戻る）
                    HStack(spacing: 6) {
                        Button {
                            store.openPostBattleReview()
                        } label: {
                            Text("感想戦")
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(Color.orange.opacity(0.22), in: RoundedRectangle(cornerRadius: 6))
                        }
                        Button {
                            store.returnToPreparation()
                        } label: {
                            Text("編成へ")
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

    // MARK: - Top HUD

    private func battleTopHUD(engine: SimulationEngine) -> some View {
        let pAlive = engine.units.filter { $0.faction == .player }.map(\.aliveSoldiers).reduce(0, +)
        let eAlive = engine.units.filter { $0.faction == .enemy }.map(\.aliveSoldiers).reduce(0, +)

        return HStack(spacing: 10) {
            // 時刻と天候
            VStack(alignment: .leading, spacing: 1) {
                Text(GameStore.formatClock(minuteFromMidnight: engine.currentMinuteFromMidnight))
                    .font(.subheadline.monospacedDigit().bold())
                Text("\(GameStore.weatherLabel(engine.currentWeather.kind)) / 視界\(Int(engine.currentWeather.visibilityMeters))m")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Divider().frame(height: 24)

            // 兵数バー
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("自 \(pAlive)")
                        .foregroundStyle(.blue)
                    Spacer()
                    Text("敵 \(store.showGodViewInBattleDebug ? "\(eAlive)" : "約\(Int((Double(eAlive)/100.0).rounded())*100)")")
                        .foregroundStyle(.red)
                }
                .font(.caption2.monospacedDigit().bold())
                GeometryReader { g in
                    let total = max(1, pAlive + eAlive)
                    HStack(spacing: 0) {
                        Color.blue.frame(width: g.size.width * CGFloat(pAlive) / CGFloat(total))
                        Color.red
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 6)
            }
            .frame(width: 120)

            Spacer()

            // 一時停止・倍速
            HStack(spacing: 4) {
                Button {
                    store.togglePause()
                } label: {
                    Image(systemName: store.isPaused ? "play.fill" : "pause.fill")
                        .font(.caption.bold())
                        .frame(width: 28, height: 26)
                        .background(Color.orange, in: RoundedRectangle(cornerRadius: 6))
                        .foregroundStyle(.black)
                }

                ForEach([1, 2, 5, 10], id: \.self) { mult in
                    Button {
                        store.setSpeed(mult)
                    } label: {
                        Text("\(mult)x")
                            .font(.caption2.monospacedDigit().bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 5)
                            .background(store.speedMultiplier == mult ? Color.primary.opacity(0.22) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                    }
                }
            }

            // 視界確認用切替（通常は戦場の霧ON）
            Button {
                store.showGodViewInBattleDebug.toggle()
            } label: {
                Image(systemName: store.showGodViewInBattleDebug ? "eye.fill" : "cloud.fog.fill")
                    .font(.caption)
                    .padding(6)
                    .background(store.showGodViewInBattleDebug ? Color.purple.opacity(0.35) : Color.secondary.opacity(0.2), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Orders Panel (抽象コマンド & 使番)

    private func ordersPanel(engine: SimulationEngine) -> some View {
        let playerGroups = engine.groups.filter { $0.faction == .player && !$0.name.contains("本陣") }
        let messengersLeft = engine.availableMessengers[.player] ?? 0

        return VStack(spacing: 6) {
            HStack {
                Label("待機使番: \(messengersLeft)", systemImage: "figure.equestrian.sports")
                    .font(.caption.bold())
                    .foregroundStyle(messengersLeft > 0 ? .orange : .red)
                Spacer()
                Button {
                    store.isMovingHQMode.toggle()
                } label: {
                    Text(store.isMovingHQMode ? "移動中止" : "本陣移動")
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(store.isMovingHQMode ? Color.orange : Color.secondary.opacity(0.25), in: Capsule())
                        .foregroundStyle(store.isMovingHQMode ? .black : .primary)
                }
            }
            .padding(.horizontal, 8)

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(playerGroups) { group in
                        let isSelected = store.selectedGroupID == group.id
                        VStack(alignment: .leading, spacing: 6) {
                            Button {
                                store.selectedGroupID = isSelected ? nil : group.id
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(group.name)
                                            .font(.caption.bold())
                                        Text(group.isDirectlyLedBySupreme ? "総司令官直轄" : (group.leader?.spec.name ?? "集団長"))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(GameStore.orderShortLabel(group.currentOrder))
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.blue.opacity(0.22), in: Capsule())
                                }
                            }
                            .buttonStyle(.plain)

                            if isSelected {
                                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                                    cmdButton("前進攻勢", groupID: group.id, order: .advance(sectorID: nil, stance: .advanceAttack, target: .nearestEnemy))
                                    cmdButton("守備維持", groupID: group.id, order: .holdLine(sectorID: nil))
                                    cmdButton("左翼迂回", groupID: group.id, order: .flank(side: .left, target: .exposedFlank))
                                    cmdButton("右翼迂回", groupID: group.id, order: .flank(side: .right, target: .exposedFlank))
                                    cmdButton("突撃", groupID: group.id, order: .advance(sectorID: nil, stance: .allOutCharge, target: .nearestEnemy))
                                    cmdButton("計画後退", groupID: group.id, order: .withdraw)
                                    cmdButton("再編", groupID: group.id, order: .rally)
                                    Button {
                                        store.dispatchRecon(to: group.id)
                                    } label: {
                                        Text("使番偵察")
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

    // MARK: - Unit Detail Panel

    private func unitDetailPanel(engine: SimulationEngine) -> some View {
        let visibleIDs = store.showGodViewInBattleDebug ? Set(engine.units.map(\.id)) : engine.visibleUnitIDsFromHQ(for: .player)
        return ScrollView {
            if let uid = store.selectedUnitID, let unit = engine.units.first(where: { $0.id == uid }) {
                let isVisible = visibleIDs.contains(unit.id)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(unit.name)
                            .font(.subheadline.bold())
                        Spacer()
                        Text(unit.faction == .player ? "自軍" : "敵軍")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(unit.faction == .player ? Color.blue.opacity(0.25) : Color.red.opacity(0.25), in: Capsule())
                    }

                    if !isVisible && unit.faction == .enemy {
                        Text("本陣からの視界外（戦場の霧）です。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        detailRow("兵種", unit.archetype.displayName)
                        detailRow("現在兵数", "\(unit.aliveSoldiers) / \(unit.initialSoldiers) 名")
                        detailRow("士気 / 状態", "\(Int(unit.morale * 100))% (\(unit.routingState.rawValue))")
                        detailRow("命令発揮率", "\(Int(unit.commandEfficiency * 100))%")
                        detailRow("訓練期間", "\(unit.effectiveTrainingMonths) ヶ月")
                        detailRow("下士官残数", "\(unit.aliveSubOfficerCount) / \(unit.requiredSubOfficerCount)")
                        detailRow("士官", unit.officer.isAlive ? "健在" : "戦死")
                        if unit.archetype.rangedWeapon != nil {
                            detailRow("残弾薬", "\(unit.remainingAmmo)")
                        }
                        detailRow("疲労度", "\(Int(unit.fatigue * 100))%")
                    }
                }
                .padding(10)
            } else {
                Text("マップ上の部隊をタップして詳細を表示")
                    .font(.caption)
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

    // MARK: - Logs Panel

    private func logsPanel(engine: SimulationEngine) -> some View {
        let filtered = engine.events.filter { store.showGodViewInBattleDebug || $0.visibleToPlayerAtTime }.reversed()
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(Array(filtered.prefix(40))) { ev in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(GameStore.formatClock(minuteFromMidnight: ev.minuteFromMidnight))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(ev.summary)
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

    private func outcomeTitle(_ outcome: BattleOutcome) -> String {
        switch outcome.winner {
        case .player: return "勝利！（\(outcome.reason.rawValue)）"
        case .enemy:  return "敗北（\(outcome.reason.rawValue)）"
        case nil:     return "引き分け（\(outcome.reason.rawValue)）"
        }
    }
}
