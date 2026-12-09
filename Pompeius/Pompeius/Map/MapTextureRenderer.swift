import CoreGraphics
import Foundation
import PompeiusCore
import UIKit

/// 事前ベイク済みの BattlefieldMapData（25m標高＋地形メッシュ）から
/// 古地図風の陰影起伏・等高線マップ画像と、戦場の霧マスク画像を生成するレンダラ
enum MapTextureRenderer {

    /// 古地図風ベース地形マップを生成（シナリオ開始時に1回だけ生成してキャッシュ）
    static func renderParchmentMap(map: BattlefieldMapData, pixelsPerCell: Int = 6) -> UIImage {
        let width = map.columns * pixelsPerCell
        let height = map.rows * pixelsPerCell
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var rgba = [UInt8](repeating: 255, count: width * height * 4)

        let minElev = Double(map.elevationsMeters.min() ?? 0)
        let maxElev = Double(max(Int(minElev) + 1, Int(map.elevationsMeters.max() ?? 60)))
        let elevSpan = max(1.0, maxElev - minElev)

        for r in 0..<map.rows {
            for c in 0..<map.columns {
                let idx = r * map.columns + c
                let elev = Double(map.elevationsMeters[idx])
                let normElev = (elev - minElev) / elevSpan
                let terrain = map.terrainTypes[idx]

                // 北西からの簡易ヒルシェード（陰影起伏）
                let leftElev = c > 0 ? Double(map.elevationsMeters[r * map.columns + (c - 1)]) : elev
                let upElev = r > 0 ? Double(map.elevationsMeters[(r - 1) * map.columns + c]) : elev
                let slopeShade = GeometryMath.clamp(((elev - leftElev) + (elev - upElev)) * 0.015, min: -0.14, max: 0.14)

                // ベース羊皮紙色（低地は落ち着いた茶ベージュ、高台は明るい黄土色）
                var red = 224.0 + normElev * 16.0 + slopeShade * 95.0
                var green = 212.0 + normElev * 6.0 + slopeShade * 90.0
                var blue = 182.0 - normElev * 16.0 + slopeShade * 75.0

                switch terrain {
                case .plain:
                    break
                case .road:
                    red = 198; green = 182; blue = 152
                case .forest:
                    red = 122 + slopeShade * 50; green = 152 + slopeShade * 50; blue = 104 + slopeShade * 40
                case .shallowRiver:
                    red = 112; green = 166; blue = 196
                case .deepRiver:
                    red = 68; green = 118; blue = 162
                case .marsh:
                    red = 148; green = 154; blue = 124
                case .fieldFortification:
                    red = 116; green = 88; blue = 58
                case .ditch:
                    red = 128; green = 116; blue = 98
                }

                // 12mごとの等高線判定
                let contourBand = Int(floor(elev / 12.0))
                let rightBand = c + 1 < map.columns ? Int(floor(Double(map.elevationsMeters[r * map.columns + (c + 1)]) / 12.0)) : contourBand
                let downBand = r + 1 < map.rows ? Int(floor(Double(map.elevationsMeters[(r + 1) * map.columns + c]) / 12.0)) : contourBand
                let isContour = (contourBand != rightBand) || (contourBand != downBand)
                if isContour && terrain != .deepRiver && terrain != .shallowRiver {
                    red *= 0.78
                    green *= 0.75
                    blue *= 0.70
                }

                // 250m（10セル）ごとの薄い戦術方眼ライン
                let isGridEdge = (c % 10 == 0) || (r % 10 == 0)

                let rByte = UInt8(GeometryMath.clamp(red, min: 0, max: 255))
                let gByte = UInt8(GeometryMath.clamp(green, min: 0, max: 255))
                let bByte = UInt8(GeometryMath.clamp(blue, min: 0, max: 255))

                for py in 0..<pixelsPerCell {
                    let y = r * pixelsPerCell + py
                    for px in 0..<pixelsPerCell {
                        let x = c * pixelsPerCell + px
                        let offset = (y * width + x) * 4
                        let gridDarken = (isGridEdge && (px == 0 || py == 0))
                        rgba[offset]     = gridDarken ? UInt8(Double(rByte) * 0.90) : rByte
                        rgba[offset + 1] = gridDarken ? UInt8(Double(gByte) * 0.90) : gByte
                        rgba[offset + 2] = gridDarken ? UInt8(Double(bByte) * 0.90) : bByte
                        rgba[offset + 3] = 255
                    }
                }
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
        // 低解像度グリッド（半解像度: 60x36）で超高速レイキャスト → バイリニア補間で滑らかな霧を描画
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
                    // 視界外は濃い墨灰色の戦場の霧（地形の輪郭はうっすら見える濃さ）
                    let alpha: UInt8 = 158
                    rgba[offset] = 22
                    rgba[offset + 1] = 24
                    rgba[offset + 2] = 30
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
