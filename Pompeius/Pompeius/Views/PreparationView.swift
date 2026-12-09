import PompeiusCore
import SwiftUI

/// 画面①：事前編成・布陣画面（実iPhone横画面 844x390pt に最適化した2カラム構成）
struct PreparationView: View {
    @Bindable var store: GameStore

    var body: some View {
        let scenario = store.currentScenario
        let budget = store.budgetEvaluation
        let labels = scenario.eraCatalog.rankLabels

        HStack(spacing: 10) {
            // MARK: 左カラム（コンパクト設計＋下部「出撃ボタン」常時固定）
            VStack(alignment: .leading, spacing: 6) {
                // ヘッダー（1行）
                HStack(spacing: 6) {
                    Text("POMPEIUS")
                        .font(.subheadline.weight(.black))
                        .foregroundStyle(.orange)
                    Spacer(minLength: 4)
                    Picker("シナリオ", selection: Binding(
                        get: { store.selectedScenarioIndex },
                        set: { store.selectScenario(index: $0) }
                    )) {
                        ForEach(store.scenarios.indices, id: \.self) { idx in
                            Text(store.scenarios[idx].title).tag(idx)
                        }
                    }
                    .pickerStyle(.menu)
                    .controlSize(.mini)
                    .tint(.primary)
                }

                // 中央は小画面でも絶対に溢れないようスクロール可能に
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 7) {
                        // 初期配置ミニプレビュー
                        MiniDeploymentPreview(
                            map: scenario.mapData,
                            hqGuard: store.hqGuardDraft,
                            groups: store.groupDrafts,
                            enemyPreset: scenario.enemyPreset
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: 86)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.secondary.opacity(0.35), lineWidth: 1))

                        // 初期陣形プリセット（6ボタン横並びコンパクト）
                        VStack(alignment: .leading, spacing: 3) {
                            Text("初期陣形")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 4) {
                                ForEach(FormationPreset.allCases, id: \.self) { preset in
                                    Button {
                                        store.applyFormation(preset)
                                    } label: {
                                        Text(GameStore.formationLabel(preset))
                                            .font(.caption2.bold())
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 5)
                                            .background(store.selectedFormation == preset ? Color.orange : Color.secondary.opacity(0.2))
                                            .foregroundStyle(store.selectedFormation == preset ? .black : .primary)
                                            .clipShape(RoundedRectangle(cornerRadius: 5))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        // 予算ゲージと内訳
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text("編成予算")
                                    .font(.caption2.bold())
                                Spacer()
                                Text("\(budget.totalCost) / \(budget.budgetLimit) pt")
                                    .font(.caption2.monospacedDigit().bold())
                                    .foregroundStyle(budget.isWithinBudget ? .green : .red)
                            }
                            ProgressView(value: min(1.0, Double(budget.totalCost) / Double(max(1, budget.budgetLimit))))
                                .tint(budget.isWithinBudget ? .orange : .red)
                            Text("兵:\(budget.soldierCost) 指揮:\(budget.commanderCost) 訓練:\(budget.trainingCost) 使番:\(budget.messengerCost)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .padding(7)
                        .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 7))

                        // 本陣親衛隊＆使番数
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("本陣護衛: \(store.hqGuardDraft.soldiers)名")
                                    .font(.caption2.bold())
                                Slider(value: Binding(
                                    get: { Double(store.hqGuardDraft.soldiers) },
                                    set: { store.hqGuardDraft.soldiers = Int($0) }
                                ), in: 150...500, step: 50)
                                .tint(.orange)
                            }
                            VStack(alignment: .trailing, spacing: 1) {
                                Text("使番: \(store.messengerCount)名")
                                    .font(.caption2.bold())
                                Stepper("", value: $store.messengerCount, in: 2...8)
                                    .labelsHidden()
                                    .controlSize(.mini)
                            }
                        }
                    }
                }

                // 下部固定：出撃ボタン（どのiPhoneサイズでも常に見える）
                Button {
                    store.startBattle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "flag.fill")
                        Text(budget.isWithinBudget ? "この編成で開戦（出撃）" : "予算超過のため出撃不可")
                            .font(.caption.bold())
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(budget.isWithinBudget ? Color.orange : Color.gray.opacity(0.4))
                    .foregroundStyle(budget.isWithinBudget ? .black : .secondary)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .disabled(!budget.isWithinBudget)
            }
            .frame(width: 285)
            .padding(9)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))

            // MARK: 右カラム（各戦術集団の兵種・兵数・訓練期間・下士官・直轄編集）
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("\(labels.groupLeader) 編成")
                        .font(.caption.bold())
                        .lineLimit(1)
                    Spacer()
                    if store.directCommandCount >= 2 {
                        Label("直轄過多(\(store.directCommandCount))", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2.bold())
                            .foregroundStyle(.yellow)
                    } else {
                        Text("兵種・兵数・訓練・下士官を調整")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                ScrollView {
                    VStack(spacing: 8) {
                        ForEach($store.groupDrafts) { $group in
                            GroupDraftCard(
                                group: $group,
                                catalog: scenario.eraCatalog
                            )
                        }
                    }
                    .padding(.trailing, 2)
                }
            }
            .padding(9)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color(uiColor: .systemBackground))
    }
}

private struct GroupDraftCard: View {
    @Binding var group: EditableGroupDraft
    let catalog: EraRosterCatalog

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // 集団ヘッダー（1行に綺麗に収める）
            HStack(spacing: 6) {
                Text(group.name)
                    .font(.caption.bold())
                    .lineLimit(1)

                if !group.isDirectlyLedBySupreme, let leader = group.leader {
                    Text("\(leader.name)・忠誠\(Int(leader.loyalty * 100))%")
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(leader.loyalty < 0.45 ? Color.red.opacity(0.25) : Color.blue.opacity(0.2))
                        .foregroundStyle(leader.loyalty < 0.45 ? .red : .primary)
                        .clipShape(Capsule())
                }

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Text("直轄")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Toggle("", isOn: $group.isDirectlyLedBySupreme)
                        .labelsHidden()
                        .scaleEffect(0.78)
                        .frame(width: 40)
                }
            }

            ForEach($group.units) { $unit in
                VStack(alignment: .leading, spacing: 5) {
                    // 1段目：部隊名 ＋ 兵種ピッカー
                    HStack {
                        Text(unit.name)
                            .font(.caption2.bold())
                            .lineLimit(1)
                        Spacer()
                        Picker("兵種", selection: $unit.archetypeID) {
                            ForEach(catalog.archetypes) { arch in
                                Text(arch.displayName).tag(arch.id)
                            }
                        }
                        .pickerStyle(.menu)
                        .controlSize(.mini)
                    }

                    // 2段目：兵数スライダー ＋ 訓練スライダー（十分な幅を確保）
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("兵数: \(unit.soldiers)名")
                                .font(.caption2.monospacedDigit())
                            Slider(value: Binding(
                                get: { Double(unit.soldiers) },
                                set: { unit.soldiers = Int($0) }
                            ), in: 150...700, step: 25)
                            .controlSize(.mini)
                        }

                        VStack(alignment: .leading, spacing: 1) {
                            Text("訓練: \(unit.trainingMonths)ヶ月")
                                .font(.caption2.monospacedDigit())
                            Slider(value: Binding(
                                get: { Double(unit.trainingMonths) },
                                set: { unit.trainingMonths = Int($0) }
                            ), in: 0...36, step: 2)
                            .controlSize(.mini)
                        }
                    }

                    // 3段目：下士官充足ステッパー
                    HStack {
                        Text("下士官充足（\(catalog.rankLabels.nco)）: \(unit.ncoCount) / \(unit.requiredNCOs)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Stepper("", value: $unit.ncoCount, in: 1...unit.requiredNCOs)
                            .labelsHidden()
                            .controlSize(.mini)
                    }
                }
                .padding(7)
                .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 7))
            }
        }
        .padding(8)
        .background(Color(uiColor: .systemBackground).opacity(0.65), in: RoundedRectangle(cornerRadius: 9))
    }
}

/// 事前編成画面に表示する軽量な戦場・初期配置プレビュー
private struct MiniDeploymentPreview: View {
    let map: BattlefieldMapData
    let hqGuard: EditableUnitDraft
    let groups: [EditableGroupDraft]
    let enemyPreset: ArmyBuildPlan

    var body: some View {
        let baseImage = MapTextureRenderer.renderParchmentMap(map: map, pixelsPerCell: 2)
        GeometryReader { geo in
            ZStack {
                Image(uiImage: baseImage)
                    .resizable()
                    .scaledToFill()

                dot(at: hqGuard.position, in: geo.size, color: .yellow, size: 7)

                ForEach(groups) { g in
                    ForEach(g.units) { u in
                        dot(at: u.position, in: geo.size, color: .blue, size: 5.5)
                    }
                }

                ForEach(enemyPreset.groups) { g in
                    ForEach(g.units) { u in
                        dot(at: u.initialPosition, in: geo.size, color: .red.opacity(0.78), size: 5.5)
                    }
                }
            }
        }
    }

    private func dot(at pos: Vec2, in size: CGSize, color: Color, size d: CGFloat) -> some View {
        Circle()
            .fill(color)
            .overlay(Circle().stroke(.white, lineWidth: 1))
            .frame(width: d, height: d)
            .position(
                x: CGFloat(pos.x / map.widthMeters) * size.width,
                y: CGFloat(pos.y / map.heightMeters) * size.height
            )
    }
}
