import Foundation
import Observation
import PompeiusCore

enum AppScreen: Equatable {
    case preparation
    case battle
    case review
}

enum CommandPanelTab: String, CaseIterable {
    case orders = "命令"
    case unitDetail = "部隊詳細"
    case logs = "伝令ログ"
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

/// アプリ全体の状態・タイマー進行・感想戦リプレイを管理するメインストア
@MainActor
@Observable
final class GameStore {
    var screen: AppScreen = .preparation
    let scenarios: [ScenarioPackage] = BuiltInScenarios.allScenarios()
    var selectedScenarioIndex: Int = 0

    // 編成ドラフト状態
    var selectedFormation: FormationPreset = .line
    var hqGuardDraft: EditableUnitDraft
    var groupDrafts: [EditableGroupDraft] = []
    var messengerCount: Int = 5
    var battleSeed: UInt64 = 2026

    // 戦闘中状態
    var engine: SimulationEngine?
    var isPaused: Bool = true
    var speedMultiplier: Int = 1 // 1x, 2x, 5x, 10x
    var rightPanelTab: CommandPanelTab = .orders
    var selectedUnitID: UUID?
    var selectedGroupID: UUID?
    var isMovingHQMode: Bool = false
    var showGodViewInBattleDebug: Bool = false
    var tickVersion: Int = 0 // SpriteKitシーンへ更新通知するカウンタ

    // 感想戦状態
    var recording: BattleRecording?
    var reviewFrameIndex: Int = 0
    var isReviewPlaying: Bool = false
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

    init() {
        let initial = BuiltInScenarios.allScenarios()[0]
        self.hqGuardDraft = EditableUnitDraft(from: initial.recommendedPlayerPreset.hqGuardUnit)
        loadDraftFromSelectedScenario()
    }

    func selectScenario(index: Int) {
        guard scenarios.indices.contains(index) else { return }
        selectedScenarioIndex = index
        loadDraftFromSelectedScenario()
    }

    func loadDraftFromSelectedScenario() {
        let preset = currentScenario.recommendedPlayerPreset
        selectedFormation = preset.initialFormation
        hqGuardDraft = EditableUnitDraft(from: preset.hqGuardUnit)
        groupDrafts = preset.groups.map(EditableGroupDraft.init(from:))
        messengerCount = preset.messengerCount
    }

    /// 初期陣形プリセットの適用（座標と基本作戦方針を自動配置）
    func applyFormation(_ preset: FormationPreset) {
        selectedFormation = preset
        let count = groupDrafts.count
        guard count > 0 else { return }

        for idx in 0..<count {
            let ratio = count == 1 ? 0.5 : Double(idx) / Double(count - 1)
            let baseY = 520.0 + ratio * 820.0
            let isWing = (idx == 0 || idx == count - 1) && count >= 3

            let baseX: Double
            let order: GroupOrder
            switch preset {
            case .line:
                baseX = 1080
                order = .advance(sectorID: idx == 0 ? "left" : (idx == count - 1 ? "right" : "center"), stance: .advanceAttack, target: .nearestEnemy)
            case .kakuyoku: // 鶴翼：両翼を前に出して包囲、中央は引き気味に保持
                baseX = isWing ? 1240 : 960
                order = isWing
                    ? .flank(side: idx == 0 ? .left : .right, target: .exposedFlank)
                    : .holdLine(sectorID: "center")
            case .gyorin: // 魚鱗：中央を前に押し出し楔形に展開
                baseX = isWing ? 980 : 1220
                order = isWing
                    ? .holdLine(sectorID: idx == 0 ? "left" : "right")
                    : .advance(sectorID: "center", stance: .advanceAttack, target: .nearestEnemy)
            case .hoshi: // 鋒矢：中央一点突破
                baseX = isWing ? 920 : 1280
                order = isWing
                    ? .advance(sectorID: "center", stance: .advanceAttack, target: .nearestEnemy)
                    : .advance(sectorID: "center", stance: .allOutCharge, target: .nearestEnemy)
            case .hoen: // 方円：全軍守備重視
                baseX = isWing ? 960 : 1080
                order = .holdLine(sectorID: nil)
            case .oblique: // 斜線陣：北翼（左翼）へ斜めに戦力集中
                baseX = 1240 - ratio * 320
                order = idx == 0
                    ? .flank(side: .left, target: .exposedFlank)
                    : .holdLine(sectorID: nil)
            }

            groupDrafts[idx].initialOrder = order
            for uIdx in groupDrafts[idx].units.indices {
                let yOffset = (Double(uIdx) - Double(groupDrafts[idx].units.count - 1) * 0.5) * 115.0
                let xOffset = Double(uIdx) * -55.0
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
        speedMultiplier = 1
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
        screen = .preparation
    }

    func toggleReviewPlayback() {
        guard let rec = recording, !rec.snapshots.isEmpty else { return }
        if reviewFrameIndex >= rec.snapshots.count - 1 {
            reviewFrameIndex = 0
        }
        isReviewPlaying.toggle()
        reviewTask?.cancel()
        guard isReviewPlaying else { return }

        reviewTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(220))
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
                // 1x = 現実1秒で戦場1分(4 Tick) -> 250msごとに1 Tick
                let intervalMs = max(25, 250 / max(1, self?.speedMultiplier ?? 1))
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

    // MARK: - Formatting Helpers

    static func formatClock(minuteFromMidnight: Int) -> String {
        let h = (minuteFromMidnight / 60) % 24
        let m = minuteFromMidnight % 60
        return String(format: "%02d:%02d", h, m)
    }

    static func weatherLabel(_ kind: WeatherKind) -> String {
        switch kind {
        case .clear:     return "晴れ"
        case .fog:       return "濃霧"
        case .rain:      return "雨"
        case .heavyRain: return "豪雨"
        }
    }

    static func formationLabel(_ preset: FormationPreset) -> String {
        switch preset {
        case .line:     return "横陣"
        case .kakuyoku: return "鶴翼"
        case .gyorin:   return "魚鱗"
        case .hoshi:    return "鋒矢"
        case .hoen:     return "方円"
        case .oblique:  return "斜線"
        }
    }

    static func orderShortLabel(_ order: GroupOrder) -> String {
        switch order {
        case .advance(_, .allOutCharge, _): return "突撃"
        case .advance:                      return "前進攻勢"
        case .holdLine:                     return "守備維持"
        case .flank(.left, _):              return "左翼迂回"
        case .flank(.right, _):             return "右翼迂回"
        case .commitReserve:                return "予備投入"
        case .withdraw:                     return "計画後退"
        case .rally:                        return "再編"
        }
    }
}
