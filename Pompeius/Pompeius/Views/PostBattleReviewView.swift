import Charts
import PompeiusCore
import SwiftUI

/// 画面③：After-Action Report (AAR / 感想戦) — 0.25x〜2xスロー再生・コマ送り・X軸適正化グラフ・規模切替
struct PostBattleReviewView: View {
    @Bindable var store: GameStore
    @State private var showJSONSheet = false

    var body: some View {
        if let rec = store.recording, let engine = store.engine {
            let s = store.strings
            let groupNums = store.playerGroupNumberMap()
            let safeIdx = min(max(0, store.reviewFrameIndex), max(0, rec.snapshots.count - 1))
            let currentSnap = rec.snapshots.isEmpty ? nil : rec.snapshots[safeIdx]
            let unitMeta = Dictionary(uniqueKeysWithValues: engine.units.map { u in
                (u.id, (u.archetype.category, u.containsSupremeCommander, u.faction == .player ? groupNums[u.groupID] : nil))
            })

            // グラフX軸を合戦の実際の開始〜終了時刻にピッタリ合わせる（00:00からの潰れを修正）
            let minTick = rec.snapshots.first?.tick ?? 0
            let maxTick = max(minTick + 4, rec.snapshots.last?.tick ?? (minTick + 4))
            let dayStartMin = engine.scenario.dayStartMinute

            HStack(spacing: 10) {
                // MARK: 左 63%：霧なし神の視点リプレイ ＋ スロー再生バー ＋ Swift Charts
                VStack(spacing: 8) {
                    ZStack {
                        TacticalMapView(
                            mapData: engine.scenario.mapData,
                            liveEngine: nil,
                            selectedUnitID: nil,
                            selectedGroupID: nil,
                            groupNumbers: groupNums,
                            unitDisplayScale: store.unitDisplayScale,
                            godView: true,
                            isHQMoveMode: false,
                            tickVersion: safeIdx,
                            reviewSnapshot: currentSnap,
                            reviewUnitMeta: unitMeta
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10))

                        VStack {
                            HStack {
                                if let snap = currentSnap {
                                    Text("\(s.t("AAR Replay (God View)", "感想戦リプレイ（神の視点）")) · \(GameStore.formatClock(minuteFromMidnight: snap.minuteFromMidnight))")
                                        .font(.caption2.monospacedDigit().bold())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Color.black.opacity(0.74), in: Capsule())
                                }
                                Spacer()
                                Button {
                                    store.unitDisplayScale = (store.unitDisplayScale == .emphasized) ? .realScale : .emphasized
                                } label: {
                                    Text(store.unitDisplayScale == .emphasized ? s.t("Scaled", "規模強調") : s.t("Real", "実寸"))
                                        .font(.caption2.bold())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.black.opacity(0.74), in: Capsule())
                                }
                            }
                            Spacer()
                        }
                        .padding(8)
                    }
                    .frame(maxHeight: .infinity)

                    // リプレイ操作バー（0.25x / 0.5x / 1x / 2x ＋ コマ送り ＋ シークバー）
                    HStack(spacing: 6) {
                        Button {
                            store.toggleReviewPlayback()
                        } label: {
                            Image(systemName: store.isReviewPlaying ? "pause.fill" : "play.fill")
                                .font(.caption.bold())
                                .frame(width: 28, height: 26)
                                .background(Color.orange, in: RoundedRectangle(cornerRadius: 6))
                                .foregroundStyle(.black)
                        }

                        // コマ送り（-30秒 / +30秒）
                        Button {
                            store.stepReviewFrame(-1)
                        } label: {
                            Image(systemName: "backward.frame.fill")
                                .font(.caption2)
                                .frame(width: 24, height: 24)
                                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 5))
                        }
                        Button {
                            store.stepReviewFrame(1)
                        } label: {
                            Image(systemName: "forward.frame.fill")
                                .font(.caption2)
                                .frame(width: 24, height: 24)
                                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 5))
                        }

                        // 0.25x / 0.5x / 1x / 2x 速度切替
                        HStack(spacing: 2) {
                            ForEach([0.25, 0.5, 1.0, 2.0], id: \.self) { spd in
                                Button {
                                    store.setReviewSpeed(spd)
                                } label: {
                                    Text(spd == 1.0 ? "1x" : (spd == 2.0 ? "2x" : String(format: "%.2gx", spd)))
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 5)
                                        .background(abs(store.reviewSpeedMultiplier - spd) < 0.01 ? Color.orange : Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 5))
                                        .foregroundStyle(abs(store.reviewSpeedMultiplier - spd) < 0.01 ? .black : .primary)
                                }
                            }
                        }

                        if rec.snapshots.count > 1 {
                            Slider(
                                value: Binding(
                                    get: { Double(store.reviewFrameIndex) },
                                    set: { store.reviewFrameIndex = Int($0) }
                                ),
                                in: 0...Double(rec.snapshots.count - 1),
                                step: 1
                            )
                            .tint(.orange)
                        }
                    }

                    // Swift Charts：合戦時間帯にジャストフィットする推移グラフ
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.t("Strength Timeline (Blue: Friendly / Red: Enemy)", "兵数推移（青：自軍残兵 / 赤：敵軍残兵 / 縦線：現在時刻）"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Chart {
                            ForEach(rec.snapshots, id: \.tick) { snap in
                                LineMark(
                                    x: .value("Tick", snap.tick),
                                    y: .value("Strength", snap.playerAliveSoldiers),
                                    series: .value("Faction", "Friendly")
                                )
                                .foregroundStyle(.blue)
                                .lineStyle(StrokeStyle(lineWidth: 2.0))

                                LineMark(
                                    x: .value("Tick", snap.tick),
                                    y: .value("Strength", snap.enemyAliveSoldiers),
                                    series: .value("Faction", "Enemy")
                                )
                                .foregroundStyle(.red)
                                .lineStyle(StrokeStyle(lineWidth: 2.0))
                            }
                            if let snap = currentSnap {
                                RuleMark(x: .value("Current", snap.tick))
                                    .foregroundStyle(.orange)
                                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            }
                        }
                        .chartXScale(domain: minTick...maxTick)
                        .chartXAxis {
                            AxisMarks(values: .automatic(desiredCount: 5)) { value in
                                if let t = value.as(Int.self) {
                                    let minFromMidnight = dayStartMin + (t / 4)
                                    AxisValueLabel(GameStore.formatClock(minuteFromMidnight: minFromMidnight))
                                }
                            }
                        }
                        .frame(height: 88)
                    }
                    .padding(8)
                    .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                }

                // MARK: 右 37%：AAR戦果サマリー ＋ 全真相イベント年表 ＋ JSONエクスポート
                VStack(alignment: .leading, spacing: 7) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(s.outcomeHeadline(rec.outcome))
                                .font(.subheadline.bold())
                                .foregroundStyle(rec.outcome.winner == .player ? .green : (rec.outcome.winner == .enemy ? .red : .orange))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Spacer()
                            Text("\(Int(rec.outcome.playerShareOfTotalCasualties * 100)) : \(Int((1 - rec.outcome.playerShareOfTotalCasualties) * 100))")
                                .font(.caption.monospacedDigit().bold())
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.22), in: Capsule())
                        }
                        Text(s.t(
                            "Losses: Friendly -\(rec.outcome.playerCasualties) (\(rec.outcome.playerRemainingSoldiers) left) · Enemy -\(rec.outcome.enemyCasualties) (\(rec.outcome.enemyRemainingSoldiers) left)",
                            "損耗 自 -\(rec.outcome.playerCasualties)（残\(rec.outcome.playerRemainingSoldiers)） / 敵 -\(rec.outcome.enemyCasualties)（残\(rec.outcome.enemyRemainingSoldiers)）"
                        ))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 8))

                    HStack {
                        Text(s.t("After-Action Report (Full Log)", "感想戦（全真相ログ）"))
                            .font(.caption.bold())
                        Spacer()
                        Toggle(s.t("Key Only", "重要のみ"), isOn: $store.showOnlyMajorLogs)
                            .font(.caption2)
                            .fixedSize()
                    }

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 5) {
                            let filtered = rec.events.filter { ev in
                                !store.showOnlyMajorLogs || isMajorEvent(ev.kind)
                            }
                            ForEach(filtered) { ev in
                                HStack(alignment: .top, spacing: 6) {
                                    Text(GameStore.formatClock(minuteFromMidnight: ev.minuteFromMidnight))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        if !ev.visibleToPlayerAtTime {
                                            Text(s.t("Hidden during battle (Fog / Internal)", "戦闘中は視界外 / 内部判定"))
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(.purple)
                                        }
                                        Text(s.formatEvent(ev, units: engine.units))
                                            .font(.caption2)
                                    }
                                }
                                .padding(6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    (ev.kind == .groupBetrayal || ev.kind == .flankAttack || ev.kind == .rearAttack || ev.kind == .unitRouted)
                                    ? Color.red.opacity(0.12)
                                    : Color(uiColor: .tertiarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                            }
                        }
                    }

                    HStack(spacing: 6) {
                        Button {
                            showJSONSheet = true
                        } label: {
                            Label(s.t("AAR JSON", "AI講評JSON"), systemImage: "doc.text.magnifyingglass")
                                .font(.caption2.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(Color.purple.opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
                        }

                        Button {
                            store.returnToPreparation(randomizeSeed: true)
                        } label: {
                            Text(s.t("Re-build & Retry", "編成を変えて再戦"))
                                .font(.caption2.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(Color.orange, in: RoundedRectangle(cornerRadius: 8))
                                .foregroundStyle(.black)
                        }
                    }
                }
                .frame(width: 274)
                .padding(8)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(8)
            .sheet(isPresented: $showJSONSheet) {
                NavigationStack {
                    ScrollView {
                        Text(store.exportRecordingJSON())
                            .font(.system(size: 10, design: .monospaced))
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .navigationTitle(s.t("AAR Telemetry JSON (for AI Staff)", "AI参謀講評用 AAR JSON"))
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(s.t("Close", "閉じる")) { showJSONSheet = false }
                        }
                    }
                }
            }
        }
    }

    private func isMajorEvent(_ kind: BattleEventKind) -> Bool {
        switch kind {
        case .battleStarted, .battleEnded, .flankAttack, .rearAttack,
             .officerKilled, .supremeCommanderKilled, .unitRouted,
             .routingContagion, .groupBetrayal, .orderDelayed,
             .orderIgnored, .orderMisunderstood, .messengerIntercepted:
            return true
        default:
            return false
        }
    }
}
