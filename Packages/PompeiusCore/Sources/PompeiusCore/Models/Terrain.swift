import Foundation

/// 25mメッシュ各マスの地形属性（v1.0では野戦築城・堀までサポート）
public enum TerrainCellType: UInt8, Codable, Hashable, Sendable, CaseIterable {
    case plain = 0
    case forest = 1
    case shallowRiver = 2
    case deepRiver = 3
    case marsh = 4
    case road = 5
    case fieldFortification = 6  // アレシア風の野戦柵・逆茂木・土塁
    case ditch = 7               // 堀

    /// 歩兵の基本移動速度倍率
    public var infantrySpeedMultiplier: Double {
        switch self {
        case .plain:              return 1.00
        case .road:               return 1.15
        case .forest:             return 0.72
        case .shallowRiver:       return 0.50
        case .deepRiver:          return 0.00
        case .marsh:              return 0.45
        case .fieldFortification: return 0.40
        case .ditch:              return 0.55
        }
    }

    /// 騎兵への追加ペナルティ倍率（1.0がペナルティなし）
    public var cavalryExtraPenalty: Double {
        switch self {
        case .plain, .road:       return 1.00
        case .forest:             return 0.45
        case .shallowRiver:       return 0.40
        case .deepRiver:          return 0.00
        case .marsh:              return 0.30
        case .fieldFortification: return 0.25
        case .ditch:              return 0.35
        }
    }

    /// 防御側ボーナス倍率（1.0が基準）
    public var defenseBonusMultiplier: Double {
        switch self {
        case .plain, .road:       return 1.00
        case .forest:             return 1.18
        case .shallowRiver:       return 0.80  // 渡河中は極めて脆弱
        case .deepRiver:          return 1.00
        case .marsh:              return 0.85
        case .fieldFortification: return 1.45  // 柵・土塁の内側・上での強力な防御補正
        case .ditch:              return 0.82
        }
    }

    /// 視界（Line of Sight）を遮蔽するか
    public var obscuresLineOfSight: Bool {
        self == .forest
    }

    /// 通行不能か
    public var isImpassable: Bool {
        self == .deepRiver
    }
}

public enum SectorRole: String, Codable, Hashable, Sendable {
    case leftWing
    case center
    case rightWing
    case highGround
    case rear
    case objective
}

/// 抽象コマンドで指定できる戦場エリアラベル
public struct BattlefieldSector: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let center: Vec2
    public let radiusMeters: Double
    public let role: SectorRole

    public init(id: String, name: String, center: Vec2, radiusMeters: Double, role: SectorRole) {
        self.id = id
        self.name = name
        self.center = center
        self.radiusMeters = radiusMeters
        self.role = role
    }
}

/// 事前ベイク済みの実地形メッシュデータ（1戦場あたり約30〜75KB）
public struct BattlefieldMapData: Codable, Equatable, Sendable {
    public let originLat: Double
    public let originLon: Double
    public let cellSizeMeters: Double
    public let columns: Int
    public let rows: Int
    public let elevationsMeters: [Int16]
    public let terrainTypes: [TerrainCellType]
    public let sectors: [BattlefieldSector]

    public var widthMeters: Double { Double(columns) * cellSizeMeters }
    public var heightMeters: Double { Double(rows) * cellSizeMeters }

    public init(
        originLat: Double,
        originLon: Double,
        cellSizeMeters: Double = 25.0,
        columns: Int,
        rows: Int,
        elevationsMeters: [Int16],
        terrainTypes: [TerrainCellType],
        sectors: [BattlefieldSector]
    ) {
        precondition(elevationsMeters.count == columns * rows, "Elevation count must match columns * rows")
        precondition(terrainTypes.count == columns * rows, "Terrain count must match columns * rows")
        self.originLat = originLat
        self.originLon = originLon
        self.cellSizeMeters = cellSizeMeters
        self.columns = columns
        self.rows = rows
        self.elevationsMeters = elevationsMeters
        self.terrainTypes = terrainTypes
        self.sectors = sectors
    }

    public func clampPosition(_ pos: Vec2) -> Vec2 {
        Vec2(
            x: GeometryMath.clamp(pos.x, min: 15.0, max: widthMeters - 15.0),
            y: GeometryMath.clamp(pos.y, min: 15.0, max: heightMeters - 15.0)
        )
    }

    public func cellCoordinates(at pos: Vec2) -> (col: Int, row: Int) {
        let col = max(0, min(columns - 1, Int(pos.x / cellSizeMeters)))
        let row = max(0, min(rows - 1, Int(pos.y / cellSizeMeters)))
        return (col, row)
    }

    public func cellIndex(at pos: Vec2) -> Int {
        let (col, row) = cellCoordinates(at: pos)
        return row * columns + col
    }

    public func elevation(at pos: Vec2) -> Double {
        Double(elevationsMeters[cellIndex(at: pos)])
    }

    public func terrain(at pos: Vec2) -> TerrainCellType {
        terrainTypes[cellIndex(at: pos)]
    }

    /// 2点間の視界判定（距離上限・丘陵による遮蔽・森林透過限界を考慮）
    public func hasLineOfSight(
        from observer: Vec2,
        to target: Vec2,
        maxVisibilityMeters: Double,
        observerHeightBonusMeters: Double = 6.0
    ) -> Bool {
        let dist = observer.distance(to: target)
        if dist > maxVisibilityMeters { return false }
        if dist <= cellSizeMeters { return true }

        let steps = max(2, Int(ceil(dist / cellSizeMeters)))
        let z0 = elevation(at: observer) + observerHeightBonusMeters
        let z1 = elevation(at: target) + 2.0

        var forestDepthCells = 0
        for step in 1..<steps {
            let t = Double(step) / Double(steps)
            let sample = observer + (target - observer) * t
            let terrainElevation = elevation(at: sample)
            let sightlineHeight = z0 + (z1 - z0) * t

            // 途中の地形が視線より明確に高ければ丘の裏側（死角）
            if terrainElevation > sightlineHeight + 3.0 {
                return false
            }

            // 森林を2セル（50m）以上通過する奥は見通せない
            if terrain(at: sample).obscuresLineOfSight {
                forestDepthCells += 1
                if forestDepthCells >= 2 {
                    return false
                }
            }
        }
        return true
    }

    /// 検証・テスト用の完全平地マップ生成
    public static func flatPlain(
        columns: Int = 120,
        rows: Int = 72,
        cellSizeMeters: Double = 25.0
    ) -> BattlefieldMapData {
        let count = columns * rows
        let w = Double(columns) * cellSizeMeters
        let h = Double(rows) * cellSizeMeters
        return BattlefieldMapData(
            originLat: 39.29,
            originLon: 22.38,
            cellSizeMeters: cellSizeMeters,
            columns: columns,
            rows: rows,
            elevationsMeters: Array(repeating: 0, count: count),
            terrainTypes: Array(repeating: .plain, count: count),
            sectors: [
                BattlefieldSector(id: "left", name: "左翼", center: Vec2(x: w * 0.5, y: h * 0.2), radiusMeters: 350, role: .leftWing),
                BattlefieldSector(id: "center", name: "中央", center: Vec2(x: w * 0.5, y: h * 0.5), radiusMeters: 350, role: .center),
                BattlefieldSector(id: "right", name: "右翼", center: Vec2(x: w * 0.5, y: h * 0.8), radiusMeters: 350, role: .rightWing)
            ]
        )
    }

    /// 検証用：片側が高台になった斜面マップ（左半分が高台、右半分が低地）
    public static func eastWestSlope(
        columns: Int = 120,
        rows: Int = 72,
        cellSizeMeters: Double = 25.0,
        westElevation: Int16 = 50,
        eastElevation: Int16 = 0
    ) -> BattlefieldMapData {
        var elevations = Array(repeating: eastElevation, count: columns * rows)
        for r in 0..<rows {
            for c in 0..<columns {
                if c < columns / 2 {
                    elevations[r * columns + c] = westElevation
                }
            }
        }
        return BattlefieldMapData(
            originLat: 35.36,
            originLon: 136.46,
            cellSizeMeters: cellSizeMeters,
            columns: columns,
            rows: rows,
            elevationsMeters: elevations,
            terrainTypes: Array(repeating: .plain, count: columns * rows),
            sectors: BattlefieldMapData.flatPlain(columns: columns, rows: rows, cellSizeMeters: cellSizeMeters).sectors
        )
    }
}
