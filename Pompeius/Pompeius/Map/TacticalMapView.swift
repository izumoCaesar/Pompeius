import Foundation
import PompeiusCore
import SpriteKit
import SwiftUI
import UIKit

/// SpriteKit 上で古地図・戦場の霧・部隊コマ（向き・動的正面幅・兵数・士気）・使番を描画するシーン
final class TacticalMapScene: SKScene {
    private let mapData: BattlefieldMapData
    private let worldScale: CGFloat = 0.40 // 3000m -> 1200pt

    private let cameraNode = SKCameraNode()
    private let mapSpriteNode = SKSpriteNode()
    private let fogSpriteNode = SKSpriteNode()
    private let unitsLayer = SKNode()
    private let messengersLayer = SKNode()
    private let selectionRing = SKShapeNode(circleOfRadius: 24)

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
        // 1. 古地図ベーステクスチャ
        let parchmentImage = MapTextureRenderer.renderParchmentMap(map: mapData, pixelsPerCell: 6)
        let mapTexture = SKTexture(image: parchmentImage)
        mapTexture.filteringMode = .linear
        mapSpriteNode.texture = mapTexture
        mapSpriteNode.size = size
        mapSpriteNode.position = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        mapSpriteNode.zPosition = 0
        addChild(mapSpriteNode)

        // セクターラベル
        for sector in mapData.sectors {
            let lbl = SKLabelNode(text: sector.name)
            lbl.fontName = "HiraginoSans-W6"
            lbl.fontSize = 13
            lbl.fontColor = UIColor(red: 0.30, green: 0.24, blue: 0.16, alpha: 0.65)
            lbl.position = toScene(sector.center)
            lbl.zPosition = 2
            addChild(lbl)
        }

        // 2. 戦場の霧レイヤー
        fogSpriteNode.size = size
        fogSpriteNode.position = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        fogSpriteNode.zPosition = 5
        addChild(fogSpriteNode)

        // 3. 部隊・伝令・選択リング
        unitsLayer.zPosition = 10
        addChild(unitsLayer)

        messengersLayer.zPosition = 14
        addChild(messengersLayer)

        selectionRing.strokeColor = UIColor.systemYellow
        selectionRing.lineWidth = 2.5
        selectionRing.fillColor = .clear
        selectionRing.zPosition = 12
        selectionRing.isHidden = true
        addChild(selectionRing)

        // 4. カメラ初期設定（マップ全体が見渡せる位置・倍率）
        camera = cameraNode
        cameraNode.position = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        cameraNode.setScale(1.15)
        addChild(cameraNode)
    }

    // MARK: - Coordinate Conversion (Core: Y下向き -> SpriteKit: Y上向き)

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
        godView: Bool
    ) {
        unitsLayer.removeAllChildren()
        messengersLayer.removeAllChildren()
        renderedUnitPositions.removeAll(keepingCapacity: true)
        selectionRing.isHidden = true

        let visibleIDs = godView ? Set(engine.units.map(\.id)) : engine.visibleUnitIDsFromHQ(for: .player)
        let intelCache = engine.intelligenceCache[.player] ?? [:]

        // 戦場の霧テクスチャ更新（本陣位置または視界が変わった時だけ再生成して高速維持）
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

        // 部隊コマ描画
        for unit in engine.units where !unit.isEliminated {
            let isVisible = visibleIDs.contains(unit.id)

            if !isVisible && unit.faction == .enemy {
                // 視界外の敵は非表示（使番偵察報告があれば過去ゴースト表示）
                if let intel = intelCache[unit.id] {
                    drawUnitMarker(
                        id: unit.id,
                        pos: intel.reportedPosition,
                        facing: intel.reportedFacingRadians,
                        faction: .enemy,
                        category: unit.archetype.category,
                        soldiers: intel.reportedSoldiers,
                        frontageMeters: unit.frontageMeters,
                        morale: intel.reportedMorale,
                        routingState: intel.reportedRoutingState,
                        isHQ: unit.containsSupremeCommander,
                        isEngaged: false,
                        isStaleIntel: true,
                        staleMinute: intel.minuteFromMidnight,
                        exactNumbers: false
                    )
                }
                continue
            }

            if !isVisible && unit.faction == .player {
                // 視界外の味方は最新伝令スナップショットまたは薄い推定位置で表示
                let intel = intelCache[unit.id]
                drawUnitMarker(
                    id: unit.id,
                    pos: intel?.reportedPosition ?? unit.position,
                    facing: intel?.reportedFacingRadians ?? unit.facingRadians,
                    faction: .player,
                    category: unit.archetype.category,
                    soldiers: intel?.reportedSoldiers ?? unit.aliveSoldiers,
                    frontageMeters: unit.frontageMeters,
                    morale: intel?.reportedMorale ?? unit.morale,
                    routingState: intel?.reportedRoutingState ?? unit.routingState,
                    isHQ: unit.containsSupremeCommander,
                    isEngaged: false,
                    isStaleIntel: true,
                    staleMinute: intel?.minuteFromMidnight,
                    exactNumbers: false
                )
                continue
            }

            drawUnitMarker(
                id: unit.id,
                pos: unit.position,
                facing: unit.facingRadians,
                faction: unit.faction,
                category: unit.archetype.category,
                soldiers: unit.aliveSoldiers,
                frontageMeters: unit.frontageMeters,
                morale: unit.morale,
                routingState: unit.routingState,
                isHQ: unit.containsSupremeCommander,
                isEngaged: unit.isEngaged,
                isStaleIntel: false,
                staleMinute: nil,
                exactNumbers: godView || unit.containsSupremeCommander
            )

            if unit.id == selectedUnitID {
                selectionRing.position = toScene(unit.position)
                selectionRing.isHidden = false
            }
        }

        // 飛行中の使番（伝令）を描画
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
        unitMeta: [UUID: (category: UnitCategory, isHQ: Bool)]
    ) {
        fogSpriteNode.isHidden = true
        unitsLayer.removeAllChildren()
        messengersLayer.removeAllChildren()
        renderedUnitPositions.removeAll(keepingCapacity: true)
        selectionRing.isHidden = true

        for u in snapshot.units where u.aliveSoldiers > 0 {
            let meta = unitMeta[u.unitID] ?? (.heavyInfantry, false)
            let frontage = GeometryMath.clamp(Double(u.aliveSoldiers) * 0.16, min: 22, max: 130)
            drawUnitMarker(
                id: u.unitID,
                pos: u.position,
                facing: u.facingRadians,
                faction: u.faction,
                category: meta.category,
                soldiers: u.aliveSoldiers,
                frontageMeters: frontage,
                morale: u.morale,
                routingState: u.routingState,
                isHQ: meta.isHQ,
                isEngaged: false,
                isStaleIntel: false,
                staleMinute: nil,
                exactNumbers: true
            )
        }
    }

    // MARK: - Unit Visual Marker

    private func drawUnitMarker(
        id: UUID,
        pos: Vec2,
        facing: Double,
        faction: Faction,
        category: UnitCategory,
        soldiers: Int,
        frontageMeters: Double,
        morale: Double,
        routingState: RoutingState,
        isHQ: Bool,
        isEngaged: Bool,
        isStaleIntel: Bool,
        staleMinute: Int?,
        exactNumbers: Bool
    ) {
        let scenePos = toScene(pos)
        renderedUnitPositions.append((id, scenePos))

        let container = SKNode()
        container.position = scenePos
        container.alpha = isStaleIntel ? 0.55 : (routingState == .routed ? 0.65 : 1.0)

        let bodyGroup = SKNode()
        bodyGroup.zRotation = CGFloat(-facing) // CoreのY下向き角をSpriteKitのY上向き角へ反転

        let baseColor: UIColor = isHQ
            ? (faction == .player ? UIColor(red: 0.85, green: 0.60, blue: 0.10, alpha: 1.0) : UIColor(red: 0.65, green: 0.15, blue: 0.25, alpha: 1.0))
            : (faction == .player ? UIColor(red: 0.14, green: 0.42, blue: 0.86, alpha: 1.0) : UIColor(red: 0.80, green: 0.19, blue: 0.19, alpha: 1.0))

        if isHQ {
            let circle = SKShapeNode(circleOfRadius: 12)
            circle.fillColor = baseColor
            circle.strokeColor = .white
            circle.lineWidth = 2.0
            bodyGroup.addChild(circle)
        } else {
            // 動的正面幅を視覚化（兵数が減ると幅が細くなり側面露出が見える）
            let blockHeight = max(18.0, CGFloat(frontageMeters) * worldScale * 0.82)
            let blockWidth: CGFloat = 13.0
            let rect = SKShapeNode(rectOf: CGSize(width: blockWidth, height: blockHeight), cornerRadius: 2.5)
            rect.fillColor = isStaleIntel ? baseColor.withAlphaComponent(0.35) : baseColor
            rect.strokeColor = routingState == .routed ? .systemOrange : (isEngaged ? .systemYellow : .white)
            rect.lineWidth = isEngaged ? 2.2 : 1.3
            bodyGroup.addChild(rect)

            // 正面（Facing）を示す向き矢印
            let arrowPath = CGMutablePath()
            arrowPath.move(to: CGPoint(x: blockWidth * 0.5, y: 0))
            arrowPath.addLine(to: CGPoint(x: blockWidth * 0.5 + 10, y: 0))
            arrowPath.addLine(to: CGPoint(x: blockWidth * 0.5 + 5.5, y: 3.5))
            arrowPath.move(to: CGPoint(x: blockWidth * 0.5 + 10, y: 0))
            arrowPath.addLine(to: CGPoint(x: blockWidth * 0.5 + 5.5, y: -3.5))
            let arrow = SKShapeNode(path: arrowPath)
            arrow.strokeColor = faction == .player ? UIColor(red: 0.72, green: 0.86, blue: 1.0, alpha: 1.0) : UIColor(red: 1.0, green: 0.76, blue: 0.76, alpha: 1.0)
            arrow.lineWidth = 1.8
            bodyGroup.addChild(arrow)
        }
        container.addChild(bodyGroup)

        // 兵種アイコン略称
        let glyph = SKLabelNode(text: isHQ ? "本" : shortCategoryGlyph(category))
        glyph.fontName = "HiraginoSans-W6"
        glyph.fontSize = 9.5
        glyph.fontColor = .white
        glyph.verticalAlignmentMode = .center
        glyph.horizontalAlignmentMode = .center
        container.addChild(glyph)

        // 兵数＆状態ラベル
        let displaySoldiers = exactNumbers ? "\(soldiers)" : "約\(max(50, Int((Double(soldiers) / 50.0).rounded()) * 50))"
        let suffix: String
        if routingState == .routed {
            suffix = " 潰走"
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
        badgeLabel.position = CGPoint(x: 0, y: -21)

        let bgWidth = max(30, badgeLabel.frame.width + 8)
        let bg = SKShapeNode(rectOf: CGSize(width: bgWidth, height: 13), cornerRadius: 3)
        bg.fillColor = UIColor.black.withAlphaComponent(0.68)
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

    // MARK: - Camera Pan / Zoom / Tap Handling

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
    let godView: Bool
    let isHQMoveMode: Bool
    let tickVersion: Int
    let reviewSnapshot: TickSnapshot?
    let reviewUnitMeta: [UUID: (category: UnitCategory, isHQ: Bool)]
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
            scene.syncReviewSnapshot(snapshot: snapshot, unitMeta: reviewUnitMeta)
        } else if let engine = liveEngine {
            scene.syncLiveBattle(engine: engine, selectedUnitID: selectedUnitID, godView: godView)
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
