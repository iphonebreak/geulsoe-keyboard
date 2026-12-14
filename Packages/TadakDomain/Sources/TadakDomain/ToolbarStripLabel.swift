// 설정 앱 툴바 순서 스트립의 이름표 축소 비율 (v1.5.0 — 한 손 키보드 도구로 SE에서 7칸이 될 수 있다).
//
// 앱 타깃(`App/Settings/ToolbarOrderPreview.swift`)은 `swift test`가 닿지 않는다. 비율을 여기 두어야
// 시험이 화면이 실제로 쓰는 함수를 부른다 — 시험이 식을 베껴 쓰면 앱을 고쳐도 시험은 늘 통과한다.

/// 툴바 순서 스트립 이름표의 글자 축소 — 칸이 기준 폭보다 좁으면 글자를 같은 비율로 줄인다.
public enum ToolbarStripLabel {
    /// 이름표를 원래 크기(`.caption2` 11pt)로 쓰는 칸 폭 — SE(375pt) 6칸 폭이다.
    /// 「4글자 토막까지 들어간다」를 화면으로 확인한 폭(`docs/v1.1.0/release/verify-v110-copytrim.md`).
    public static let referenceCellWidth = 44.8

    /// 글자 크기에 곱할 비율. 글자와 칸이 같은 비율로 줄어 기준 폭에서 확인한 줄바꿈이 그대로다 —
    /// SE 7칸(약 37.6pt)이면 약 0.84(11pt → 9.2pt). 줄이지 않으면 「클립보드」(약 44pt)가 「클립보/드」로 끊긴다.
    public static func scale(cellWidth: Double) -> Double {
        min(1, cellWidth / referenceCellWidth)
    }
}
