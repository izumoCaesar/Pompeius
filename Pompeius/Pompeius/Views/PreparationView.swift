import PompeiusCore
import SwiftUI

/// 画面①：3ステップ分割・左右スワイプ対応の事前編成＆布陣画面（iPhone横画面 / iPad mini 両対応）
struct PreparationView: View {
    @Bindable var store: GameStore

    var body: some View {
        let s = store.strings
        let budget = store.budgetEvaluation

        VStack(spacing: 8) {
            // MARK: 全ステップ共通スリム上部バー
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Text("POMPEIUS")
                        .font(.subheadline.weight(.black))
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
                            .font(.caption.bold())
                            .padding(5)
                            .background(Color.secondary.opacity(0.2), in: Circle())
                    }
                    .tint(.primary)
                }

                Spacer(minLength: 4)

                HStack(spacing: 3) {
                    stepTabButton(step: 1, title: s.step1Title)
                    stepTabButton(step: 2, title: s.step2Title)
                    stepTabButton(step: 3, title: s.step3Title)
                }
                .padding(3)
                .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 8))

                Spacer(minLength: 4)

                HStack(spacing: 8) {
                    Text("\(budget.totalCost) / \(budget.budgetLimit) pt")
                        .font(.caption.monospacedDigit().bold())
                        .foregroundStyle(budget.isWithinBudget ? .green : .red)

                    Button {
                        if store.prepStep < 3 {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                store.prepStep += 1
                            }
                        } else {
                            store.startBattle()
                        }
                    } label: {
                        Text(store.prepStep < 3 ? s.nextLabel : s.startBattleShort)
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background((store.prepStep < 3 || budget.isWithinBudget) ? Color.orange : Color.gray.opacity(0.4), in: RoundedRectangle(cornerRadius: 7))
                            .foregroundStyle((store.prepStep < 3 || budget.isWithinBudget) ? .black : .secondary)
                    }
                    .disabled(store.prepStep == 3 && !budget.isWithinBudget)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))

            // MARK: 左右スワイプ対応の3ステップ本体
            TabView(selection: $store.prepStep) {
                step1MapAndFormationView
                    .tag(1)

                step2ArmyRosterView
                    .tag(2)

                step3BriefingView
                    .tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(uiColor: .systemBackground))
    }

    private func stepTabButton(step: Int, title: String) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                store.prepStep = step
            }
        } label: {
            Text(title)
                .font(.caption2.bold())
                .lineLimit(1)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(store.prepStep == step ? Color.orange : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                .foregroundStyle(store.prepStep == step ? .black : .secondary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step 1：戦場・初期陣形（実寸 / 規模強調ブロック切替対応）

    private var step1MapAndFormationView: some View {
        let scenario = store.currentScenario
        let s = store.strings
        let weatherSummary = scenario.weatherTimeline
            .map { "\(GameStore.formatClock(minuteFromMidnight: $0.minuteFromMidnight)) \(s.weatherName($0.kind))" }
            .joined(separator: " → ")

        return HStack(spacing: 10) {
            ZStack {
                MiniDeploymentPreview(
                    map: scenario.mapData,
                    hqGuard: store.hqGuardDraft,
                    groups: store.groupDrafts,
                    enemyPreset: scenario.enemyPreset,
                    displayScale: store.unitDisplayScale
                )
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.35), lineWidth: 1))

                // 右上：実寸 / 規模強調 切替ピル
                VStack {
                    HStack {
                        Spacer()
                        Picker("Scale", selection: $store.unitDisplayScale) {
                            Text(s.t("Scaled", "規模強調")).tag(UnitDisplayScale.emphasized)
                            Text(s.t("Real Size", "実寸")).tag(UnitDisplayScale.realScale)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 156)
                        .padding(4)
                        .background(Color.black.opacity(0.70), in: RoundedRectangle(cornerRadius: 8))
                    }
                    Spacer()
                    HStack {
                        HStack(spacing: 8) {
                            Text("\(Int(scenario.mapData.widthMeters))m × \(Int(scenario.mapData.heightMeters))m")
                            Text("·")
                            Text(weatherSummary)
                        }
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.72), in: Capsule())
                        Spacer()
                    }
                }
                .padding(8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // 右 32%：シナリオ選択 & 6陣形プリセット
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

                VStack(alignment: .leading, spacing: 6) {
                    Text(s.t("Initial Formation", "初期陣形プリセット"))
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(FormationPreset.allCases, id: \.self) { preset in
                            Button {
                                store.applyFormation(preset)
                            } label: {
                                Text(s.formationName(preset))
                                    .font(.caption.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(store.selectedFormation == preset ? Color.orange : Color(uiColor: .tertiarySystemBackground))
                                    .foregroundStyle(store.selectedFormation == preset ? .black : .primary)
                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Text(s.formationDesc(store.selectedFormation))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }

                Spacer(minLength: 0)

                HStack(spacing: 8) {
                    legendDot(.yellow, s.t("HQ", "本陣"))
                    legendDot(.blue, s.t("Friendly", "自軍"))
                    legendDot(.red, s.t("Enemy", "敵軍"))
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .frame(width: 245)
            .padding(10)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
        }
    }

    // MARK: - Step 2：軍団・部隊の予算編成（総司令部と前線軍団を階層分離して明確化）

    private var step2ArmyRosterView: some View {
        let scenario = store.currentScenario
        let s = store.strings

        return HStack(spacing: 10) {
            // 左 34%：第1層（総司令部・本陣）と第2層（前線軍団）を明確に分離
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
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Image(systemName: "crown.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.yellow)
                                Text(s.t("Supreme HQ & Messengers", "総司令部（本陣親衛隊・使番）"))
                                    .font(.caption.bold())
                                    .lineLimit(1)
                            }
                            HStack {
                                Text(s.t("Commander's own camp", "総司令官が在陣・陥落で即敗北"))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(store.hqGuardDraft.soldiers) / \(store.messengerCount)")
                                    .font(.caption2.monospacedDigit().bold())
                            }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(isHQSel ? Color.orange.opacity(0.22) : Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(isHQSel ? Color.orange : Color.yellow.opacity(0.35), lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)

                    Text(s.t("TIER 2 · FRONTLINE CORPS", "第2層：前線軍団（番号＝マップ連動）"))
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
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text("\(idx + 1)")
                                        .font(.system(size: 10, weight: .black, design: .monospaced))
                                        .frame(width: 17, height: 17)
                                        .background(isSel ? Color.orange : Color.blue.opacity(0.35), in: Circle())
                                        .foregroundStyle(isSel ? .black : .white)
                                    Text(g.name)
                                        .font(.caption.bold())
                                        .lineLimit(1)
                                    Spacer()
                                    if !g.isDirectlyLedBySupreme, let l = g.leader, l.loyalty < 0.45 {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .font(.caption2)
                                            .foregroundStyle(.red)
                                    }
                                }
                                HStack {
                                    Text(g.isDirectlyLedBySupreme
                                         ? s.t("Dual-Hat by Supreme", "総司令官が軍団長を兼任")
                                         : (g.leader?.name ?? ""))
                                        .font(.caption2)
                                        .foregroundStyle(g.isDirectlyLedBySupreme ? .orange : .secondary)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(g.totalSoldiers)\(s.t("", "名"))")
                                        .font(.caption2.monospacedDigit().bold())
                                }
                            }
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(isSel ? Color.orange.opacity(0.20) : Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(isSel ? Color.orange : Color.clear, lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(width: 256)

            // 右 66%：選択中の総司令部または1軍団を広々編集
            ScrollView {
                if store.selectedEditRosterIndex >= 0 && store.selectedEditRosterIndex < store.groupDrafts.count {
                    GroupDetailEditor(
                        groupNumber: store.selectedEditRosterIndex + 1,
                        group: $store.groupDrafts[store.selectedEditRosterIndex],
                        catalog: scenario.eraCatalog,
                        strings: s,
                        directOverloadWarning: store.directCommandCount >= 2
                    )
                } else {
                    hqAndMessengerEditor(strings: s)
                }
            }
            .padding(10)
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
                "This is the physical HQ camp where the Supreme Commander stands. It is distinct from frontline corps: it never routs, and if the commander falls here you immediately lose.",
                "ここは総司令官本人が布陣する「本陣」の設定です（前線軍団とは別枠）。本陣は潰走しませんが、襲撃されて総司令官が戦死すると即敗北になります。"
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(s.t("HQ Bodyguard (Unbreakable)", "本陣親衛隊（不退転・総司令官護衛）"))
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
                Text(s.t("More guards lower Supreme Commander death risk in HQ melee, at the cost of frontline budget.", "本陣を厚くすると襲撃時の総司令官戦死リスクを下げられますが、前線に割ける予算が減ります。"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 9))

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.t("HQ Messengers (Dispatches & Recon)", "司令部 使番（命令伝達・偵察）"))
                        .font(.caption.bold())
                    Text(s.t("Required for issuing orders to non-direct corps and field recon.", "軍団長がいる前線軍団への命令発令や斥候派遣ごとに1名消費します。"))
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

    // MARK: - Step 3：出撃ブリーフィング

    private var step3BriefingView: some View {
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
                    kpiCard(title: s.t("Avg Train", "平均訓練"), value: String(format: "%.1fm", store.averageTrainingMonths))
                    kpiCard(title: s.t("NCO Fill", "下士官充足"), value: "\(Int(store.ncoFillRatio * 100))%")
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

                Text("\(s.t("Formation", "初期陣形")): \(s.formationName(store.selectedFormation)) · \(s.t("Messengers", "使番")): \(store.messengerCount) · \(s.t("Budget", "予算内訳")) \(s.t("Men", "兵"))\(budget.soldierCost) / \(s.t("Cmd", "指揮"))\(budget.commanderCost) / \(s.t("Train", "訓練"))\(budget.trainingCost)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 8) {
                Text(s.t("Staff Briefing & Risks", "参謀ブリーフィング・要注意点"))
                    .font(.subheadline.bold())

                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        if !budget.isWithinBudget {
                            briefingBanner(color: .red, icon: "xmark.octagon.fill", text: s.t("Budget exceeded by \(budget.totalCost - budget.budgetLimit) pt. Adjust in Step 2.", "予算を \(budget.totalCost - budget.budgetLimit) pt 超過しています。Step 2 で調整してください。"))
                        } else {
                            briefingBanner(color: .green, icon: "checkmark.circle.fill", text: s.t("Within budget (\(budget.remainingBudget) pt remaining).", "予算内です（残予算 \(budget.remainingBudget) pt）。"))
                        }

                        if store.directCommandCount >= 2 {
                            briefingBanner(color: .yellow, icon: "exclamationmark.triangle.fill", text: s.t("Supreme Commander dual-hats \(store.directCommandCount) corps — command overload penalty active.", "総司令官が \(store.directCommandCount) 軍団を兼任中：指揮負担ペナルティが発生します。"))
                        }

                        ForEach(store.groupDrafts) { g in
                            if !g.isDirectlyLedBySupreme, let leader = g.leader, leader.loyalty < 0.45 {
                                briefingBanner(color: .red, icon: "flame.fill", text: s.t("\(g.name): Low commander loyalty (\(Int(leader.loyalty * 100))%) — high risk of hesitation or betrayal!", "\(g.name)：集団長の忠誠度が低い（\(Int(leader.loyalty * 100))%）ため、日和見・裏切りリスクあり！"))
                            }
                        }

                        if scenario.weatherTimeline.contains(where: { $0.kind == .fog || $0.kind == .heavyRain }) {
                            briefingBanner(color: .orange, icon: "cloud.fog.fill", text: s.t("Weather shift forecast: fog or heavy rain will impair visibility, dispatches, and ranged weapons.", "悪天候予報：濃霧や豪雨により視界・伝令成功率・鉄砲/弓の威力が低下します。"))
                        }
                    }
                }

                Button {
                    store.startBattle()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "flag.fill")
                        Text(budget.isWithinBudget ? s.startBattleFull : s.overBudgetLabel)
                            .font(.subheadline.weight(.black))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(budget.isWithinBudget ? Color.orange : Color.gray.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(budget.isWithinBudget ? .black : .secondary)
                }
                .disabled(!budget.isWithinBudget)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func kpiCard(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit().bold())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
    }

    private func briefingBanner(color: Color, icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: icon).foregroundStyle(color).font(.caption)
            Text(text).font(.caption2).fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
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

/// Step 2 右側：選択中1軍団の数値編集パネル
private struct GroupDetailEditor: View {
    let groupNumber: Int
    @Binding var group: EditableGroupDraft
    let catalog: EraRosterCatalog
    let strings: AppStrings
    let directOverloadWarning: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("\(groupNumber)")
                            .font(.caption2.weight(.black).monospacedDigit())
                            .frame(width: 20, height: 20)
                            .background(Color.orange, in: Circle())
                            .foregroundStyle(.black)
                        Text(group.name)
                            .font(.subheadline.bold())
                    }
                    if !group.isDirectlyLedBySupreme, let leader = group.leader {
                        Text("\(leader.name) · \(strings.t("Loyalty", "忠誠")) \(Int(leader.loyalty * 100))% · \(strings.t("Skill", "指揮")) \(Int(leader.commandSkill * 100))%")
                            .font(.caption2)
                            .foregroundStyle(leader.loyalty < 0.45 ? .red : .secondary)
                    } else {
                        Text(strings.t(
                            "Frontline corps led directly by Supreme Commander (no legate hired; zero delay/betrayal, but 2+ dual-hat corps incurs overload).",
                            "軍団長を置かず総司令官がこの前線軍団を兼任指揮（遅延・裏切りゼロ／本陣とは別枠。2軍団以上兼任で指揮負担ペナルティ）"
                        ))
                        .font(.caption2)
                        .foregroundStyle(directOverloadWarning ? .yellow : .orange)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                Toggle(strings.t("Dual-Hat (No Legate)", "軍団長を兼任（直轄）"), isOn: $group.isDirectlyLedBySupreme)
                    .font(.caption2.bold())
                    .fixedSize()
            }

            Divider()

            ForEach($group.units) { $unit in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(unit.name)
                            .font(.caption.bold())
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
                                Text("\(unit.soldiers)")
                                    .font(.caption.monospacedDigit().bold())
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
                                Text("\(unit.trainingMonths)\(strings.t("m", "ヶ月"))")
                                    .font(.caption.monospacedDigit().bold())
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
    }
}

/// Step 1 の大きな戦場・初期配置プレビュー（向き突起付きブロック＆実寸/規模強調切替対応）
private struct MiniDeploymentPreview: View {
    let map: BattlefieldMapData
    let hqGuard: EditableUnitDraft
    let groups: [EditableGroupDraft]
    let enemyPreset: ArmyBuildPlan
    let displayScale: UnitDisplayScale

    var body: some View {
        let baseImage = MapTextureRenderer.renderParchmentMap(map: map, pixelsPerCell: 5)
        GeometryReader { geo in
            ZStack {
                Image(uiImage: baseImage)
                    .resizable()
                    .scaledToFill()

                // 自軍本陣（金丸）
                hqMarker(at: hqGuard.position, in: geo.size, color: .yellow)

                // 自軍部隊（向き突起付きブロック＋軍団番号）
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

                // 敵軍本陣＆部隊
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

/// 正面中央に「向き突起」を持つ戦術ユニットのカスタムシェイプ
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
