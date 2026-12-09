import Foundation
import Observation
import PompeiusCore

enum AppScreen: Equatable {
    case preparation
    case battle
    case review
}

enum UnitDisplayScale: String, CaseIterable, Identifiable {
    case emphasized // 相対規模強調（兵数に応じたデフォルメサイズ＋向き突起）
    case realScale  // 実寸（戦場メートル縮尺に忠実な正面幅）

    var id: String { rawValue }
}

enum CommandPanelTab: String, CaseIterable {
    case orders
    case unitDetail
    case logs
}

/// 事前編成画面で編集可能なユニット定義
struct EditableUnitDraft: Identifiable, Equatable {
    let id: UUID
    var name: String
    var archetypeID: String
    var soldiers: Int
    var trainingMonths: Int
    var ncoCount: Int
    var requiredNCOs: Int
    var officerSkill: Double
    var loyalty: Double
    var position: Vec2
    var facingRadians: Double

    init(from spec: UnitBuildSpec) {
        self.id = spec.id
        self.name = spec.name
        self.archetypeID = spec.archetypeID
        self.soldiers = spec.initialSoldiers
        self.trainingMonths = spec.officer.trainingMonthsWithSubordinates
        self.ncoCount = spec.subOfficers.count
        self.requiredNCOs = spec.requiredSubOfficerCount
        self.officerSkill = spec.officer.commandSkill
        self.loyalty = spec.officer.loyalty
        self.position = spec.initialPosition
        self.facingRadians = spec.initialFacingRadians
    }

    func toSpec() -> UnitBuildSpec {
        let officer = CommanderSpec(
            name: "\(name)・士官",
            rank: .officer,
            commandSkill: officerSkill,
            loyalty: loyalty,
            trainingMonthsWithSubordinates: trainingMonths,
            costPoints: 40
        )
        let ncos = (0..<ncoCount).map { idx in
            CommanderSpec(
                name: "\(name)・下士官\(idx + 1)",
                rank: .nco,
                commandSkill: officerSkill,
                loyalty: loyalty,
                trainingMonthsWithSubordinates: trainingMonths,
                costPoints: 15
            )
        }
        return UnitBuildSpec(
            id: id,
            name: name,
            archetypeID: archetypeID,
            initialSoldiers: soldiers,
            officer: officer,
            subOfficers: ncos,
            requiredSubOfficerCount: requiredNCOs,
            initialPosition: position,
            initialFacingRadians: facingRadians
        )
    }
}

/// 事前編成画面で編集可能な戦術集団（第2層）
struct EditableGroupDraft: Identifiable, Equatable {
    let id: UUID
    var name: String
    var isDirectlyLedBySupreme: Bool
    var leader: CommanderSpec?
    var initialOrder: GroupOrder
    var units: [EditableUnitDraft]

    var totalSoldiers: Int {
        units.map(\.soldiers).reduce(0, +)
    }

    init(from spec: CommandGroupBuildSpec) {
        self.id = spec.id
        self.name = spec.name
        self.isDirectlyLedBySupreme = spec.isDirectlyLedBySupreme
        self.leader = spec.leader
        self.initialOrder = spec.initialOrder
        self.units = spec.units.map(EditableUnitDraft.init(from:))
    }

    func toSpec() -> CommandGroupBuildSpec {
        CommandGroupBuildSpec(
            id: id,
            name: name,
            isDirectlyLedBySupreme: isDirectlyLedBySupreme,
            leader: leader,
            initialOrder: initialOrder,
            units: units.map { $0.toSpec() }
        )
    }
}

/// アプリ全体の状態・タイマー進行・多言語設定・AARリプレイを管理するメインストア
@MainActor
@Observable
final class GameStore {
    var screen: AppScreen = .preparation
    let scenarios: [ScenarioPackage] = BuiltInScenarios.allScenarios()
    var selectedScenarioIndex: Int = 0

    // 言語設定（OS設定に自動追従、メニューから手動切替も可）
    var languageSetting: AppLanguageSetting {
        didSet {
            UserDefaults.standard.set(languageSetting.rawValue, forKey: "pompeius.language")
        }
    }

    var strings: AppStrings {
        AppStrings(lang: languageSetting.resolved)
    }

    // 3ステップ編成画面の状態
    var prepStep: Int = 1 // 1: Map & Formation, 2: Army Roster, 3: Briefing
    /// -1 は「総司令部（本陣・使番）」、0..<groupDrafts.count は各前線軍団
    var selectedEditRosterIndex: Int = 0
    var unitDisplayScale: UnitDisplayScale = .emphasized
    var selectedFormation: FormationPreset = .line
    var hqGuardDraft: EditableUnitDraft
    var groupDrafts: [EditableGroupDraft] = []
    var messengerCount: Int = 5
    var battleSeed: UInt64 = 2026

    // 戦闘中状態（1x = 現実1秒で戦場15秒 = 1 Tick/秒）
    var engine: SimulationEngine?
    var isPaused: Bool = true
    var speedMultiplier: Int = 1 // 1x(15s/s), 2x(30s/s), 4x(1m/s), 8x(2m/s), 16x(4m/s)
    var rightPanelTab: CommandPanelTab = .orders
    var selectedUnitID: UUID?
    var selectedGroupID: UUID?
    var isMovingHQMode: Bool = false
    var showGodViewInBattleDebug: Bool = false
    var tickVersion: Int = 0

    // 感想戦 (AAR) 状態
    var recording: BattleRecording?
    var reviewFrameIndex: Int = 0
    var isReviewPlaying: Bool = false
    var reviewSpeedMultiplier: Double = 0.5 // 0.25x, 0.5x, 1.0x, 2.0x
    var showOnlyMajorLogs: Bool = true

    private var simTask: Task<Void, Never>?
    private var reviewTask: Task<Void, Never>?

    var currentScenario: ScenarioPackage {
        scenarios[selectedScenarioIndex]
    }

    var currentArmyPlan: ArmyBuildPlan {
        ArmyBuildPlan(
            faction: .player,
            supremeCommander: currentScenario.recommendedPlayerPreset.supremeCommander,
            initialFormation: selectedFormation,
            hqGuardUnit: hqGuardDraft.toSpec(),
            groups: groupDrafts.map { $0.toSpec() },
            messengerCount: messengerCount,
            doctrine: currentScenario.recommendedPlayerPreset.doctrine
        )
    }

    var budgetEvaluation: BudgetEvaluation {
        BudgetValidator.evaluate(
            plan: currentArmyPlan,
            catalog: currentScenario.eraCatalog,
            budgetLimit: currentScenario.budgetLimit
        )
    }

    var directCommandCount: Int {
        groupDrafts.filter(\.isDirectlyLedBySupreme).count
    }

    var totalDraftSoldiers: Int {
        hqGuardDraft.soldiers + groupDrafts.map(\.totalSoldiers).reduce(0, +)
    }

    var averageTrainingMonths: Double {
        let allUnits = [hqGuardDraft] + groupDrafts.flatMap(\.units)
        let totalMen = max(1, allUnits.map(\.soldiers).reduce(0, +))
        let weighted = allUnits.reduce(0.0) { $0 + Double($1.soldiers * $1.trainingMonths) }
        return weighted / Double(totalMen)
    }

    var ncoFillRatio: Double {
        let allUnits = [hqGuardDraft] + groupDrafts.flatMap(\.units)
        let alive = allUnits.map(\.ncoCount).reduce(0, +)
        let req = max(1, allUnits.map(\.requiredNCOs).reduce(0, +))
        return Double(alive) / Double(req)
    }

    /// 兵種カテゴリ別の兵数比率（Step 3 棒グラフ用）
    func categoryBreakdown() -> [(category: UnitCategory, soldiers: Int, ratio: Double)] {
        let allUnits = [hqGuardDraft] + groupDrafts.flatMap(\.units)
        let total = max(1, allUnits.map(\.soldiers).reduce(0, +))
        var counts: [UnitCategory: Int] = [:]
        for u in allUnits {
            let cat = currentScenario.eraCatalog.archetype(id: u.archetypeID)?.category ?? .heavyInfantry
            counts[cat, default: 0] += u.soldiers
        }
        return UnitCategory.allCases.compactMap { cat in
            let n = counts[cat] ?? 0
            guard n > 0 else { return nil }
            return (cat, n, Double(n) / Double(total))
        }
    }

    init() {
        let savedRaw = UserDefaults.standard.string(forKey: "pompeius.language") ?? AppLanguageSetting.system.rawValue
        self.languageSetting = AppLanguageSetting(rawValue: savedRaw) ?? .system
        let initial = BuiltInScenarios.allScenarios()[0]
        self.hqGuardDraft = EditableUnitDraft(from: initial.recommendedPlayerPreset.hqGuardUnit)
        loadDraftFromSelectedScenario()
    }

    func selectScenario(index: Int) {
        guard scenarios.indices.contains(index) else { return }
        selectedScenarioIndex = index
        selectedEditRosterIndex = 0
        loadDraftFromSelectedScenario()
    }

    func loadDraftFromSelectedScenario() {
        let preset = currentScenario.recommendedPlayerPreset
        selectedFormation = preset.initialFormation
        hqGuardDraft = EditableUnitDraft(from: preset.hqGuardUnit)
        groupDrafts = preset.groups.map(EditableGroupDraft.init(from:))
        messengerCount = preset.messengerCount
    }

    /// 初期陣形プリセットの適用（十分な開戦距離を保ちつつ座標と基本作戦方針を配置）
    func applyFormation(_ preset: FormationPreset) {
        selectedFormation = preset
        let count = groupDrafts.count
        guard count > 0 else { return }

        for idx in 0..<count {
            let ratio = count == 1 ? 0.5 : Double(idx) / Double(count - 1)
            let baseY = 520.0 + ratio * 840.0
            let isWing = (idx == 0 || idx == count - 1) && count >= 3

            let baseX: Double
            let order: GroupOrder
            switch preset {
            case .line:
                baseX = 880
                order = .advance(sectorID: idx == 0 ? "left" : (idx == count - 1 ? "right" : "center"), stance: .advanceAttack, target: .nearestEnemy)
            case .kakuyoku:
                baseX = isWing ? 1040 : 780
                order = isWing
                    ? .flank(side: idx == 0 ? .left : .right, target: .exposedFlank)
                    : .holdLine(sectorID: "center")
            case .gyorin:
                baseX = isWing ? 800 : 1020
                order = isWing
                    ? .holdLine(sectorID: idx == 0 ? "left" : "right")
                    : .advance(sectorID: "center", stance: .advanceAttack, target: .nearestEnemy)
            case .hoshi:
                baseX = isWing ? 760 : 1080
                order = isWing
                    ? .advance(sectorID: "center", stance: .advanceAttack, target: .nearestEnemy)
                    : .advance(sectorID: "center", stance: .allOutCharge, target: .nearestEnemy)
            case .hoen:
                baseX = isWing ? 780 : 900
                order = .holdLine(sectorID: nil)
            case .oblique:
                baseX = 1040 - ratio * 280
                order = idx == 0
                    ? .flank(side: .left, target: .exposedFlank)
                    : .holdLine(sectorID: nil)
            }

            groupDrafts[idx].initialOrder = order
            for uIdx in groupDrafts[idx].units.indices {
                let yOffset = (Double(uIdx) - Double(groupDrafts[idx].units.count - 1) * 0.5) * 115.0
                let xOffset = Double(uIdx) * -65.0
                groupDrafts[idx].units[uIdx].position = Vec2(x: baseX + xOffset, y: baseY + yOffset)
                groupDrafts[idx].units[uIdx].facingRadians = 0
            }
        }
    }

    // MARK: - Battle Lifecycle

    func startBattle() {
        stopTimers()
        let eng = SimulationEngine(
            scenario: currentScenario,
            playerBuild: currentArmyPlan,
            enemyBuild: currentScenario.enemyPreset,
            seed: battleSeed
        )
        engine = eng
        isPaused = false
        speedMultiplier = 1 // 1x = 現実1秒あたり戦場15秒（ゆったり観戦・采配できる基準速度）
        selectedUnitID = eng.units.first(where: { $0.faction == .player && !$0.containsSupremeCommander })?.id
        selectedGroupID = eng.groups.first(where: { $0.faction == .player && !$0.name.contains("本陣") })?.id
        isMovingHQMode = false
        showGodViewInBattleDebug = false
        rightPanelTab = .orders
        tickVersion += 1
        screen = .battle
        startSimulationLoop()
    }

    func togglePause() {
        isPaused.toggle()
        if isPaused {
            simTask?.cancel()
            simTask = nil
        } else {
            startSimulationLoop()
        }
    }

    func setSpeed(_ multiplier: Int) {
        speedMultiplier = multiplier
        if !isPaused {
            startSimulationLoop()
        }
    }

    func issueOrder(to groupID: UUID, order: GroupOrder) {
        guard var eng = engine else { return }
        _ = eng.issueGroupOrder(faction: .player, groupID: groupID, order: order)
        engine = eng
        tickVersion += 1
    }

    func dispatchRecon(to groupID: UUID) {
        guard var eng = engine else { return }
        _ = eng.dispatchRecon(faction: .player, mission: .reconGroup(groupID: groupID))
        engine = eng
        tickVersion += 1
    }

    func movePlayerHQ(to worldPosition: Vec2) {
        guard var eng = engine else { return }
        eng.moveHQ(faction: .player, to: worldPosition)
        engine = eng
        isMovingHQMode = false
        tickVersion += 1
    }

    func openPostBattleReview() {
        stopTimers()
        guard let eng = engine else { return }
        let rec = eng.makeBattleRecording()
        recording = rec
        reviewFrameIndex = max(0, rec.snapshots.count - 1)
        isReviewPlaying = false
        screen = .review
    }

    func returnToPreparation(randomizeSeed: Bool = true) {
        stopTimers()
        if randomizeSeed {
            battleSeed &+= 1
        }
        prepStep = 1
        screen = .preparation
    }

    /// プレイヤー側の前線軍団に 1, 2, 3... の識別番号を付与（マップ表示と右パネルを連動）
    func playerGroupNumberMap() -> [UUID: Int] {
        guard let eng = engine else { return [:] }
        let frontline = eng.groups.filter { $0.originalFaction == .player && !$0.name.contains("本陣") }
        var map: [UUID: Int] = [:]
        for (idx, g) in frontline.enumerated() {
            map[g.id] = idx + 1
        }
        return map
    }

    func toggleReviewPlayback() {
        guard let rec = recording, !rec.snapshots.isEmpty else { return }
        if reviewFrameIndex >= rec.snapshots.count - 1 {
            reviewFrameIndex = 0
        }
        isReviewPlaying.toggle()
        reviewTask?.cancel()
        guard isReviewPlaying else { return }
        startReviewTimer()
    }

    func setReviewSpeed(_ speed: Double) {
        reviewSpeedMultiplier = speed
        if isReviewPlaying {
            startReviewTimer()
        }
    }

    func stepReviewFrame(_ delta: Int) {
        guard let rec = recording, !rec.snapshots.isEmpty else { return }
        isReviewPlaying = false
        reviewTask?.cancel()
        reviewFrameIndex = max(0, min(rec.snapshots.count - 1, reviewFrameIndex + delta))
    }

    private func startReviewTimer() {
        reviewTask?.cancel()
        reviewTask = Task { [weak self] in
            while !Task.isCancelled {
                // 1.0x = 500ms/frame (30秒スナップショット -> 1分で1秒), 0.5x = 1000ms, 0.25x = 2000ms, 2.0x = 250ms
                let speed = max(0.25, self?.reviewSpeedMultiplier ?? 0.5)
                let intervalMs = Int((500.0 / speed).rounded())
                try? await Task.sleep(for: .milliseconds(intervalMs))
                guard let self, self.isReviewPlaying, let rec = self.recording else { break }
                if self.reviewFrameIndex < rec.snapshots.count - 1 {
                    self.reviewFrameIndex += 1
                } else {
                    self.isReviewPlaying = false
                    break
                }
            }
        }
    }

    func exportRecordingJSON() -> String {
        guard let rec = recording else { return "{}" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(rec), let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    // MARK: - Internal Simulation Loop

    private func startSimulationLoop() {
        simTask?.cancel()
        simTask = Task { [weak self] in
            while !Task.isCancelled {
                // 1x = 現実1秒で戦場15秒 (1 Tick/sec = 1000ms)
                // 2x = 500ms, 4x = 250ms(1分/秒), 8x = 125ms(2分/秒), 16x = 62ms(4分/秒)
                let intervalMs = max(55, 1000 / max(1, self?.speedMultiplier ?? 1))
                try? await Task.sleep(for: .milliseconds(intervalMs))
                guard let self, !self.isPaused, var eng = self.engine else { break }
                if eng.isFinished {
                    self.isPaused = true
                    break
                }
                eng.step()
                self.engine = eng
                self.tickVersion += 1
                if eng.isFinished {
                    self.isPaused = true
                    break
                }
            }
        }
    }

    private func stopTimers() {
        simTask?.cancel()
        simTask = nil
        reviewTask?.cancel()
        reviewTask = nil
        isPaused = true
        isReviewPlaying = false
    }

    static func formatClock(minuteFromMidnight: Int) -> String {
        let h = (minuteFromMidnight / 60) % 24
        let m = minuteFromMidnight % 60
        return String(format: "%02d:%02d", h, m)
    }
}
