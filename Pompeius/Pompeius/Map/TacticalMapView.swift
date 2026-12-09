import Foundation
import PompeiusCore
import SpriteKit
import SwiftUI
import UIKit

/// SpriteKit 上で古地図・戦場の霧・部隊コマ（実寸 / 規模強調切替・選択軍団ハイライト・軍団番号バッジ）・使番を描画するシーン
final class TacticalMapScene: SKScene {
    private let mapData: BattlefieldMapData
    private let worldScale: CGFloat = 0.40 // 3000m -> 1200pt

    private let cameraNode = SKCameraNode()
    private let mapSpriteNode = SKSpriteNode()
    private let fogSpriteNode = SKSpriteNode()
    private let groupHighlightLayer = SKNode()
    private let unitsLayer = SKNode()
    private let messengersLayer = SKNode()
    private let selectionRing = SKShapeNode(circleOfRadius: 26)

    private var lastFogObserverCell: Int = -1
    private var lastFogVisibility: Double = -1

    var onUnitTapped: ((UUID) -> Void)?
    var onMapTappedForHQMove: ((Vec2) -> Void)?
    var isHQMoveMode: Bool = false

    private var renderedUnitPositions: [(id: UUID, scenePos: CGPoint)] = []

    init(mapData: BattlefieldMapData) {
        self.mapData = mapData
        let sceneSize = CGSize(
            width: CGFloat(mapData.widthMeters) * worldScale,
            height: CGFloat(mapData.heightMeters) * worldScale
        )
        super.init(size: sceneSize)
        self.scaleMode = .aspectFill
        self.backgroundColor = UIColor(red: 0.14, green: 0.13, blue: 0.11, alpha: 1.0)
        setupScene()
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupScene() {
        let parchmentImage = MapTextureRenderer.renderParchmentMap(map: mapData, pixelsPerCell: 6)
        let mapTexture = SKTexture(image: parchmentImage)
        mapTexture.filteringMode = .linear
        mapSpriteNode.texture = mapTexture
        mapSpriteNode.size = size
        mapSpriteNode.position = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        mapSpriteNode.zPosition = 0
        addChild(mapSpriteNode)

        for sector in mapData.sectors {
            let lbl = SKLabelNode(text: sector.name)
            lbl.fontName = "HiraginoSans-W6"
            lbl.fontSize = 13
            lbl.fontColor = UIColor(red: 0.28, green: 0.22, blue: 0.14, alpha: 0.62)
            lbl.position = toScene(sector.center)
            lbl.zPosition = 2
            addChild(lbl)
        }

        fogSpriteNode.size = size
        fogSpriteNode.position = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        fogSpriteNode.zPosition = 5
        addChild(fogSpriteNode)

        groupHighlightLayer.zPosition = 8
        addChild(groupHighlightLayer)

        unitsLayer.zPosition = 10
        addChild(unitsLayer)

        messengersLayer.zPosition = 14
        addChild(messengersLayer)

        selectionRing.strokeColor = UIColor.systemCyan
        selectionRing.lineWidth = 2.5
        selectionRing.fillColor = .clear
        selectionRing.zPosition = 13
        selectionRing.isHidden = true
        addChild(selectionRing)

        camera = cameraNode
        cameraNode.position = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        cameraNode.setScale(1.12)
        addChild(cameraNode)
    }

    func toScene(_ worldPos: Vec2) -> CGPoint {
        CGPoint(
            x: CGFloat(worldPos.x) * worldScale,
            y: CGFloat(mapData.heightMeters - worldPos.y) * worldScale
        )
    }

    func toWorld(_ scenePos: CGPoint) -> Vec2 {
        Vec2(
            x: Double(scenePos.x / worldScale),
            y: mapData.heightMeters - Double(scenePos.y / worldScale)
        )
    }

    // MARK: - Live Battle Rendering

    func syncLiveBattle(
        engine: SimulationEngine,
        selectedUnitID: UUID?,
        selectedGroupID: UUID?,
        groupNumbers: [UUID: Int],
        unitDisplayScale: UnitDisplayScale,
        godView: Bool
    ) {
        groupHighlightLayer.removeAllChildren()
        unitsLayer.removeAllChildren()
        messengersLayer.removeAllChildren()
        renderedUnitPositions.removeAll(keepingCapacity: true)
        selectionRing.isHidden = true

        let visibleIDs = godView ? Set(engine.units.map(\.id)) : engine.visibleUnitIDsFromHQ(for: .player)
        let intelCache = engine.intelligenceCache[.player] ?? [:]

        if godView {
            fogSpriteNode.isHidden = true
        } else {
            fogSpriteNode.isHidden = false
            if let hq = engine.units.first(where: { $0.faction == .player && $0.containsSupremeCommander }) {
                let hqCell = mapData.cellIndex(at: hq.position)
                let vis = engine.currentWeather.visibilityMeters
                if hqCell != lastFogObserverCell || abs(vis - lastFogVisibility) > 10.0 {
                    lastFogObserverCell = hqCell
                    lastFogVisibility = vis
                    let fogImg = MapTextureRenderer.renderFogOfWarMask(map: mapData, observerPosition: hq.position, visibilityMeters: vis)
                    let fogTex = SKTexture(image: fogImg)
                    fogTex.filteringMode = .linear
                    fogSpriteNode.texture = fogTex
                }
            }
        }

        // 選択中の軍団に属するユニットを線で軽く結び＆ハロー発光させる
        var highlightedPoints: [CGPoint] = []

        for unit in engine.units where !unit.isEliminated {
            let isVisible = visibleIDs.contains(unit.id)
            let isGroupHighlighted = (selectedGroupID != nil && unit.groupID == selectedGroupID && unit.faction == .player)
            let groupNum = unit.faction == .player ? groupNumbers[unit.groupID] : nil

            if !isVisible && unit.faction == .enemy {
                if let intel = intelCache[unit.id] {
                    drawUnitMarker(
                        id: unit.id,
                        pos: intel.reportedPosition,
                        facing: intel.reportedFacingRadians,
                        faction: .enemy,
                        category: unit.archetype.category,
                        soldiers: intel.reportedSoldiers,
                        frontageMeters: unit.frontageMeters,
                        routingState: intel.reportedRoutingState,
                        isHQ: unit.containsSupremeCommander,
                        isEngaged: false,
                        isStaleIntel: true,
                        staleMinute: intel.minuteFromMidnight,
                        exactNumbers: false,
                        groupNumber: nil,
                        isGroupHighlighted: false,
                        displayScale: unitDisplayScale
                    )
                }
                continue
            }

            let drawPos: Vec2
            let drawFacing: Double
            let drawSoldiers: Int
            let drawRouting: RoutingState
            let isStale: Bool
            let staleMinute: Int?

            if !isVisible && unit.faction == .player {
                let intel = intelCache[unit.id]
                drawPos = intel?.reportedPosition ?? unit.position
                drawFacing = intel?.reportedFacingRadians ?? unit.facingRadians
                drawSoldiers = intel?.reportedSoldiers ?? unit.aliveSoldiers
                drawRouting = intel?.reportedRoutingState ?? unit.routingState
                isStale = true
                staleMinute = intel?.minuteFromMidnight
            } else {
                drawPos = unit.position
                drawFacing = unit.facingRadians
                drawSoldiers = unit.aliveSoldiers
                drawRouting = unit.routingState
                isStale = false
                staleMinute = nil
            }

            if isGroupHighlighted {
                let pt = toScene(drawPos)
                highlightedPoints.append(pt)
                let halo = SKShapeNode(circleOfRadius: 30)
                halo.fillColor = UIColor.systemYellow.withAlphaComponent(0.22)
                halo.strokeColor = UIColor.systemYellow
                halo.lineWidth = 2.6
                halo.position = pt
                groupHighlightLayer.addChild(halo)
            }

            drawUnitMarker(
                id: unit.id,
                pos: drawPos,
                facing: drawFacing,
                faction: unit.faction,
                category: unit.archetype.category,
                soldiers: drawSoldiers,
                frontageMeters: unit.frontageMeters,
                routingState: drawRouting,
                isHQ: unit.containsSupremeCommander,
                isEngaged: !isStale && unit.isEngaged,
                isStaleIntel: isStale,
                staleMinute: staleMinute,
                exactNumbers: godView || unit.containsSupremeCommander,
                groupNumber: groupNum,
                isGroupHighlighted: isGroupHighlighted,
                displayScale: unitDisplayScale
            )

            if unit.id == selectedUnitID {
                selectionRing.position = toScene(drawPos)
                selectionRing.isHidden = false
            }
        }

        // 選択軍団の所属部隊同士を薄い破線コネクタで接続（一目で「この軍団だ」と視認可能）
        if highlightedPoints.count >= 2 {
            let linePath = CGMutablePath()
            linePath.move(to: highlightedPoints[0])
            for pt in highlightedPoints.dropFirst() {
                linePath.addLine(to: pt)
            }
            let dashed = linePath.copy(dashingWithPhase: 0, lengths: [6, 5])
            let connector = SKShapeNode(path: dashed)
            connector.strokeColor = UIColor.systemYellow.withAlphaComponent(0.75)
            connector.lineWidth = 2.0
            groupHighlightLayer.addChild(connector)
        }

        for msg in engine.messengers where godView || msg.faction == .player {
            let dot = SKShapeNode(circleOfRadius: 4.5)
            dot.fillColor = msg.faction == .player ? UIColor.systemYellow : UIColor.systemPink
            dot.strokeColor = .black
            dot.lineWidth = 1.0
            dot.position = toScene(msg.position)
            messengersLayer.addChild(dot)
        }
    }

    // MARK: - Post-Battle Review Rendering (神の視点・霧なしリプレイ)

    func syncReviewSnapshot(
        snapshot: TickSnapshot,
        unitMeta: [UUID: (category: UnitCategory, isHQ: Bool, groupNumber: Int?)],
        unitDisplayScale: UnitDisplayScale
    ) {
        fogSpriteNode.isHidden = true
        groupHighlightLayer.removeAllChildren()
        unitsLayer.removeAllChildren()
        messengersLayer.removeAllChildren()
        renderedUnitPositions.removeAll(keepingCapacity: true)
        selectionRing.isHidden = true

        for u in snapshot.units where u.aliveSoldiers > 0 {
            let meta = unitMeta[u.unitID] ?? (.heavyInfantry, false, nil)
            let frontage = GeometryMath.clamp(Double(u.aliveSoldiers) * 0.16, min: 22, max: 130)
            drawUnitMarker(
                id: u.unitID,
                pos: u.position,
                facing: u.facingRadians,
                faction: u.faction,
                category: meta.category,
                soldiers: u.aliveSoldiers,
                frontageMeters: frontage,
                routingState: u.routingState,
                isHQ: meta.isHQ,
                isEngaged: false,
                isStaleIntel: false,
                staleMinute: nil,
                exactNumbers: true,
                groupNumber: meta.groupNumber,
                isGroupHighlighted: false,
                displayScale: unitDisplayScale
            )
        }
    }

    // MARK: - Unit Visual Marker（実寸モード vs 相対規模強調＋向き突起モード）

    private func drawUnitMarker(
        id: UUID,
        pos: Vec2,
        facing: Double,
        faction: Faction,
        category: UnitCategory,
        soldiers: Int,
        frontageMeters: Double,
        routingState: RoutingState,
        isHQ: Bool,
        isEngaged: Bool,
        isStaleIntel: Bool,
        staleMinute: Int?,
        exactNumbers: Bool,
        groupNumber: Int?,
        isGroupHighlighted: Bool,
        displayScale: UnitDisplayScale
    ) {
        let scenePos = toScene(pos)
        renderedUnitPositions.append((id, scenePos))

        let container = SKNode()
        container.position = scenePos
        container.alpha = isStaleIntel ? 0.62 : (routingState == .routed ? 0.65 : 1.0)

        let bodyGroup = SKNode()
        bodyGroup.zRotation = CGFloat(-facing)

        let baseColor: UIColor = isHQ
            ? (faction == .player ? UIColor(red: 0.85, green: 0.60, blue: 0.10, alpha: 1.0) : UIColor(red: 0.65, green: 0.15, blue: 0.25, alpha: 1.0))
            : (faction == .player ? UIColor(red: 0.14, green: 0.42, blue: 0.86, alpha: 1.0) : UIColor(red: 0.80, green: 0.19, blue: 0.19, alpha: 1.0))

        let labelOffsetY: CGFloat

        if isHQ {
            let radius: CGFloat = displayScale == .emphasized ? 14.0 : 11.0
            let circle = SKShapeNode(circleOfRadius: radius)
            circle.fillColor = baseColor
            circle.strokeColor = .white
            circle.lineWidth = 2.0
            bodyGroup.addChild(circle)
            labelOffsetY = -(radius + 11)
        } else {
            let blockHeight: CGFloat
            let blockWidth: CGFloat
            if displayScale == .realScale {
                // 実寸モード：戦場縮尺（メートル）に忠実な正面幅と薄い縦深
                blockHeight = max(14.0, CGFloat(frontageMeters) * worldScale * 0.72)
                blockWidth = 10.5
            } else {
                // 規模強調モード：兵数の平方根に比例した分かりやすい相対ブロックサイズ
                let sizeRatio = CGFloat(sqrt(Double(max(80, soldiers)) / 400.0))
                blockHeight = max(20.0, min(52.0, 34.0 * sizeRatio))
                blockWidth = max(13.0, min(26.0, 18.0 * sizeRatio))
            }

            // 本体＋正面中央の「向き突起」シルエット（手書き案の凹凸型ブロック）
            let notchW: CGFloat = displayScale == .emphasized ? 6.0 : 4.0
            let notchH: CGFloat = max(7.0, blockHeight * 0.34)
            let hw = blockWidth * 0.5
            let hh = blockHeight * 0.5
            let nh = notchH * 0.5

            let shapePath = CGMutablePath()
            shapePath.move(to: CGPoint(x: -hw, y: -hh))
            shapePath.addLine(to: CGPoint(x: hw, y: -hh))
            shapePath.addLine(to: CGPoint(x: hw, y: -nh))
            shapePath.addLine(to: CGPoint(x: hw + notchW, y: -nh))
            shapePath.addLine(to: CGPoint(x: hw + notchW, y: nh))
            shapePath.addLine(to: CGPoint(x: hw, y: nh))
            shapePath.addLine(to: CGPoint(x: hw, y: hh))
            shapePath.addLine(to: CGPoint(x: -hw, y: hh))
            shapePath.closeSubpath()

            let body = SKShapeNode(path: shapePath)
            body.fillColor = isStaleIntel ? baseColor.withAlphaComponent(0.38) : baseColor
            body.strokeColor = isGroupHighlighted ? .systemYellow : (routingState == .routed ? .systemOrange : (isEngaged ? .systemYellow : .white))
            body.lineWidth = (isGroupHighlighted || isEngaged) ? 2.4 : 1.4
            bodyGroup.addChild(body)

            labelOffsetY = -(max(hh, hw) + 12)
        }
        container.addChild(bodyGroup)

        // 兵種アイコン略称
        let glyph = SKLabelNode(text: isHQ ? "本" : shortCategoryGlyph(category))
        glyph.fontName = "HiraginoSans-W6"
        glyph.fontSize = displayScale == .emphasized ? 10.5 : 9.0
        glyph.fontColor = .white
        glyph.verticalAlignmentMode = .center
        glyph.horizontalAlignmentMode = .center
        container.addChild(glyph)

        // 所属軍団番号バッジ（①②③）
        if let num = groupNumber {
            let badgePos = CGPoint(x: -14, y: 14)
            let circle = SKShapeNode(circleOfRadius: 7.5)
            circle.fillColor = isGroupHighlighted ? UIColor.systemYellow : UIColor(red: 0.10, green: 0.14, blue: 0.24, alpha: 0.92)
            circle.strokeColor = isGroupHighlighted ? .black : .white
            circle.lineWidth = 1.2
            circle.position = badgePos
            container.addChild(circle)

            let numLabel = SKLabelNode(text: "\(num)")
            numLabel.fontName = "Menlo-Bold"
            numLabel.fontSize = 9.5
            numLabel.fontColor = isGroupHighlighted ? .black : .white
            numLabel.verticalAlignmentMode = .center
            numLabel.horizontalAlignmentMode = .center
            numLabel.position = badgePos
            container.addChild(numLabel)
        }

        // 兵数＆状態ラベル
        let displaySoldiers = exactNumbers ? "\(soldiers)" : "~\(max(50, Int((Double(soldiers) / 50.0).rounded()) * 50))"
        let suffix: String
        if routingState == .routed {
            suffix = " !"
        } else if let m = staleMinute {
            suffix = " (\(GameStore.formatClock(minuteFromMidnight: m)))"
        } else if isStaleIntel {
            suffix = "?"
        } else {
            suffix = ""
        }

        let badgeLabel = SKLabelNode(text: "\(displaySoldiers)\(suffix)")
        badgeLabel.fontName = "Menlo-Bold"
        badgeLabel.fontSize = 9.5
        badgeLabel.fontColor = routingState == .routed ? .systemOrange : .white
        badgeLabel.verticalAlignmentMode = .center
        badgeLabel.position = CGPoint(x: 0, y: labelOffsetY)

        let bgWidth = max(28, badgeLabel.frame.width + 8)
        let bg = SKShapeNode(rectOf: CGSize(width: bgWidth, height: 13), cornerRadius: 3)
        bg.fillColor = UIColor.black.withAlphaComponent(0.74)
        bg.strokeColor = .clear
        bg.position = badgeLabel.position
        container.addChild(bg)
        container.addChild(badgeLabel)

        unitsLayer.addChild(container)
    }

    private func shortCategoryGlyph(_ cat: UnitCategory) -> String {
        switch cat {
        case .heavyInfantry: return "重"
        case .lightInfantry: return "軽"
        case .pikemen:       return "槍"
        case .ranged:        return "射"
        case .lightCavalry:  return "騎"
        case .heavyCavalry:  return "重騎"
        }
    }

    func panCamera(translation: CGPoint) {
        let scale = cameraNode.xScale
        let nextX = GeometryMath.clamp(Double(cameraNode.position.x - translation.x * scale), min: 100, max: Double(size.width - 100))
        let nextY = GeometryMath.clamp(Double(cameraNode.position.y + translation.y * scale), min: 80, max: Double(size.height - 80))
        cameraNode.position = CGPoint(x: nextX, y: nextY)
    }

    func zoomCamera(scaleFactor: CGFloat) {
        let newScale = GeometryMath.clamp(Double(cameraNode.xScale / scaleFactor), min: 0.45, max: 1.65)
        cameraNode.setScale(CGFloat(newScale))
    }

    func handleTap(atViewPoint viewPoint: CGPoint) {
        let scenePoint = convertPoint(fromView: viewPoint)
        if isHQMoveMode {
            onMapTappedForHQMove?(toWorld(scenePoint))
            return
        }

        var nearestID: UUID?
        var minDist: CGFloat = 34.0 * cameraNode.xScale
        for item in renderedUnitPositions {
            let d = hypot(item.scenePos.x - scenePoint.x, item.scenePos.y - scenePoint.y)
            if d < minDist {
                minDist = d
                nearestID = item.id
            }
        }
        if let nearestID {
            onUnitTapped?(nearestID)
        }
    }
}

/// SwiftUI からピンチズーム・スワイプパン・タップ付きで TacticalMapScene を表示するラッパー
struct TacticalMapView: UIViewRepresentable {
    let mapData: BattlefieldMapData
    let liveEngine: SimulationEngine?
    let selectedUnitID: UUID?
    let selectedGroupID: UUID?
    let groupNumbers: [UUID: Int]
    let unitDisplayScale: UnitDisplayScale
    let godView: Bool
    let isHQMoveMode: Bool
    let tickVersion: Int
    let reviewSnapshot: TickSnapshot?
    let reviewUnitMeta: [UUID: (category: UnitCategory, isHQ: Bool, groupNumber: Int?)]
    var onUnitTapped: ((UUID) -> Void)?
    var onMapTappedForHQMove: ((Vec2) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> SKView {
        let view = SKView()
        view.ignoresSiblingOrder = true
        view.preferredFramesPerSecond = 60

        let scene = TacticalMapScene(mapData: mapData)
        scene.onUnitTapped = onUnitTapped
        scene.onMapTappedForHQMove = onMapTappedForHQMove
        view.presentScene(scene)
        context.coordinator.scene = scene

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(pinch)
        view.addGestureRecognizer(tap)

        return view
    }

    func updateUIView(_ uiView: SKView, context: Context) {
        guard let scene = context.coordinator.scene else { return }
        scene.isHQMoveMode = isHQMoveMode
        scene.onUnitTapped = onUnitTapped
        scene.onMapTappedForHQMove = onMapTappedForHQMove

        if let snapshot = reviewSnapshot {
            scene.syncReviewSnapshot(snapshot: snapshot, unitMeta: reviewUnitMeta, unitDisplayScale: unitDisplayScale)
        } else if let engine = liveEngine {
            scene.syncLiveBattle(
                engine: engine,
                selectedUnitID: selectedUnitID,
                selectedGroupID: selectedGroupID,
                groupNumbers: groupNumbers,
                unitDisplayScale: unitDisplayScale,
                godView: godView
            )
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var scene: TacticalMapScene?

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let translation = gesture.translation(in: view)
            scene?.panCamera(translation: translation)
            gesture.setTranslation(.zero, in: view)
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            scene?.zoomCamera(scaleFactor: gesture.scale)
            gesture.scale = 1.0
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view else { return }
            let point = gesture.location(in: view)
            scene?.handleTap(atViewPoint: point)
        }
    }
}
