import Charts
import PompeiusCore
import SwiftUI

/// 画面③：感想戦画面（霧なし神の視点リプレイ ＋ Swift Charts 推移グラフ ＋ 全真相ログ ＋ AI参謀講評用JSON）
struct PostBattleReviewView: View {
    @Bindable var store: GameStore
    @State private var showJSONSheet = false

    var body: some View {
        if let rec = store.recording, let engine = store.engine {
            let safeIdx = min(max(0, store.reviewFrameIndex), max(0, rec.snapshots.count - 1))
            let currentSnap = rec.snapshots.isEmpty ? nil : rec.snapshots[safeIdx]
            let unitMeta = Dictionary(uniqueKeysWithValues: engine.units.map { ($0.id, ($0.archetype.category, $0.containsSupremeCommander)) })

            HStack(spacing: 10) {
                // MARK: 左 62%：霧なし神の視点リプレイ ＋ Swift Charts 推移グラフ
                VStack(spacing: 8) {
                    // 霧なしマップリプレイ
                    ZStack(alignment: .topLeading) {
                        TacticalMapView(
                            mapData: engine.scenario.mapData,
                            liveEngine: nil,
                            selectedUnitID: nil,
                            godView: true,
                            isHQMoveMode: false,
                            tickVersion: safeIdx,
                            reviewSnapshot: currentSnap,
                            reviewUnitMeta: unitMeta
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10))

                        if let snap = currentSnap {
                            Text("感想戦リプレイ（神の視点） \(GameStore.formatClock(minuteFromMidnight: snap.minuteFromMidnight))")
                                .font(.caption2.monospacedDigit().bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(.ultraThickMaterial, in: Capsule())
                                .padding(8)
                        }
                    }
                    .frame(maxHeight: .infinity)

                    // リプレイ・シークバー
                    HStack(spacing: 10) {
                        Button {
                            store.toggleReviewPlayback()
                        } label: {
                            Image(systemName: store.isReviewPlaying ? "pause.fill" : "play.fill")
                                .font(.caption.bold())
                                .frame(width: 30, height: 26)
                                .background(Color.orange, in: RoundedRectangle(cornerRadius: 6))
                                .foregroundStyle(.black)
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

                    // Swift Charts：時系列 兵数推移グラフ
                    VStack(alignment: .leading, spacing: 4) {
                        Text("兵数推移（青：自軍残兵 / 赤：敵軍残兵 / 縦線：現在リプレイ時刻）")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Chart {
                            ForEach(rec.snapshots, id: \.tick) { snap in
                                LineMark(
                                    x: .value("時刻", snap.minuteFromMidnight),
                                    y: .value("兵数", snap.playerAliveSoldiers),
                                    series: .value("陣営", "自軍")
                                )
                                .foregroundStyle(.blue)

                                LineMark(
                                    x: .value("時刻", snap.minuteFromMidnight),
                                    y: .value("兵数", snap.enemyAliveSoldiers),
                                    series: .value("陣営", "敵軍")
                                )
                                .foregroundStyle(.red)
                            }
                            if let snap = currentSnap {
                                RuleMark(x: .value("現在", snap.minuteFromMidnight))
                                    .foregroundStyle(.orange)
                                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            }
                        }
                        .chartXAxis {
                            AxisMarks(values: .automatic(desiredCount: 5)) { value in
                                if let min = value.as(Int.self) {
                                    AxisValueLabel(GameStore.formatClock(minuteFromMidnight: min))
                                }
                            }
                        }
                        .frame(height: 92)
                    }
                    .padding(8)
                    .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                }

                // MARK: 右 38%：戦果サマリー ＋ 全真相イベント年表 ＋ JSONエクスポート
                VStack(alignment: .leading, spacing: 8) {
                    // 勝敗＆損耗比サマリー
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(rec.outcome.winner == .player ? "戦果：勝利" : (rec.outcome.winner == .enemy ? "戦果：敗北" : "戦果：引き分け"))
                                .font(.headline.bold())
                                .foregroundStyle(rec.outcome.winner == .player ? .green : (rec.outcome.winner == .enemy ? .red : .orange))
                            Spacer()
                            Text("損耗比 自\(Int(rec.outcome.playerShareOfTotalCasualties * 100)) : 敵\(Int((1 - rec.outcome.playerShareOfTotalCasualties) * 100))")
                                .font(.caption.monospacedDigit().bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.orange.opacity(0.22), in: Capsule())
                        }
                        Text("自軍損耗: -\(rec.outcome.playerCasualties)名（残 \(rec.outcome.playerRemainingSoldiers)） / 敵軍損耗: -\(rec.outcome.enemyCasualties)名（残 \(rec.outcome.enemyRemainingSoldiers)）")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 8))

                    HStack {
                        Text("全真相ログ（霧の裏側も開示）")
                            .font(.caption.bold())
                        Spacer()
                        Toggle("重要のみ", isOn: $store.showOnlyMajorLogs)
                            .font(.caption2)
                            .fixedSize()
                    }

                    // イベント年表
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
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
                                            Text("戦闘中は視界外 / 内部判定")
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(.purple)
                                        }
                                        Text(ev.summary)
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

                    // 下部ボタン（JSON確認・編成へ戻る）
                    HStack(spacing: 8) {
                        Button {
                            showJSONSheet = true
                        } label: {
                            Label("AI講評JSON", systemImage: "doc.text.magnifyingglass")
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(Color.purple.opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
                        }

                        Button {
                            store.returnToPreparation(randomizeSeed: true)
                        } label: {
                            Text("編成を変えて再戦")
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(Color.orange, in: RoundedRectangle(cornerRadius: 8))
                                .foregroundStyle(.black)
                        }
                    }
                }
                .frame(width: 272)
                .padding(8)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(10)
            .sheet(isPresented: $showJSONSheet) {
                NavigationStack {
                    ScrollView {
                        Text(store.exportRecordingJSON())
                            .font(.system(size: 10, design: .monospaced))
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .navigationTitle("AI参謀講評用 BattleRecording JSON")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("閉じる") { showJSONSheet = false }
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
