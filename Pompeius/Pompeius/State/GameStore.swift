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

/// Step 4 布陣画面で操作中の対象（本陣 or 前線軍団）
enum DeploySelection: Equatable {
    case hq
    case group(Int)
}

/// 軍団内の部隊並べ方（横並び vs 前後2列）
enum GroupSubFormation: String, CaseIterable {
    case abreast // 横並び（正面幅を広げる）
    case column  // 前後2列（重装を前、弓兵等を後ろ）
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

/// 事前編成画面で編集可能な戦術集団（第2層：領地ロック・落下傘ペナルティ追跡付き）
struct EditableGroupDraft: Identifiable, Equatable {
    let id: UUID
    var name: String
    var isDirectlyLedBySupreme: Bool
    var isLeaderLocked: Bool
    /// 最初からこの軍団を率いていた本来の軍団長ID（別人物へすげ替えると落下傘ペナルティ発動）
    let originalLeaderID: UUID?
    var leader: CommanderSpec?
    var initialOrder: GroupOrder
    var units: [EditableUnitDraft]

    var totalSoldiers: Int {
        units.map(\.soldiers).reduce(0, +)
    }

    var isMissingLeader: Bool {
        !isDirectlyLedBySupreme && leader == nil
    }

    /// 落下傘指名（元々この軍団の古参ではない将官を充てた状態）か
    var isParachuteLeader: Bool {
        guard !isDirectlyLedBySupreme, let leader else { return false }
        return leader.id != originalLeaderID
    }

    /// 落下傘時は配下との共同訓練期間が 0 ヶ月へリセットされる
    var effectiveLeaderSpec: CommanderSpec? {
        guard let leader else { return nil }
        if isParachuteLeader {
            return CommanderSpec(
                id: leader.id,
                name: leader.name,
                rank: leader.rank,
                commandSkill: leader.commandSkill,
                loyalty: leader.loyalty,
                trainingMonthsWithSubordinates: 0,
                costPoints: leader.costPoints
            )
        }
        return leader
    }

    init(from spec: CommandGroupBuildSpec) {
        self.id = spec.id
        self.name = spec.name
        self.isDirectlyLedBySupreme = spec.isDirectlyLedBySupreme
        self.isLeaderLocked = spec.isLeaderLocked
        self.originalLeaderID = spec.leader?.id
        self.leader = spec.leader
        self.initialOrder = spec.initialOrder
        self.units = spec.units.map(EditableUnitDraft.init(from:))
    }

    init(
        id: UUID = UUID(),
        name: String,
        isDirectlyLedBySupreme: Bool = false,
        isLeaderLocked: Bool = false,
        originalLeaderID: UUID? = nil,
        leader: CommanderSpec? = nil,
        initialOrder: GroupOrder = .holdLine(sectorID: nil),
        units: [EditableUnitDraft]
    ) {
        self.id = id
        self.name = name
        self.isDirectlyLedBySupreme = isDirectlyLedBySupreme
        self.isLeaderLocked = isLeaderLocked
        self.originalLeaderID = originalLeaderID
        self.leader = leader
        self.initialOrder = initialOrder
        self.units = units
    }

    func toSpec() -> CommandGroupBuildSpec {
        CommandGroupBuildSpec(
            id: id,
            name: name,
            isDirectlyLedBySupreme: isDirectlyLedBySupreme,
            isLeaderLocked: isLeaderLocked,
            leader: isDirectlyLedBySupreme ? nil : effectiveLeaderSpec,
            initialOrder: initialOrder,
            units: units.map { $0.toSpec() }
        )
    }
}

/// アプリ全体の状態・5ステップ作戦会議・対陣/開戦合図・AARリプレイを管理するメインストア
@MainActor
@Observable
final class GameStore {
    var screen: AppScreen = .preparation
    let scenarios: [ScenarioPackage] = BuiltInScenarios.allScenarios()
    var selectedScenarioIndex: Int = 0

    var languageSetting: AppLanguageSetting {
        didSet {
            UserDefaults.standard.set(languageSetting.rawValue, forKey: "pompeius.language")
        }
    }

    var strings: AppStrings {
        AppStrings(lang: languageSetting.resolved)
    }

    // 5ステップ作戦会議の状態
    // 1: 戦場・偵察 / 2: 軍備・予算 / 3: 軍団・将官 / 4: 布陣・作戦 / 5: 最終確認
    var prepStep: Int = 1
    /// Step 2・Step 3 での選択インデックス（-1 は総司令部・本陣、0..<groups.count は前線軍団）
    var selectedEditRosterIndex: Int = 0
    /// Step 4 布陣マップ上で現在選択している軍団または本陣
    var selectedDeployTarget: DeploySelection = .group(0)
    var unitDisplayScale: UnitDisplayScale = .emphasized
    var selectedFormation: FormationPreset = .line
    var hqGuardDraft: EditableUnitDraft
    var groupDrafts: [EditableGroupDraft] = []
    var messengerCount: Int = 5
    var battleSeed: UInt64 = 2026

    // 戦闘中状態（1x = 現実1秒で戦場15秒 = 1 Tick/秒）
    var engine: SimulationEngine?
    var isPaused: Bool = true
    var speedMultiplier: Int = 1
    var rightPanelTab: CommandPanelTab = .orders
    var selectedUnitID: UUID?
    var selectedGroupID: UUID?
    var isMovingHQMode: Bool = false
    var showGodViewInBattleDebug: Bool = false
    var tickVersion: Int = 0

    // AAR（感想戦）状態
    var recording: BattleRecording?
    var reviewFrameIndex: Int = 0
    var isReviewPlaying: Bool = false
    var reviewSpeedMultiplier: Double = 0.5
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

    var hasUnassignedLeader: Bool {
        groupDrafts.contains(where: \.isMissingLeader)
    }

    var hasOversizedGroup: Bool {
        groupDrafts.contains(where: { $0.units.count >= 4 })
    }

    var parachuteGroups: [EditableGroupDraft] {
        groupDrafts.filter(\.isParachuteLeader)
    }

    var canLaunchBattle: Bool {
        budgetEvaluation.isWithinBudget && !hasUnassignedLeader && !groupDrafts.isEmpty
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

    // MARK: - Step 3: 支配下将官の指名・軍団の統廃合・部隊移管

    /// 支配下将官プールから指定軍団へ軍団長を指名（他軍団に就いていた場合は引き抜き移動）
    func assignLeader(_ commander: CommanderSpec?, toGroupAt index: Int) {
        guard groupDrafts.indices.contains(index), !groupDrafts[index].isLeaderLocked else { return }
        if let commander {
            // ロックされている軍団の将官は引き抜けない
            if let lockedHost = groupDrafts.first(where: { $0.isLeaderLocked && $0.leader?.id == commander.id && $0.id != groupDrafts[index].id }) {
                _ = lockedHost
                return
            }
            // 他軍団に就いていた場合はそちらを空席にする
            for idx in groupDrafts.indices where idx != index {
                if groupDrafts[idx].leader?.id == commander.id {
                    groupDrafts[idx].leader = nil
                }
            }
            groupDrafts[index].isDirectlyLedBySupreme = false
            groupDrafts[index].leader = commander
        } else {
            groupDrafts[index].leader = nil
        }
    }

    /// 指定将官が現在どの軍団に配属されているか
    func assignedGroupName(for leaderID: UUID) -> String? {
        groupDrafts.first(where: { !$0.isDirectlyLedBySupreme && $0.leader?.id == leaderID })?.name
    }

    /// 最も部隊数の多い軍団から1部隊を分離して新しい軍団を作成（最大5軍団）
    func splitNewCorps() {
        guard groupDrafts.count < 5 else { return }
        guard let donorIdx = groupDrafts.indices
            .filter({ groupDrafts[$0].units.count >= 2 && !groupDrafts[$0].isLeaderLocked })
            .max(by: { groupDrafts[$0].units.count < groupDrafts[$1].units.count }) else {
            return
        }
        let movedUnit = groupDrafts[donorIdx].units.removeLast()
        let nextNum = groupDrafts.count + 1
        let newGroup = EditableGroupDraft(
            name: strings.t("Corps #\(nextNum) (Reserve)", "第\(nextNum)軍団（別働・予備）"),
            isDirectlyLedBySupreme: false,
            isLeaderLocked: false,
            originalLeaderID: nil,
            leader: nil, // 未指名→プレイヤーが支配下将官から選ぶか兼任を選ぶ
            initialOrder: .holdLine(sectorID: nil),
            units: [movedUnit]
        )
        groupDrafts.append(newGroup)
        selectedEditRosterIndex = groupDrafts.count - 1
    }

    /// 指定軍団の全配下部隊を別軍団へ統合し、元の軍団を解散（最小1軍団・ロック軍団は解散不可）
    func mergeGroup(at sourceIndex: Int, into targetIndex: Int) {
        guard groupDrafts.count > 1,
              groupDrafts.indices.contains(sourceIndex),
              groupDrafts.indices.contains(targetIndex),
              sourceIndex != targetIndex,
              !groupDrafts[sourceIndex].isLeaderLocked else { return }

        let unitsToMove = groupDrafts[sourceIndex].units
        groupDrafts[targetIndex].units.append(contentsOf: unitsToMove)
        groupDrafts.remove(at: sourceIndex)
        selectedEditRosterIndex = min(targetIndex > sourceIndex ? targetIndex - 1 : targetIndex, groupDrafts.count - 1)
    }

    /// 1つの部隊を別の軍団へ移管する（移管元が0部隊にならない場合のみ）
    func moveUnit(unitID: UUID, fromGroupIndex: Int, toGroupIndex: Int) {
        guard groupDrafts.indices.contains(fromGroupIndex),
              groupDrafts.indices.contains(toGroupIndex),
              fromGroupIndex != toGroupIndex,
              !groupDrafts[fromGroupIndex].isLeaderLocked,
              groupDrafts[fromGroupIndex].units.count >= 2,
              let uIdx = groupDrafts[fromGroupIndex].units.firstIndex(where: { $0.id == unitID }) else { return }

        let unit = groupDrafts[fromGroupIndex].units.remove(at: uIdx)
        groupDrafts[toGroupIndex].units.append(unit)
    }

    /// 初期陣形プリセットの適用（座標と基本作戦方針を配置・深い川を回避）
    func applyFormation(_ preset: FormationPreset) {
        selectedFormation = preset
        let count = groupDrafts.count
        guard count > 0 else { return }
        let map = currentScenario.mapData

        for idx in 0..<count {
            let ratio = count == 1 ? 0.5 : Double(idx) / Double(count - 1)
            let baseY = 620.0 + ratio * 760.0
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
                let raw = Vec2(x: baseX + xOffset, y: baseY + yOffset)
                groupDrafts[idx].units[uIdx].position = clampToDeploymentZone(raw, map: map)
                groupDrafts[idx].units[uIdx].facingRadians = 0
            }
        }
    }

    // MARK: - Step 4: 軍団連動ドラッグ＆ドロップ・重心旋回・隊列整形

    /// 自軍の布陣可能エリア（戦場西側 46% 以内・通行不能な深い川を自動回避）
    var playerDeploymentMaxX: Double {
        currentScenario.mapData.widthMeters * 0.46
    }

    func clampToDeploymentZone(_ pos: Vec2, map: BattlefieldMapData) -> Vec2 {
        var clamped = Vec2(
            x: GeometryMath.clamp(pos.x, min: 90.0, max: map.widthMeters * 0.46),
            y: GeometryMath.clamp(pos.y, min: 90.0, max: map.heightMeters - 90.0)
        )
        // 深い川（通行不可）に重なった場合は南側へ少しずらして安全配置
        if map.terrain(at: clamped).isImpassable {
            for offset in stride(from: 40.0, through: 240.0, by: 30.0) {
                let south = Vec2(x: clamped.x, y: min(map.heightMeters - 90.0, clamped.y + offset))
                if !map.terrain(at: south).isImpassable {
                    clamped = south
                    break
                }
                let north = Vec2(x: clamped.x, y: max(90.0, clamped.y - offset))
                if !map.terrain(at: north).isImpassable {
                    clamped = north
                    break
                }
            }
        }
        return clamped
    }

    func groupCentroid(at index: Int) -> Vec2 {
        guard groupDrafts.indices.contains(index), !groupDrafts[index].units.isEmpty else {
            return Vec2(x: 600, y: 900)
        }
        let sum = groupDrafts[index].units.reduce(Vec2.zero) { $0 + $1.position }
        return sum / Double(groupDrafts[index].units.count)
    }

    func groupFacing(at index: Int) -> Double {
        guard groupDrafts.indices.contains(index), let first = groupDrafts[index].units.first else {
            return 0
        }
        return first.facingRadians
    }

    /// 軍団内のいずれかの部隊をドラッグした際、所属する全部隊の相対位置を維持したまま連動移動
    func translateDeployGroup(at index: Int, deltaWorld: Vec2) {
        guard groupDrafts.indices.contains(index), !groupDrafts[index].units.isEmpty else { return }
        let map = currentScenario.mapData
        let minX = 90.0
        let maxX = map.widthMeters * 0.46
        let minY = 90.0
        let maxY = map.heightMeters - 90.0

        // 軍団全体がエリア外にはみ出さないよう共通移動量 dx, dy をクランプ（相方との距離感を崩さない！）
        var dx = deltaWorld.x
        var dy = deltaWorld.y
        for u in groupDrafts[index].units {
            if u.position.x + dx < minX { dx = max(dx, minX - u.position.x) }
            if u.position.x + dx > maxX { dx = min(dx, maxX - u.position.x) }
            if u.position.y + dy < minY { dy = max(dy, minY - u.position.y) }
            if u.position.y + dy > maxY { dy = min(dy, maxY - u.position.y) }
        }

        let candidates = groupDrafts[index].units.map { Vec2(x: $0.position.x + dx, y: $0.position.y + dy) }
        // 深い川に完全にハマる移動だけ拒否（川岸で止まる感覚）
        guard !candidates.contains(where: { map.terrain(at: $0).isImpassable }) else { return }

        for uIdx in groupDrafts[index].units.indices {
            groupDrafts[index].units[uIdx].position = candidates[uIdx]
        }
    }

    /// 本陣（総司令部）のドラッグ移動
    func moveHQDraft(to worldPos: Vec2) {
        hqGuardDraft.position = clampToDeploymentZone(worldPos, map: currentScenario.mapData)
    }

    /// 軍団の重心を中心に、隊列の相対配置を保ったまま指定角度へ旋回
    func rotateDeployGroup(at index: Int, toFacingRadians newAngle: Double) {
        guard groupDrafts.indices.contains(index), !groupDrafts[index].units.isEmpty else { return }
        let normalized = GeometryMath.normalizeAngle(newAngle)
        let oldAngle = groupFacing(at: index)
        let dTheta = GeometryMath.shortestAngleDelta(from: oldAngle, to: normalized)
        let center = groupCentroid(at: index)
        let map = currentScenario.mapData
        let cosA = cos(dTheta)
        let sinA = sin(dTheta)

        for uIdx in groupDrafts[index].units.indices {
            let rel = groupDrafts[index].units[uIdx].position - center
            let rotated = Vec2(
                x: center.x + rel.x * cosA - rel.y * sinA,
                y: center.y + rel.x * sinA + rel.y * cosA
            )
            groupDrafts[index].units[uIdx].position = clampToDeploymentZone(rotated, map: map)
            groupDrafts[index].units[uIdx].facingRadians = normalized
        }
    }

    /// 軍団内の隊列（並列横並び / 前後縦深）をワンタップ整形
    func arrangeGroupSubFormation(at index: Int, style: GroupSubFormation) {
        guard groupDrafts.indices.contains(index), !groupDrafts[index].units.isEmpty else { return }
        let center = groupCentroid(at: index)
        let angle = groupFacing(at: index)
        let forward = Vec2.fromAngle(angle)
        let right = Vec2.fromAngle(angle + .pi * 0.5)
        let map = currentScenario.mapData

        // 縦深時は「重装・長槍を前、投射・軽装を後ろ」に自然な順序で並べ替え
        let catalog = currentScenario.eraCatalog
        let sortedIndices: [Int]
        if style == .column {
            sortedIndices = groupDrafts[index].units.indices.sorted { a, b in
                let catA = catalog.archetype(id: groupDrafts[index].units[a].archetypeID)?.category ?? .heavyInfantry
                let catB = catalog.archetype(id: groupDrafts[index].units[b].archetypeID)?.category ?? .heavyInfantry
                let priority: (UnitCategory) -> Int = {
                    switch $0 {
                    case .heavyInfantry, .pikemen: return 0
                    case .lightInfantry:           return 1
                    case .ranged:                  return 2
                    case .lightCavalry, .heavyCavalry: return 3
                    }
                }
                return priority(catA) < priority(catB)
            }
        } else {
            sortedIndices = Array(groupDrafts[index].units.indices)
        }

        let n = sortedIndices.count
        for (slot, uIdx) in sortedIndices.enumerated() {
            let centered = Double(slot) - Double(n - 1) * 0.5
            let offset: Vec2
            switch style {
            case .abreast:
                offset = right * (centered * 125.0)
            case .column:
                // 先頭（slot=0）を前方に、後続を後方に配置
                offset = forward * (-centered * 115.0)
            }
            groupDrafts[index].units[uIdx].position = clampToDeploymentZone(center + offset, map: map)
            groupDrafts[index].units[uIdx].facingRadians = angle
        }
    }

    // MARK: - Battle Lifecycle (対陣フェーズ開始 → 開戦合図で一斉発動)

    func startBattle() {
        guard canLaunchBattle else { return }
        stopTimers()
        let eng = SimulationEngine(
            scenario: currentScenario,
            playerBuild: currentArmyPlan,
            enemyBuild: currentScenario.enemyPreset,
            seed: battleSeed,
            startInStandoff: true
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

    /// 軍用ラッパ / 法螺貝 / 角笛を鳴らして全軍の事前作戦を一斉発動
    func soundBattleSignal() {
        guard var eng = engine else { return }
        eng.soundBattleSignal(faction: .player)
        engine = eng
        tickVersion += 1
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

    private func startSimulationLoop() {
        simTask?.cancel()
        simTask = Task { [weak self] in
            while !Task.isCancelled {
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
