import PompeiusCore
import SwiftUI

/// 画面①：コーヒーを飲みながらじっくり考える「5ステップ作戦会議」画面
/// Step 1: 戦場・敵偵察＆先着主導権 / Step 2: 軍備・予算 / Step 3: 軍団編制・将官指名 / Step 4: 布陣・陣形＆初期作戦 / Step 5: 最終確認
struct PreparationView: View {
    @Bindable var store: GameStore

    var body: some View {
        let s = store.strings
        let budget = store.budgetEvaluation

        VStack(spacing: 7) {
            // MARK: 全ステップ共通スリム上部バー
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Text("POMPEIUS")
                        .font(.caption.weight(.black))
                        .foregroundStyle(.orange)

                    Menu {
                        ForEach(AppLanguageSetting.allCases) { opt in
                            Button {
                                store.languageSetting = opt
                            } label: {
                                HStack {
                                    Text(opt.displayName)
                                    if store.languageSetting == opt {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "globe")
                            .font(.caption2.bold())
                            .padding(5)
                            .background(Color.secondary.opacity(0.2), in: Circle())
                    }
                    .tint(.primary)
                }

                Spacer(minLength: 2)

                // 5ステップ切替ピル（タップ＆左右スワイプ連動）
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        stepTabButton(step: 1, title: s.step1Title, hasAlert: false)
                        stepTabButton(step: 2, title: s.step2Title, hasAlert: !budget.isWithinBudget)
                        stepTabButton(step: 3, title: s.step3Title, hasAlert: store.hasUnassignedLeader)
                        stepTabButton(step: 4, title: s.step4Title, hasAlert: false)
                        stepTabButton(step: 5, title: s.step5Title, hasAlert: !store.canLaunchBattle)
                    }
                    .padding(3)
                    .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
                }

                Spacer(minLength: 2)

                HStack(spacing: 6) {
                    Text("\(budget.totalCost)/\(budget.budgetLimit)")
                        .font(.caption2.monospacedDigit().bold())
                        .foregroundStyle(budget.isWithinBudget ? .green : .red)

                    Button {
                        if store.prepStep < 5 {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                store.prepStep += 1
                            }
                        } else {
                            store.startBattle()
                        }
                    } label: {
                        Text(store.prepStep < 5 ? s.nextLabel : s.startBattleShort)
                            .font(.caption2.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background((store.prepStep < 5 || store.canLaunchBattle) ? Color.orange : Color.gray.opacity(0.4), in: RoundedRectangle(cornerRadius: 7))
                            .foregroundStyle((store.prepStep < 5 || store.canLaunchBattle) ? .black : .secondary)
                    }
                    .disabled(store.prepStep == 5 && !store.canLaunchBattle)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))

            // MARK: 左右スワイプ対応の5ステップ本体
            TabView(selection: $store.prepStep) {
                step1IntelAndTerrainView.tag(1)
                step2ForcesAndBudgetView.tag(2)
                step3CommandAndLeadersView.tag(3)
                step4DeployAndOrdersView.tag(4)
                step5FinalBriefingView.tag(5)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color(uiColor: .systemBackground))
    }

    private func stepTabButton(step: Int, title: String, hasAlert: Bool) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                store.prepStep = step
            }
        } label: {
            HStack(spacing: 3) {
                Text(title)
                    .font(.system(size: 10.5, weight: .bold))
                    .lineLimit(1)
                if hasAlert {
                    Circle().fill(.red).frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(store.prepStep == step ? Color.orange : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(store.prepStep == step ? .black : .secondary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step 1：戦場・敵偵察ブリーフィング & 先着主導権

    private var step1IntelAndTerrainView: some View {
        let scenario = store.currentScenario
        let s = store.strings
        let showEnemyOnMap = scenario.deploymentInitiative == .enemyDeployedFirst

        return HStack(spacing: 10) {
            // 左 62%：大きな古地図（敵が先着布陣済みなら敵位置表示、自軍先着なら霧で敵位置不明）
            ZStack {
                MiniDeploymentPreview(
                    map: scenario.mapData,
                    hqGuard: store.hqGuardDraft,
                    groups: store.groupDrafts,
                    enemyPreset: scenario.enemyPreset,
                    showEnemyPositions: showEnemyOnMap,
                    displayScale: store.unitDisplayScale
                )
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.35), lineWidth: 1))

                VStack {
                    HStack {
                        Label(
                            showEnemyOnMap
                                ? s.t("Enemy Deployed First (Visible)", "敵が先着布陣済み（布陣確認可）")
                                : s.t("Player Initiative (Enemy Hidden Until Contact)", "自軍が先着主導権（敵配置は霧で不明）"),
                            systemImage: showEnemyOnMap ? "eye.fill" : "cloud.fog.fill"
                        )
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(showEnemyOnMap ? Color.red.opacity(0.78) : Color.blue.opacity(0.78), in: Capsule())
                        Spacer()
                    }
                    Spacer()
                    HStack {
                        Text("\(Int(scenario.mapData.widthMeters))m × \(Int(scenario.mapData.heightMeters))m · \(GameStore.formatClock(minuteFromMidnight: scenario.dayStartMinute))–\(GameStore.formatClock(minuteFromMidnight: scenario.sunsetMinute))")
                            .font(.caption2.monospacedDigit().bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.74), in: Capsule())
                        Spacer()
                    }
                }
                .padding(8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // 右 38%：シナリオ選択・敵偵察報告・天候予報タイムライン
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.t("Scenario Package", "シナリオ選択"))
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                        Picker("Scenario", selection: Binding(
                            get: { store.selectedScenarioIndex },
                            set: { store.selectScenario(index: $0) }
                        )) {
                            ForEach(store.scenarios.indices, id: \.self) { idx in
                                Text(s.scenarioShortTitle(store.scenarios[idx])).tag(idx)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
                    }

                    // 敵偵察レポート（ざっくり推定規模＋確認兵種）
                    if let recon = scenario.enemyReconReport {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(s.t("Scout Intelligence Report", "斥候による事前偵察報告"), systemImage: "binoculars.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.orange)

                            HStack {
                                Text(s.t("Est. Enemy Strength", "敵推定兵力"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(recon.estimatedMinSoldiers) – \(recon.estimatedMaxSoldiers)\(s.t(" men", " 名"))")
                                    .font(.caption.monospacedDigit().bold())
                                    .foregroundStyle(.red)
                            }

                            HStack(spacing: 4) {
                                ForEach(recon.observedCategories, id: \.self) { cat in
                                    Text(s.categoryShortName(cat))
                                        .font(.system(size: 10, weight: .bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.red.opacity(0.18), in: Capsule())
                                }
                            }

                            Text(s.isEN ? recon.intelNoteEN : recon.intelNoteJA)
                                .font(.caption2)
                                .foregroundStyle(.primary.opacity(0.9))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(9)
                        .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 9))
                    }

                    // 天候予報タイムライン（戦端を開くタイミングの判断材料）
                    VStack(alignment: .leading, spacing: 6) {
                        Label(s.t("Weather Forecast (Plan Engagement Timing)", "天候予報（開戦合図の判断材料）"), systemImage: "sun.max.fill")
                            .font(.caption.bold())
                            .foregroundStyle(.cyan)
                        ForEach(scenario.weatherTimeline, id: \.minuteFromMidnight) { kf in
                            HStack {
                                Text(GameStore.formatClock(minuteFromMidnight: kf.minuteFromMidnight))
                                    .font(.caption2.monospacedDigit().bold())
                                Text(s.weatherName(kf.kind))
                                    .font(.caption2.bold())
                                Spacer()
                                Text("\(s.t("Vis", "視界")) \(Int(kf.visibilityMeters))m")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(9)
                    .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 9))
                }
            }
            .frame(width: 280)
            .padding(10)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    // MARK: - Step 2：軍備・予算（遠征前の戦力・訓練・下士官・本陣設計）

    private var step2ForcesAndBudgetView: some View {
        let scenario = store.currentScenario
        let s = store.strings

        return HStack(spacing: 10) {
            // 左：第1層（総司令部・本陣）＋ 第2層（前線軍団）リスト
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Text(s.t("TIER 1 · SUPREME HQ", "第1層：総司令部（本陣・使番）"))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 4)

                    let isHQSel = store.selectedEditRosterIndex == -1
                    Button {
                        store.selectedEditRosterIndex = -1
                    } label: {
                        HStack {
                            Image(systemName: "crown.fill").font(.caption2).foregroundStyle(.yellow)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.t("HQ Guard & Messengers", "本陣親衛隊・使番"))
                                    .font(.caption.bold())
                                Text("\(store.hqGuardDraft.soldiers)\(s.t(" men", "名")) / \(s.t("Msg", "使番")) \(store.messengerCount)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(9)
                        .background(isHQSel ? Color.orange.opacity(0.22) : Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(isHQSel ? Color.orange : Color.yellow.opacity(0.35), lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)

                    Text(s.t("TIER 2 · UNIT ROSTER", "第2層：各軍団の部隊戦力"))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .padding(.top, 4)

                    ForEach(store.groupDrafts.indices, id: \.self) { idx in
                        let g = store.groupDrafts[idx]
                        let isSel = store.selectedEditRosterIndex == idx
                        Button {
                            store.selectedEditRosterIndex = idx
                        } label: {
                            HStack(spacing: 6) {
                                Text("\(idx + 1)")
                                    .font(.system(size: 10, weight: .black, design: .monospaced))
                                    .frame(width: 18, height: 18)
                                    .background(isSel ? Color.orange : Color.blue.opacity(0.45), in: Circle())
                                    .foregroundStyle(isSel ? .black : .white)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(g.name).font(.caption.bold()).lineLimit(1)
                                    Text("\(g.units.count)\(s.t(" units", "部隊")) · \(g.totalSoldiers)\(s.t("", "名"))")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(9)
                            .background(isSel ? Color.orange.opacity(0.20) : Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(isSel ? Color.orange : Color.clear, lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(width: 235)

            // 右：選択した本陣または軍団の兵種・兵数・訓練・下士官エディタ
            ScrollView {
                if store.selectedEditRosterIndex >= 0 && store.selectedEditRosterIndex < store.groupDrafts.count {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(store.groupDrafts[store.selectedEditRosterIndex].name) — \(s.t("Troop Specs & Training", "兵種・兵数・訓練・下士官"))")
                            .font(.subheadline.bold())

                        ForEach($store.groupDrafts[store.selectedEditRosterIndex].units) { $unit in
                            UnitBudgetEditorCard(unit: $unit, catalog: scenario.eraCatalog, strings: s)
                        }
                    }
                } else {
                    hqAndMessengerEditor(strings: s)
                }
            }
            .padding(10)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    // MARK: - Step 3：軍団編制 & 支配下将官の指名（新設・統合・移管・不在アラート・落下傘ペナルティ）

    private var step3CommandAndLeadersView: some View {
        let scenario = store.currentScenario
        let s = store.strings
        let activeIdx = max(0, min(store.selectedEditRosterIndex, max(0, store.groupDrafts.count - 1)))

        return HStack(spacing: 10) {
            // 左 36%：現在の軍団構成（新設・不在警告バッジ）
            VStack(spacing: 6) {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(store.groupDrafts.indices, id: \.self) { idx in
                            let g = store.groupDrafts[idx]
                            let isSel = activeIdx == idx
                            Button {
                                store.selectedEditRosterIndex = idx
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text("\(idx + 1)")
                                            .font(.system(size: 10, weight: .black, design: .monospaced))
                                            .frame(width: 18, height: 18)
                                            .background(isSel ? Color.orange : Color.blue.opacity(0.45), in: Circle())
                                            .foregroundStyle(isSel ? .black : .white)
                                        Text(g.name)
                                            .font(.caption.bold())
                                            .lineLimit(1)
                                        Spacer()
                                        if g.isMissingLeader {
                                            Label(s.t("NONE", "不在"), systemImage: "exclamationmark.triangle.fill")
                                                .font(.system(size: 9, weight: .black))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 2)
                                                .background(Color.red, in: Capsule())
                                        } else if g.isLeaderLocked {
                                            Image(systemName: "lock.fill")
                                                .font(.caption2)
                                                .foregroundStyle(.orange)
                                        } else if g.isParachuteLeader {
                                            Text("0m")
                                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.yellow.opacity(0.28), in: Capsule())
                                                .foregroundStyle(.yellow)
                                        }
                                    }

                                    HStack {
                                        Text(g.isDirectlyLedBySupreme
                                             ? s.t("Dual-Hat by Supreme", "総司令官が兼任")
                                             : (g.leader?.name ?? s.t("⚠ Unassigned!", "⚠ 軍団長が未指名！")))
                                            .font(.caption2)
                                            .foregroundStyle(g.isMissingLeader ? .red : .secondary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("\(g.units.count)\(s.t("u", "隊"))")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(g.units.count >= 4 ? .yellow : .secondary)
                                    }
                                }
                                .padding(9)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(isSel ? Color.orange.opacity(0.20) : Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9).stroke(g.isMissingLeader ? Color.red : (isSel ? Color.orange : Color.clear), lineWidth: 1.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // 新規軍団分離ボタン
                Button {
                    store.splitNewCorps()
                } label: {
                    Label(s.t("Split New Corps (+1)", "部隊を分けて新軍団を編成"), systemImage: "plus.circle.fill")
                        .font(.caption2.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(Color.blue.opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
                }
                .disabled(store.groupDrafts.count >= 5 || !store.groupDrafts.contains(where: { $0.units.count >= 2 && !$0.isLeaderLocked }))
            }
            .frame(width: 248)

            // 右 64%：選択軍団の将官指名・兼任・統合・配下部隊移管
            ScrollView {
                if store.groupDrafts.indices.contains(activeIdx) {
                    let group = store.groupDrafts[activeIdx]
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("\(activeIdx + 1). \(group.name)")
                                .font(.subheadline.bold())
                            Spacer()
                            if group.isLeaderLocked {
                                Label(s.t("Feudal Vassal (Locked)", "領地由来（将官固定）"), systemImage: "lock.fill")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.orange)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.orange.opacity(0.18), in: Capsule())
                            } else {
                                Toggle(s.t("Dual-Hat (Supreme)", "総司令官が兼任"), isOn: $store.groupDrafts[activeIdx].isDirectlyLedBySupreme)
                                    .font(.caption2.bold())
                                    .fixedSize()
                            }
                        }

                        // 不在アラート
                        if group.isMissingLeader {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.octagon.fill").foregroundStyle(.red)
                                Text(s.t("No commander assigned! Pick a general from your roster below, enable Dual-Hat, or merge this corps.", "軍団長が不在です！下の支配下将官リストから指名するか、兼任ON、または他軍団へ統合してください。"))
                                    .font(.caption2.bold())
                                    .foregroundStyle(.red)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                        }

                        // 落下傘警告
                        if group.isParachuteLeader {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                                Text(s.t("Parachute appointment: this officer has 0 months joint training with these troops (reduced order execution).", "落下傘指名：本来の配下ではないため、共同訓練期間が 0ヶ月 にリセットされ命令実行度が低下します。"))
                                    .font(.caption2)
                                    .foregroundStyle(.yellow)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.yellow.opacity(0.13), in: RoundedRectangle(cornerRadius: 8))
                        }

                        // 支配下将官ロスターからの指名リスト
                        if !group.isDirectlyLedBySupreme && !group.isLeaderLocked {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(s.t("Assign Commander from Army Roster", "支配下将官リストから軍団長を指名"))
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)

                                ForEach(scenario.availableGroupLeaders) { candidate in
                                    let isCurrent = group.leader?.id == candidate.id
                                    let assignedElsewhere = store.assignedGroupName(for: candidate.id)
                                    let lockedElsewhere = store.groupDrafts.contains(where: { $0.isLeaderLocked && $0.leader?.id == candidate.id })
                                    let wouldParachute = candidate.id != group.originalLeaderID

                                    Button {
                                        store.assignLeader(candidate, toGroupAt: activeIdx)
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(systemName: isCurrent ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(isCurrent ? .orange : .secondary)
                                            VStack(alignment: .leading, spacing: 2) {
                                                HStack(spacing: 5) {
                                                    Text(candidate.name).font(.caption.bold())
                                                    if !wouldParachute {
                                                        Text(s.t("Native", "生え抜き"))
                                                            .font(.system(size: 9, weight: .bold))
                                                            .padding(.horizontal, 5)
                                                            .padding(.vertical, 1)
                                                            .background(Color.green.opacity(0.22), in: Capsule())
                                                            .foregroundStyle(.green)
                                                    } else {
                                                        Text(s.t("Parachute (0m)", "落下傘 0ヶ月"))
                                                            .font(.system(size: 9, weight: .bold))
                                                            .padding(.horizontal, 5)
                                                            .padding(.vertical, 1)
                                                            .background(Color.yellow.opacity(0.20), in: Capsule())
                                                            .foregroundStyle(.yellow)
                                                    }
                                                }
                                                Text("\(s.t("Skill", "指揮")) \(Int(candidate.commandSkill * 100))% · \(s.t("Loyalty", "忠誠")) \(Int(candidate.loyalty * 100))% · \(s.t("Cost", "費用")) \(candidate.costPoints)pt")
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(candidate.loyalty < 0.45 ? .red : .secondary)
                                            }
                                            Spacer()
                                            if let other = assignedElsewhere, !isCurrent {
                                                Text(lockedElsewhere ? s.t("Locked", "固定") : other)
                                                    .font(.system(size: 9))
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        .padding(8)
                                        .background(isCurrent ? Color.orange.opacity(0.18) : Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(lockedElsewhere)
                                    .opacity(lockedElsewhere ? 0.45 : 1.0)
                                }
                            }
                        }

                        Divider()

                        // 配下部隊の他軍団移管 & 軍団統合コントロール
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(s.t("Assigned Units (\(group.units.count))", "配下部隊（\(group.units.count) 部隊）"))
                                    .font(.caption.bold())
                                if group.units.count >= 4 {
                                    Text(s.t("Span Overload!", "4部隊以上：統制負担あり"))
                                        .font(.caption2.bold())
                                        .foregroundStyle(.yellow)
                                }
                                Spacer()
                                if !group.isLeaderLocked && store.groupDrafts.count > 1 {
                                    Menu {
                                        ForEach(store.groupDrafts.indices, id: \.self) { targetIdx in
                                            if targetIdx != activeIdx {
                                                Button("\(store.groupDrafts[targetIdx].name) \(s.t("(Merge into)", "へ統合"))") {
                                                    store.mergeGroup(at: activeIdx, into: targetIdx)
                                                }
                                            }
                                        }
                                    } label: {
                                        Label(s.t("Merge Corps", "他軍団へ統合"), systemImage: "arrow.triangle.merge")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Color.red.opacity(0.2), in: Capsule())
                                            .foregroundStyle(.red)
                                    }
                                }
                            }

                            ForEach(group.units) { u in
                                HStack {
                                    Text("\(u.name) (\(u.soldiers))")
                                        .font(.caption2)
                                    Spacer()
                                    if !group.isLeaderLocked && group.units.count >= 2 && store.groupDrafts.count > 1 {
                                        Menu {
                                            ForEach(store.groupDrafts.indices, id: \.self) { destIdx in
                                                if destIdx != activeIdx {
                                                    Button("\(store.groupDrafts[destIdx].name)") {
                                                        store.moveUnit(unitID: u.id, fromGroupIndex: activeIdx, toGroupIndex: destIdx)
                                                    }
                                                }
                                            }
                                        } label: {
                                            Text(s.t("Transfer ▾", "移管 ▾"))
                                                .font(.caption2.bold())
                                                .foregroundStyle(.orange)
                                        }
                                    }
                                }
                                .padding(7)
                                .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 7))
                            }
                        }
                    }
                }
            }
            .padding(10)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    // MARK: - Step 4：布陣・陣形 & インタラクティブ配置（軍団連動ドラッグ・回転ツマミ・隊列整形・初期作戦）

    private var step4DeployAndOrdersView: some View {
        let scenario = store.currentScenario
        let s = store.strings
        let showEnemy = scenario.deploymentInitiative == .enemyDeployedFirst

        return HStack(spacing: 10) {
            // 左：ドラッグ＆ドロップ＋回転ハンドル対応の布陣マップ
            ZStack {
                InteractiveDeploymentMap(
                    store: store,
                    scenarioID: scenario.id,
                    map: scenario.mapData,
                    showEnemyPositions: showEnemy
                )
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.35), lineWidth: 1))

                VStack {
                    HStack {
                        Text(s.t("Drag any unit to move corps · Drag ↻ handle to rotate", "部隊ドラッグで軍団ごと移動 · ↻ツマミで隊列ごと旋回"))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.74), in: Capsule())
                        Spacer()
                        Picker("Scale", selection: $store.unitDisplayScale) {
                            Text(s.t("Scaled", "規模強調")).tag(UnitDisplayScale.emphasized)
                            Text(s.t("Real", "実寸")).tag(UnitDisplayScale.realScale)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 146)
                        .padding(3)
                        .background(Color.black.opacity(0.74), in: RoundedRectangle(cornerRadius: 8))
                    }
                    Spacer()
                }
                .padding(8)
                .allowsHitTesting(true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // 右：6陣形プリセット ＋ 選択軍団の向き/隊列微調整 ＋ 各軍団の初期作戦
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(s.t("Formation Preset", "初期陣形プリセット"))
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                            ForEach(FormationPreset.allCases, id: \.self) { preset in
                                Button {
                                    store.applyFormation(preset)
                                } label: {
                                    Text(s.formationName(preset))
                                        .font(.caption2.bold())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                        .background(store.selectedFormation == preset ? Color.orange : Color(uiColor: .tertiarySystemBackground))
                                        .foregroundStyle(store.selectedFormation == preset ? .black : .primary)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // 選択中軍団の向き微調整 & 隊列整形（横並び / 前後2列）
                    if case .group(let selIdx) = store.selectedDeployTarget, store.groupDrafts.indices.contains(selIdx) {
                        let deg = Int((store.groupFacing(at: selIdx) * 180.0 / .pi).rounded())
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text("\(selIdx + 1). \(store.groupDrafts[selIdx].name)")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.yellow)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(deg)°")
                                    .font(.caption2.monospacedDigit().bold())
                                    .foregroundStyle(.secondary)
                            }

                            HStack(spacing: 4) {
                                Button {
                                    store.rotateDeployGroup(at: selIdx, toFacingRadians: store.groupFacing(at: selIdx) - (.pi / 12.0))
                                } label: {
                                    Text("↺ -15°")
                                        .font(.caption2.bold())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 5)
                                        .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 5))
                                }
                                Button {
                                    store.rotateDeployGroup(at: selIdx, toFacingRadians: 0)
                                } label: {
                                    Text(s.t("East 0°", "正面"))
                                        .font(.caption2.bold())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 5)
                                        .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 5))
                                }
                                Button {
                                    store.rotateDeployGroup(at: selIdx, toFacingRadians: store.groupFacing(at: selIdx) + (.pi / 12.0))
                                } label: {
                                    Text("↻ +15°")
                                        .font(.caption2.bold())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 5)
                                        .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 5))
                                }
                            }

                            if store.groupDrafts[selIdx].units.count >= 2 {
                                HStack(spacing: 4) {
                                    Button {
                                        store.arrangeGroupSubFormation(at: selIdx, style: .abreast)
                                    } label: {
                                        Text(s.t("Line Abreast", "隊列：横並び"))
                                            .font(.caption2.bold())
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 5)
                                            .background(Color.blue.opacity(0.20), in: RoundedRectangle(cornerRadius: 5))
                                    }
                                    Button {
                                        store.arrangeGroupSubFormation(at: selIdx, style: .column)
                                    } label: {
                                        Text(s.t("2-Rank Depth", "隊列：前後2列"))
                                            .font(.caption2.bold())
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 5)
                                            .background(Color.blue.opacity(0.20), in: RoundedRectangle(cornerRadius: 5))
                                    }
                                }
                            }
                        }
                        .padding(7)
                        .background(Color.yellow.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.yellow.opacity(0.45), lineWidth: 1))
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 5) {
                        Text(s.t("Pre-Planned Orders (Fired on \(s.signalShortName(scenario.eraCatalog.battleSignal)))", "各軍団の初期作戦（\(s.signalShortName(scenario.eraCatalog.battleSignal))で一斉発動）"))
                            .font(.caption2.bold())
                            .foregroundStyle(.orange)

                        ForEach(store.groupDrafts.indices, id: \.self) { idx in
                            let isSel = store.selectedDeployTarget == .group(idx)
                            HStack {
                                Button {
                                    store.selectedDeployTarget = .group(idx)
                                } label: {
                                    HStack(spacing: 5) {
                                        Text("\(idx + 1)")
                                            .font(.system(size: 9.5, weight: .black, design: .monospaced))
                                            .frame(width: 16, height: 16)
                                            .background(isSel ? Color.yellow : Color.blue.opacity(0.45), in: Circle())
                                            .foregroundStyle(isSel ? .black : .white)
                                        Text(store.groupDrafts[idx].name)
                                            .font(.caption2.bold())
                                            .lineLimit(1)
                                    }
                                }
                                .buttonStyle(.plain)

                                Spacer()
                                Menu {
                                    Button(s.t("Advance", "前進攻勢")) {
                                        store.groupDrafts[idx].initialOrder = .advance(sectorID: nil, stance: .advanceAttack, target: .nearestEnemy)
                                    }
                                    Button(s.t("Hold Line", "守備維持")) {
                                        store.groupDrafts[idx].initialOrder = .holdLine(sectorID: nil)
                                    }
                                    Button(s.t("Flank Left", "左翼迂回")) {
                                        store.groupDrafts[idx].initialOrder = .flank(side: .left, target: .exposedFlank)
                                    }
                                    Button(s.t("Flank Right", "右翼迂回")) {
                                        store.groupDrafts[idx].initialOrder = .flank(side: .right, target: .exposedFlank)
                                    }
                                    Button(s.t("All-Out Charge", "突撃")) {
                                        store.groupDrafts[idx].initialOrder = .advance(sectorID: nil, stance: .allOutCharge, target: .nearestEnemy)
                                    }
                                } label: {
                                    Text("\(s.orderLabel(store.groupDrafts[idx].initialOrder)) ▾")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.blue.opacity(0.22), in: Capsule())
                                }
                            }
                            .padding(6)
                            .background(isSel ? Color.yellow.opacity(0.14) : Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 7))
                        }
                    }
                }
            }
            .frame(width: 274)
            .padding(10)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    // MARK: - Step 5：最終ブリーフィング（オーダー表 & リスク監査 → 対陣開始）

    private var step5FinalBriefingView: some View {
        let scenario = store.currentScenario
        let budget = store.budgetEvaluation
        let s = store.strings
        let breakdown = store.categoryBreakdown()

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                Text(s.t("Army Order Summary", "自軍オーダー最終サマリー"))
                    .font(.subheadline.bold())

                HStack(spacing: 8) {
                    kpiCard(title: s.t("Total Men", "総兵数"), value: "\(store.totalDraftSoldiers)")
                    kpiCard(title: s.t("Corps", "軍団数"), value: "\(store.groupDrafts.count)")
                    kpiCard(title: s.t("Avg Train", "平均訓練"), value: String(format: "%.1fm", store.averageTrainingMonths))
                    kpiCard(title: s.t("NCO Fill", "下士官"), value: "\(Int(store.ncoFillRatio * 100))%")
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(s.t("Unit Composition", "兵種バランス"))
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    GeometryReader { geo in
                        HStack(spacing: 1) {
                            ForEach(breakdown, id: \.category) { item in
                                categoryColor(item.category)
                                    .frame(width: max(4, geo.size.width * item.ratio))
                            }
                        }
                        .clipShape(Capsule())
                    }
                    .frame(height: 12)

                    HStack(spacing: 8) {
                        ForEach(breakdown, id: \.category) { item in
                            HStack(spacing: 3) {
                                Circle().fill(categoryColor(item.category)).frame(width: 7, height: 7)
                                Text("\(s.categoryShortName(item.category)) \(Int(item.ratio * 100))%")
                                    .font(.caption2.monospacedDigit())
                            }
                        }
                    }
                }

                Spacer(minLength: 0)

                Text("\(s.t("Formation", "陣形")): \(s.formationName(store.selectedFormation)) · \(s.t("Signal", "開戦合図")): \(s.signalShortName(scenario.eraCatalog.battleSignal)) · \(s.t("Messengers", "使番")): \(store.messengerCount)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 8) {
                Text(s.t("Staff Briefing & Readiness Check", "参謀ブリーフィング・出撃監査"))
                    .font(.subheadline.bold())

                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        if store.hasUnassignedLeader {
                            briefingBanner(color: .red, icon: "exclamationmark.octagon.fill", text: s.t("One or more corps lack a commander! Assign a general in Step 3.", "軍団長が未指名の軍団があります！ Step 3 で指名・兼任・統合を行ってください。"))
                        }
                        if !budget.isWithinBudget {
                            briefingBanner(color: .red, icon: "xmark.octagon.fill", text: s.t("Budget exceeded by \(budget.totalCost - budget.budgetLimit) pt. Adjust in Step 2.", "予算を \(budget.totalCost - budget.budgetLimit) pt 超過しています。Step 2 で調整してください。"))
                        } else if !store.hasUnassignedLeader {
                            briefingBanner(color: .green, icon: "checkmark.circle.fill", text: s.t("All corps staffed & within budget (\(budget.remainingBudget) pt left).", "全軍団の指揮系統と予算（残 \(budget.remainingBudget) pt）が正常です。"))
                        }

                        if store.directCommandCount >= 2 {
                            briefingBanner(color: .yellow, icon: "exclamationmark.triangle.fill", text: s.t("Supreme Commander dual-hats \(store.directCommandCount) corps — command overload penalty.", "総司令官が \(store.directCommandCount) 軍団を兼任中：指揮負担ペナルティあり。"))
                        }
                        if store.hasOversizedGroup {
                            briefingBanner(color: .yellow, icon: "exclamationmark.triangle.fill", text: s.t("A corps holds 4+ units — span-of-control efficiency penalty applies.", "4部隊以上を抱える過大軍団あり：統制スパン負担が発生します。"))
                        }
                        ForEach(store.parachuteGroups) { pg in
                            briefingBanner(color: .yellow, icon: "arrow.down.circle.fill", text: s.t("\(pg.name): Parachute commander (0m joint training).", "\(pg.name)：落下傘指名のため共同訓練 0ヶ月 で開戦します。"))
                        }
                        ForEach(store.groupDrafts) { g in
                            if !g.isDirectlyLedBySupreme, let leader = g.leader, leader.loyalty < 0.45 {
                                briefingBanner(color: .red, icon: "flame.fill", text: s.t("\(g.name): Low commander loyalty (\(Int(leader.loyalty * 100))%) — betrayal risk!", "\(g.name)：軍団長の忠誠が低い（\(Int(leader.loyalty * 100))%）ため寝返りリスクあり！"))
                            }
                        }

                        briefingBanner(color: .blue, icon: "megaphone.fill", text: s.t("Battle opens in Standoff: watch the Sun Clock & weather, then sound the \(s.signalShortName(scenario.eraCatalog.battleSignal)) when ready.", "戦場へ出るとまず「対陣待機」から始まります。太陽時計と天候を見て、好機で\(s.signalShortName(scenario.eraCatalog.battleSignal))を鳴らしてください。"))
                    }
                }

                Button {
                    store.startBattle()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "flag.fill")
                        Text(store.hasUnassignedLeader ? s.missingLeaderLabel : (budget.isWithinBudget ? s.startBattleFull : s.overBudgetLabel))
                            .font(.subheadline.weight(.black))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(store.canLaunchBattle ? Color.orange : Color.gray.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(store.canLaunchBattle ? .black : .secondary)
                }
                .disabled(!store.canLaunchBattle)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func hqAndMessengerEditor(strings s: AppStrings) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "crown.fill").foregroundStyle(.yellow)
                Text(s.t("Supreme HQ (Commander's Camp & Messengers)", "総司令部（本陣親衛隊・使番）"))
                    .font(.subheadline.bold())
            }
            Text(s.t(
                "Physical camp where the Supreme Commander stands. It never routs, and if the commander falls here you immediately lose.",
                "総司令官本人が布陣する「本陣」の設定です（前線軍団とは別枠）。本陣は潰走しませんが、陥落・総司令官戦死で即敗北になります。"
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(s.t("HQ Bodyguard (Unbreakable)", "本陣親衛隊（不退転）"))
                        .font(.caption.bold())
                    Spacer()
                    Text("\(store.hqGuardDraft.soldiers)\(s.t(" men", " 名"))")
                        .font(.subheadline.monospacedDigit().bold())
                        .foregroundStyle(.orange)
                }
                Slider(value: Binding(
                    get: { Double(store.hqGuardDraft.soldiers) },
                    set: { store.hqGuardDraft.soldiers = Int($0) }
                ), in: 150...500, step: 50)
                .tint(.orange)
            }
            .padding(10)
            .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 9))

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.t("HQ Messengers", "司令部 使番（命令・偵察）"))
                        .font(.caption.bold())
                    Text(s.t("Used for dispatches to corps leaders and field recon.", "軍団長への伝令・斥候派遣ごとに1名消費します。"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Stepper("\(store.messengerCount)", value: $store.messengerCount, in: 2...8)
                    .font(.subheadline.monospacedDigit().bold())
                    .fixedSize()
            }
            .padding(10)
            .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 9))
        }
    }

    private func kpiCard(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.subheadline.monospacedDigit().bold())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
    }

    private func briefingBanner(color: Color, icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: icon).foregroundStyle(color).font(.caption)
            Text(text).font(.caption2).fixedSize(horizontal: false, vertical: true)
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 8))
    }

    private func categoryColor(_ cat: UnitCategory) -> Color {
        switch cat {
        case .heavyInfantry: return .blue
        case .lightInfantry: return .orange
        case .pikemen:       return .teal
        case .ranged:        return .purple
        case .lightCavalry:  return .pink
        case .heavyCavalry:  return .red
        }
    }
}

private struct UnitBudgetEditorCard: View {
    @Binding var unit: EditableUnitDraft
    let catalog: EraRosterCatalog
    let strings: AppStrings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(unit.name).font(.caption.bold())
                Spacer()
                Picker("Type", selection: $unit.archetypeID) {
                    ForEach(catalog.archetypes) { arch in
                        Text(strings.archetypeName(arch)).tag(arch.id)
                    }
                }
                .pickerStyle(.menu)
                .font(.caption)
            }

            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(strings.t("Soldiers", "兵数"))
                        Spacer()
                        Text("\(unit.soldiers)").font(.caption.monospacedDigit().bold())
                    }
                    .font(.caption2)
                    Slider(value: Binding(
                        get: { Double(unit.soldiers) },
                        set: { unit.soldiers = Int($0) }
                    ), in: 150...700, step: 25)
                    .tint(.orange)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(strings.t("Training", "訓練期間"))
                        Spacer()
                        Text("\(unit.trainingMonths)\(strings.t("m", "ヶ月"))").font(.caption.monospacedDigit().bold())
                    }
                    .font(.caption2)
                    Slider(value: Binding(
                        get: { Double(unit.trainingMonths) },
                        set: { unit.trainingMonths = Int($0) }
                    ), in: 0...36, step: 2)
                    .tint(.orange)
                }
            }

            HStack {
                Text("\(strings.ncoRankLabel(catalog: catalog)): \(unit.ncoCount) / \(unit.requiredNCOs)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Stepper("", value: $unit.ncoCount, in: 1...unit.requiredNCOs)
                    .labelsHidden()
                    .controlSize(.small)
            }
        }
        .padding(10)
        .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 9))
    }
}

/// Step 4 専用：軍団連動ドラッグ＆ドロップ ＋ 重心回転ハンドル ＋ 地図キャッシュ付き布陣マップ
private struct InteractiveDeploymentMap: View {
    @Bindable var store: GameStore
    let scenarioID: String
    let map: BattlefieldMapData
    let showEnemyPositions: Bool

    private enum ActiveDragMode: Equatable {
        case none
        case hq
        case moveGroup(Int)
        case rotateGroup(Int)
    }

    @State private var cachedMapImage: UIImage?
    @State private var cachedScenarioID: String = ""
    @State private var dragMode: ActiveDragMode = .none
    @State private var lastDragLocation: CGPoint?

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                // キャッシュ済みの古地図テクスチャ（ドラッグ中60fpsでも再レンダリングゼロ）
                if let img = cachedMapImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                }

                // 自軍布陣可能エリアの東側境界線（点線）
                let lineX = CGFloat(store.playerDeploymentMaxX / map.widthMeters) * size.width
                Path { p in
                    p.move(to: CGPoint(x: lineX, y: 0))
                    p.addLine(to: CGPoint(x: lineX, y: size.height))
                }
                .stroke(Color.blue.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))

                // 選択中の軍団：所属部隊を結ぶ破線＋回転ハンドル
                if case .group(let selIdx) = store.selectedDeployTarget, store.groupDrafts.indices.contains(selIdx) {
                    let units = store.groupDrafts[selIdx].units
                    let centroid = store.groupCentroid(at: selIdx)
                    let cPt = toView(centroid, in: size)
                    let facing = store.groupFacing(at: selIdx)
                    let handlePt = rotationHandlePoint(centroid: centroid, facing: facing, in: size)

                    // 所属部隊同士の黄色破線コネクタ
                    if units.count >= 2 {
                        Path { p in
                            p.move(to: toView(units[0].position, in: size))
                            for u in units.dropFirst() {
                                p.addLine(to: toView(u.position, in: size))
                            }
                        }
                        .stroke(Color.yellow.opacity(0.85), style: StrokeStyle(lineWidth: 2.0, dash: [5, 4]))
                    }

                    // 重心 → 回転ハンドルへの方向ガイド線
                    Path { p in
                        p.move(to: cPt)
                        p.addLine(to: handlePt)
                    }
                    .stroke(Color.orange, style: StrokeStyle(lineWidth: 2.0, dash: [4, 3]))

                    // オレンジ色の回転ツマミ（指でグルッと回すと軍団ごと旋回）
                    Circle()
                        .fill(Color.orange)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .overlay(
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 11, weight: .black))
                                .foregroundStyle(.black)
                        )
                        .frame(width: 26, height: 26)
                        .shadow(color: .black.opacity(0.45), radius: 3)
                        .position(handlePt)
                }

                // 自軍本陣（ドラッグ移動可能）
                let hqPt = toView(store.hqGuardDraft.position, in: size)
                let hqSelected = store.selectedDeployTarget == .hq
                let hqR: CGFloat = store.unitDisplayScale == .emphasized ? 18 : 13
                Circle()
                    .fill(Color.yellow)
                    .overlay(Circle().stroke(hqSelected ? Color.cyan : Color.white, lineWidth: hqSelected ? 3 : 1.8))
                    .overlay(Text("本").font(.system(size: 9, weight: .black)).foregroundStyle(.black))
                    .frame(width: hqR, height: hqR)
                    .position(hqPt)

                // 自軍部隊（軍団連動ドラッグ対象）
                ForEach(Array(store.groupDrafts.enumerated()), id: \.element.id) { gIdx, g in
                    let isGroupSel = store.selectedDeployTarget == .group(gIdx)
                    ForEach(g.units) { u in
                        unitBlock(
                            at: u.position,
                            facingRadians: u.facingRadians,
                            soldiers: u.soldiers,
                            in: size,
                            color: .blue,
                            borderColor: isGroupSel ? .yellow : .white,
                            borderWidth: isGroupSel ? 2.4 : 1.3,
                            groupBadge: "\(gIdx + 1)"
                        )
                    }
                }

                // 敵軍（敵先着時のみ表示）
                if showEnemyPositions {
                    let eHQ = store.currentScenario.enemyPreset.hqGuardUnit
                    Circle()
                        .fill(Color(red: 0.7, green: 0.12, blue: 0.2))
                        .overlay(Circle().stroke(.white, lineWidth: 1.5))
                        .frame(width: 14, height: 14)
                        .position(toView(eHQ.initialPosition, in: size))

                    ForEach(store.currentScenario.enemyPreset.groups) { g in
                        ForEach(g.units) { u in
                            unitBlock(
                                at: u.initialPosition,
                                facingRadians: u.initialFacingRadians,
                                soldiers: u.initialSoldiers,
                                in: size,
                                color: .red,
                                borderColor: .white,
                                borderWidth: 1.2,
                                groupBadge: nil
                            )
                        }
                    }
                } else {
                    HStack {
                        Spacer()
                        ZStack {
                            Color.black.opacity(0.32)
                            Image(systemName: "questionmark.circle")
                                .font(.title)
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        .frame(width: size.width * 0.42)
                    }
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if dragMode == .none {
                            dragMode = hitTest(at: value.startLocation, in: size)
                            lastDragLocation = value.startLocation
                        }

                        switch dragMode {
                        case .none:
                            break
                        case .hq:
                            store.moveHQDraft(to: toWorld(value.location, in: size))
                        case .moveGroup(let gIdx):
                            if let prev = lastDragLocation {
                                let dWorld = Vec2(
                                    x: Double((value.location.x - prev.x) / size.width) * map.widthMeters,
                                    y: Double((value.location.y - prev.y) / size.height) * map.heightMeters
                                )
                                store.translateDeployGroup(at: gIdx, deltaWorld: dWorld)
                            }
                            lastDragLocation = value.location
                        case .rotateGroup(let gIdx):
                            let centerPt = toView(store.groupCentroid(at: gIdx), in: size)
                            let dx = Double(value.location.x - centerPt.x)
                            let dy = Double(value.location.y - centerPt.y)
                            if hypot(dx, dy) > 8.0 {
                                store.rotateDeployGroup(at: gIdx, toFacingRadians: atan2(dy, dx))
                            }
                        }
                    }
                    .onEnded { _ in
                        dragMode = .none
                        lastDragLocation = nil
                    }
            )
            .onAppear { ensureMapCached() }
            .onChange(of: scenarioID) { _, _ in ensureMapCached() }
        }
    }

    private func ensureMapCached() {
        if cachedMapImage == nil || cachedScenarioID != scenarioID {
            cachedMapImage = MapTextureRenderer.renderParchmentMap(map: map, pixelsPerCell: 5)
            cachedScenarioID = scenarioID
        }
    }

    private func toView(_ world: Vec2, in size: CGSize) -> CGPoint {
        CGPoint(
            x: CGFloat(world.x / map.widthMeters) * size.width,
            y: CGFloat(world.y / map.heightMeters) * size.height
        )
    }

    private func toWorld(_ pt: CGPoint, in size: CGSize) -> Vec2 {
        Vec2(
            x: Double(pt.x / max(1, size.width)) * map.widthMeters,
            y: Double(pt.y / max(1, size.height)) * map.heightMeters
        )
    }

    private func rotationHandlePoint(centroid: Vec2, facing: Double, in size: CGSize) -> CGPoint {
        let cPt = toView(centroid, in: size)
        let handleDist: CGFloat = 52.0
        return CGPoint(
            x: GeometryMath.clamp(Double(cPt.x + CGFloat(cos(facing)) * handleDist), min: 18, max: Double(size.width - 18)),
            y: GeometryMath.clamp(Double(cPt.y + CGFloat(sin(facing)) * handleDist), min: 18, max: Double(size.height - 18))
        )
    }

    private func hitTest(at pt: CGPoint, in size: CGSize) -> ActiveDragMode {
        // 1. 選択中軍団の回転ハンドルを最優先で判定
        if case .group(let selIdx) = store.selectedDeployTarget, store.groupDrafts.indices.contains(selIdx) {
            let handlePt = rotationHandlePoint(centroid: store.groupCentroid(at: selIdx), facing: store.groupFacing(at: selIdx), in: size)
            if hypot(pt.x - handlePt.x, pt.y - handlePt.y) <= 30.0 {
                return .rotateGroup(selIdx)
            }
        }

        // 2. 自軍部隊ヒット判定（最寄りの部隊の所属軍団を選択＆軍団連動ドラッグ）
        var bestGroup: Int?
        var bestDist: CGFloat = 34.0
        for (gIdx, g) in store.groupDrafts.enumerated() {
            for u in g.units {
                let uPt = toView(u.position, in: size)
                let d = hypot(pt.x - uPt.x, pt.y - uPt.y)
                if d < bestDist {
                    bestDist = d
                    bestGroup = gIdx
                }
            }
        }
        if let gIdx = bestGroup {
            store.selectedDeployTarget = .group(gIdx)
            return .moveGroup(gIdx)
        }

        // 3. 本陣ヒット判定
        let hqPt = toView(store.hqGuardDraft.position, in: size)
        if hypot(pt.x - hqPt.x, pt.y - hqPt.y) <= 28.0 {
            store.selectedDeployTarget = .hq
            return .hq
        }

        return .none
    }

    private func unitBlock(
        at pos: Vec2,
        facingRadians: Double,
        soldiers: Int,
        in size: CGSize,
        color: Color,
        borderColor: Color,
        borderWidth: CGFloat,
        groupBadge: String?
    ) -> some View {
        let blockH: CGFloat
        let blockW: CGFloat
        if store.unitDisplayScale == .realScale {
            let frontageMeters = GeometryMath.clamp(Double(soldiers) * 0.16, min: 22, max: 135)
            blockH = max(9, CGFloat(frontageMeters / map.heightMeters) * size.height * 1.15)
            blockW = 7.0
        } else {
            let ratio = CGFloat(sqrt(Double(max(80, soldiers)) / 400.0))
            blockH = max(16, min(38, 26 * ratio))
            blockW = max(10, min(19, 13.5 * ratio))
        }

        return ZStack {
            NotchedUnitShape()
                .fill(color)
                .overlay(NotchedUnitShape().stroke(borderColor, lineWidth: borderWidth))
                .frame(width: blockW + 4, height: blockH)
                .rotationEffect(.radians(facingRadians))

            if let badge = groupBadge {
                Text(badge)
                    .font(.system(size: 8.5, weight: .black, design: .monospaced))
                    .foregroundStyle(.white)
            }
        }
        .position(toView(pos, in: size))
    }
}

/// Step 1 の戦場・配置プレビュー（敵先着時のみ敵配置表示、向き突起ブロック＋規模切替）
private struct MiniDeploymentPreview: View {
    let map: BattlefieldMapData
    let hqGuard: EditableUnitDraft
    let groups: [EditableGroupDraft]
    let enemyPreset: ArmyBuildPlan
    let showEnemyPositions: Bool
    let displayScale: UnitDisplayScale

    var body: some View {
        let baseImage = MapTextureRenderer.renderParchmentMap(map: map, pixelsPerCell: 5)
        GeometryReader { geo in
            ZStack {
                Image(uiImage: baseImage)
                    .resizable()
                    .scaledToFill()

                hqMarker(at: hqGuard.position, in: geo.size, color: .yellow)

                ForEach(Array(groups.enumerated()), id: \.element.id) { gIdx, g in
                    ForEach(g.units) { u in
                        unitBlock(
                            at: u.position,
                            facingRadians: u.facingRadians,
                            soldiers: u.soldiers,
                            in: geo.size,
                            color: .blue,
                            groupBadge: "\(gIdx + 1)"
                        )
                    }
                }

                if showEnemyPositions {
                    hqMarker(at: enemyPreset.hqGuardUnit.initialPosition, in: geo.size, color: Color(red: 0.7, green: 0.12, blue: 0.2))
                    ForEach(enemyPreset.groups) { g in
                        ForEach(g.units) { u in
                            unitBlock(
                                at: u.initialPosition,
                                facingRadians: u.initialFacingRadians,
                                soldiers: u.initialSoldiers,
                                in: geo.size,
                                color: .red,
                                groupBadge: nil
                            )
                        }
                    }
                } else {
                    // 自軍先着主導権時：東側エリアに「敵位置不明（霧）」ベールを表示
                    HStack {
                        Spacer()
                        ZStack {
                            Color.black.opacity(0.32)
                            Image(systemName: "questionmark.circle")
                                .font(.title)
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        .frame(width: geo.size.width * 0.42)
                    }
                }
            }
        }
    }

    private func hqMarker(at pos: Vec2, in size: CGSize, color: Color) -> some View {
        let r: CGFloat = displayScale == .emphasized ? 15 : 10
        return Circle()
            .fill(color)
            .overlay(Circle().stroke(.white, lineWidth: 1.5))
            .overlay(Text("本").font(.system(size: displayScale == .emphasized ? 8 : 6, weight: .bold)).foregroundStyle(.black))
            .frame(width: r, height: r)
            .position(
                x: CGFloat(pos.x / map.widthMeters) * size.width,
                y: CGFloat(pos.y / map.heightMeters) * size.height
            )
    }

    private func unitBlock(
        at pos: Vec2,
        facingRadians: Double,
        soldiers: Int,
        in size: CGSize,
        color: Color,
        groupBadge: String?
    ) -> some View {
        let blockH: CGFloat
        let blockW: CGFloat
        if displayScale == .realScale {
            let frontageMeters = GeometryMath.clamp(Double(soldiers) * 0.16, min: 22, max: 135)
            blockH = max(8, CGFloat(frontageMeters / map.heightMeters) * size.height * 1.15)
            blockW = 6.5
        } else {
            let ratio = CGFloat(sqrt(Double(max(80, soldiers)) / 400.0))
            blockH = max(14, min(36, 24 * ratio))
            blockW = max(9, min(18, 12.5 * ratio))
        }

        return ZStack {
            NotchedUnitShape()
                .fill(color)
                .overlay(NotchedUnitShape().stroke(.white, lineWidth: 1.2))
                .frame(width: blockW + 4, height: blockH)
                .rotationEffect(.radians(facingRadians))

            if let badge = groupBadge, displayScale == .emphasized {
                Text(badge)
                    .font(.system(size: 8.5, weight: .black, design: .monospaced))
                    .foregroundStyle(.white)
            }
        }
        .position(
            x: CGFloat(pos.x / map.widthMeters) * size.width,
            y: CGFloat(pos.y / map.heightMeters) * size.height
        )
    }
}

private nonisolated struct NotchedUnitShape: Shape {
    func path(in rect: CGRect) -> Path {
        let notchW = min(5.0, rect.width * 0.28)
        let bodyRight = rect.maxX - notchW
        let notchTop = rect.midY - rect.height * 0.18
        let notchBot = rect.midY + rect.height * 0.18

        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: bodyRight, y: rect.minY))
        p.addLine(to: CGPoint(x: bodyRight, y: notchTop))
        p.addLine(to: CGPoint(x: rect.maxX, y: notchTop))
        p.addLine(to: CGPoint(x: rect.maxX, y: notchBot))
        p.addLine(to: CGPoint(x: bodyRight, y: notchBot))
        p.addLine(to: CGPoint(x: bodyRight, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
