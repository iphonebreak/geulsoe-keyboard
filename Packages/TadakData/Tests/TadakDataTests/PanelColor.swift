import Foundation

/// 시험용 색 계산 — 판 위에 합친 색, 명암 대비(WCAG 2), 색 차이(CIEDE2000)
struct PanelColor {
    /// 0~1의 sRGB 셋
    let rgb: [Double]

    /// `panel` 위에 놓인 `hex`의 색 — 반투명(`#RRGGBBAA`)이면 판과 섞는다
    init(_ hex: String, on panel: PanelColor? = nil) {
        let digits = hex.dropFirst()
        let value = Int(digits.count == 6 ? digits + "FF" : digits, radix: 16) ?? 0
        let alpha = Double(value & 0xFF) / 255
        rgb = zip([24, 16, 8], panel?.rgb ?? [0, 0, 0]).map { Double(value >> $0 & 0xFF) / 255 * alpha + $1 * (1 - alpha) }
    }

    private var linear: [Double] { rgb.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) } }
    private var luminance: Double { zip([0.2126, 0.7152, 0.0722], linear).reduce(0) { $0 + $1.0 * $1.1 } }

    func contrast(with other: PanelColor) -> Double {
        (max(luminance, other.luminance) + 0.05) / (min(luminance, other.luminance) + 0.05)
    }

    func difference(from other: PanelColor) -> Double { Self.ciede2000(lab, other.lab) }

    private var lab: [Double] {
        let matrix = [[0.4124564, 0.3575761, 0.1804375], [0.2126729, 0.7151522, 0.0721750], [0.0193339, 0.1191920, 0.9503041]]
        let linear = self.linear
        let f = zip(matrix, [0.95047, 1, 1.08883]).map { row, white in
            let t = zip(row, linear).reduce(0) { $0 + $1.0 * $1.1 } / white
            return t > 216.0 / 24389 ? cbrt(t) : (24389.0 / 27 * t + 16) / 116
        }
        return [116 * f[1] - 16, 500 * (f[0] - f[1]), 200 * (f[1] - f[2])]
    }

    /// Sharma, Wu, Dalal(2005)의 식 — `ThemeSystemPanelTests`가 논문의 값으로 확인한다
    static func ciede2000(_ x: [Double], _ y: [Double]) -> Double {
        let radian = Double.pi / 180
        let meanChroma = (hypot(x[1], x[2]) + hypot(y[1], y[2])) / 2
        let g = 0.5 * (1 - sqrt(pow(meanChroma, 7) / (pow(meanChroma, 7) + pow(25, 7))))
        let (ax, ay) = ((1 + g) * x[1], (1 + g) * y[1])
        let (cx, cy) = (hypot(ax, x[2]), hypot(ay, y[2]))
        func hue(_ a: Double, _ b: Double) -> Double {
            guard a != 0 || b != 0 else { return 0 }
            let degree = atan2(b, a) / radian
            return degree < 0 ? degree + 360 : degree
        }
        let (hx, hy) = (hue(ax, x[2]), hue(ay, y[2]))
        let isGray = cx * cy == 0
        var dh = isGray ? 0 : hy - hx
        if dh > 180 { dh -= 360 } else if dh < -180 { dh += 360 }
        var h = hx + hy
        if !isGray { h = abs(hx - hy) <= 180 ? h / 2 : (h < 360 ? (h + 360) / 2 : (h - 360) / 2) }
        let (dl, dc) = (y[0] - x[0], cy - cx)
        let dH = 2 * sqrt(cx * cy) * sin(dh / 2 * radian)
        let (l, c) = ((x[0] + y[0]) / 2, (cx + cy) / 2)
        let t = 1 - 0.17 * cos((h - 30) * radian) + 0.24 * cos(2 * h * radian)
            + 0.32 * cos((3 * h + 6) * radian) - 0.20 * cos((4 * h - 63) * radian)
        let sl = 1 + 0.015 * pow(l - 50, 2) / sqrt(20 + pow(l - 50, 2))
        let (sc, sh) = (1 + 0.045 * c, 1 + 0.015 * c * t)
        let rotation = -sin(60 * exp(-pow((h - 275) / 25, 2)) * radian) * 2 * sqrt(pow(c, 7) / (pow(c, 7) + pow(25, 7)))
        return sqrt(pow(dl / sl, 2) + pow(dc / sc, 2) + pow(dH / sh, 2) + rotation * dc / sc * dH / sh)
    }
}
