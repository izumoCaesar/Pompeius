import CoreGraphics
import Foundation
import PompeiusCore
import UIKit

/// 事前ベイク済みの BattlefieldMapData（25m標高＋地形メッシュ）から
/// バイリニア補間で滑らかな等高線・陰影起伏の古地図テクスチャと戦場の霧マスクを生成するレンダラ
enum MapTextureRenderer {

    /// 古地図風ベース地形マップを生成（ピクセル単位のバイリニア標高補間で滑らかな等高線を描画）
    static func renderParchmentMap(map: BattlefieldMapData, pixelsPerCell: Int = 6) -> UIImage {
        let width = map.columns * pixelsPerCell
        let height = map.rows * pixelsPerCell
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var rgba = [UInt8](repeating: 255, count: width * height * 4)

        let minElev = Double(map.elevationsMeters.min() ?? 0)
        let maxElev = Double(max(Int(minElev) + 1, Int(map.elevationsMeters.max() ?? 60)))
        let elevSpan = max(1.0, maxElev - minElev)

        @inline(__always)
        func sampleSmoothElevation(gx: Double, gy: Double) -> Double {
            let x = GeometryMath.clamp(gx, min: 0, max: Double(map.columns - 1))
            let y = GeometryMath.clamp(gy, min: 0, max: Double(map.rows - 1))
            let c0 = Int(floor(x))
            let r0 = Int(floor(y))
            let c1 = min(map.columns - 1, c0 + 1)
            let r1 = min(map.rows - 1, r0 + 1)
            let fx = x - Double(c0)
            let fy = y - Double(r0)

            let e00 = Double(map.elevationsMeters[r0 * map.columns + c0])
            let e10 = Double(map.elevationsMeters[r0 * map.columns + c1])
            let e01 = Double(map.elevationsMeters[r1 * map.columns + c0])
            let e11 = Double(map.elevationsMeters[r1 * map.columns + c1])

            let top = e00 + (e10 - e00) * fx
            let bottom = e01 + (e11 - e01) * fx
            return top + (bottom - top) * fy
        }

        let invPPC = 1.0 / Double(pixelsPerCell)
        let contourInterval = 12.0

        for py in 0..<height {
            let gy = (Double(py) + 0.5) * invPPC - 0.5
            let cellRow = min(map.rows - 1, py / pixelsPerCell)
            let isHGrid = (py % (pixelsPerCell * 10) == 0)

            for px in 0..<width {
                let gx = (Double(px) + 0.5) * invPPC - 0.5
                let cellCol = min(map.columns - 1, px / pixelsPerCell)
                let terrain = map.terrainTypes[cellRow * map.columns + cellCol]

                let elev = sampleSmoothElevation(gx: gx, gy: gy)
                let elevRight = sampleSmoothElevation(gx: gx + invPPC, gy: gy)
                let elevDown = sampleSmoothElevation(gx: gx, gy: gy + invPPC)
                let normElev = (elev - minElev) / elevSpan

                // 滑らかな北西光ヒルシェード
                let dx = (elevRight - elev) * Double(pixelsPerCell)
                let dy = (elevDown - elev) * Double(pixelsPerCell)
                let slopeShade = GeometryMath.clamp((-dx - dy) * 0.018, min: -0.14, max: 0.14)

                // ベース羊皮紙色
                var red = 225.0 + normElev * 15.0 + slopeShade * 95.0
                var green = 213.0 + normElev * 6.0 + slopeShade * 90.0
                var blue = 183.0 - normElev * 16.0 + slopeShade * 75.0

                switch terrain {
                case .plain:
                    break
                case .road:
                    red = 198; green = 182; blue = 152
                case .forest:
                    red = 118 + slopeShade * 55; green = 148 + slopeShade * 55; blue = 100 + slopeShade * 42
                case .shallowRiver:
                    red = 108; green = 164; blue = 196
                case .deepRiver:
                    red = 64; green = 114; blue = 160
                case .marsh:
                    red = 146; green = 154; blue = 122
                case .fieldFortification:
                    red = 112; green = 84; blue = 54
                case .ditch:
                    red = 126; green = 114; blue = 96
                }

                // ピクセル単位で滑らかな等高線（12m刻み）
                if terrain != .deepRiver && terrain != .shallowRiver {
                    let b0 = Int(floor(elev / contourInterval))
                    let bR = Int(floor(elevRight / contourInterval))
                    let bD = Int(floor(elevDown / contourInterval))
                    if b0 != bR || b0 != bD {
                        red *= 0.76
                        green *= 0.73
                        blue *= 0.68
                    }
                }

                // 250m戦術方眼ライン
                let isGrid = isHGrid || (px % (pixelsPerCell * 10) == 0)
                if isGrid {
                    red *= 0.91
                    green *= 0.91
                    blue *= 0.91
                }

                let offset = (py * width + px) * 4
                rgba[offset]     = UInt8(GeometryMath.clamp(red, min: 0, max: 255))
                rgba[offset + 1] = UInt8(GeometryMath.clamp(green, min: 0, max: 255))
                rgba[offset + 2] = UInt8(GeometryMath.clamp(blue, min: 0, max: 255))
                rgba[offset + 3] = 255
            }
        }

        let provider = CGDataProvider(data: Data(rgba) as CFData)!
        let cgImage = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )!
        return UIImage(cgImage: cgImage)
    }

    /// 本陣からの視線判定（丘陵・森林遮蔽＋天候視界）に基づく「戦場の霧」マスクテクスチャ生成
    static func renderFogOfWarMask(
        map: BattlefieldMapData,
        observerPosition: Vec2,
        visibilityMeters: Double
    ) -> UIImage {
        let stride = 2
        let cols = max(1, map.columns / stride)
        let rows = max(1, map.rows / stride)
        var rgba = [UInt8](repeating: 0, count: cols * rows * 4)

        for r in 0..<rows {
            for c in 0..<cols {
                let sample = Vec2(
                    x: (Double(c * stride) + 1.0) * map.cellSizeMeters,
                    y: (Double(r * stride) + 1.0) * map.cellSizeMeters
                )
                let visible = map.hasLineOfSight(
                    from: observerPosition,
                    to: sample,
                    maxVisibilityMeters: visibilityMeters
                )
                let offset = (r * cols + c) * 4
                if visible {
                    rgba[offset] = 0
                    rgba[offset + 1] = 0
                    rgba[offset + 2] = 0
                    rgba[offset + 3] = 0
                } else {
                    let alpha: UInt8 = 152
                    rgba[offset] = 20
                    rgba[offset + 1] = 22
                    rgba[offset + 2] = 28
                    rgba[offset + 3] = alpha
                }
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let provider = CGDataProvider(data: Data(rgba) as CFData)!
        let cgImage = CGImage(
            width: cols,
            height: rows,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: cols * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )!
        return UIImage(cgImage: cgImage)
    }
}
