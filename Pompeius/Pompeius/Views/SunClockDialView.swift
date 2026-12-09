import PompeiusCore
import SwiftUI

/// 半円アーチの「太陽アーク時計（Sun-Arc Dial）」
/// 開戦時刻（左）→ 正午（頂点）→ 日没（右）を太陽が移動し、軌道自体を天候予報色で塗り分ける
struct SunClockDialView: View {
    let dayStartMinute: Int
    let sunsetMinute: Int
    let currentMinute: Int
    let weatherTimeline: [WeatherKeyframe]
    let speedLabel: String

    var body: some View {
        let span = max(1, sunsetMinute - dayStartMinute)
        let progress = GeometryMath.clamp(Double(currentMinute - dayStartMinute) / Double(span), min: 0.0, max: 1.0)

        VStack(spacing: 1) {
            ZStack(alignment: .bottom) {
                Canvas { context, size in
                    let radius = min(size.width * 0.44, size.height - 6)
                    let center = CGPoint(x: size.width * 0.5, y: size.height - 3)

                    // 地平線（水平ライン）
                    var horizon = Path()
                    horizon.move(to: CGPoint(x: center.x - radius - 4, y: center.y))
                    horizon.addLine(to: CGPoint(x: center.x + radius + 4, y: center.y))
                    context.stroke(horizon, with: .color(.white.opacity(0.25)), lineWidth: 1)

                    // 半円アーチを天候タイムラインごとに色分け描画（左端 π → 頂点 3π/2 → 右端 2π）
                    let segments = 36
                    for i in 0..<segments {
                        let t0 = Double(i) / Double(segments)
                        let t1 = Double(i + 1) / Double(segments)
                        let segMinute = dayStartMinute + Int(((t0 + t1) * 0.5) * Double(span))
                        let weather = weatherAt(minute: segMinute)

                        let a0 = Angle(radians: .pi + t0 * .pi)
                        let a1 = Angle(radians: .pi + t1 * .pi)
                        var arc = Path()
                        arc.addArc(center: center, radius: radius, startAngle: a0, endAngle: a1, clockwise: false)

                        let isPast = t1 <= progress
                        let strokeColor = weatherArcColor(weather).opacity(isPast ? 0.35 : 0.95)
                        context.stroke(arc, with: .color(strokeColor), style: StrokeStyle(lineWidth: 3.5, lineCap: .butt))
                    }

                    // 太陽アイコンの位置（左端 π → 右端 2π）
                    let sunAngle = .pi + progress * .pi
                    let sunPt = CGPoint(
                        x: center.x + CGFloat(cos(sunAngle)) * radius,
                        y: center.y + CGFloat(sin(sunAngle)) * radius
                    )

                    // 太陽グロー
                    let glowRect = CGRect(x: sunPt.x - 6, y: sunPt.y - 6, width: 12, height: 12)
                    context.fill(Path(ellipseIn: glowRect), with: .color(.yellow.opacity(0.35)))
                    let sunRect = CGRect(x: sunPt.x - 3.5, y: sunPt.y - 3.5, width: 7, height: 7)
                    context.fill(Path(ellipseIn: sunRect), with: .color(.yellow))
                }
                .frame(width: 78, height: 28)

                // アーチ内側の現在時刻デジタル表示
                Text(GameStore.formatClock(minuteFromMidnight: currentMinute))
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .foregroundStyle(.white)
                    .offset(y: -2)
            }

            HStack(spacing: 4) {
                Text(speedLabel)
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(.orange)
                Text("→\(GameStore.formatClock(minuteFromMidnight: sunsetMinute))")
                    .font(.system(size: 8.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.62))
            }
        }
    }

    private func weatherAt(minute: Int) -> WeatherKind {
        weatherTimeline
            .filter { $0.minuteFromMidnight <= minute }
            .max(by: { $0.minuteFromMidnight < $1.minuteFromMidnight })?
            .kind ?? .clear
    }

    private func weatherArcColor(_ kind: WeatherKind) -> Color {
        switch kind {
        case .clear:     return .orange
        case .fog:       return Color(white: 0.75)
        case .rain:      return .cyan
        case .heavyRain: return .indigo
        }
    }
}
