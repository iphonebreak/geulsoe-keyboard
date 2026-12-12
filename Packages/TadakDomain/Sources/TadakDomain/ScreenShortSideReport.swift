/// 설정 앱 「한 손 키보드」 화면 짧은 변 읽개가 **언제 무엇을 알릴지** — 값 타입이라 시험한다(앱 타깃엔 단위 시험이 없다).
///
/// 읽개(`App/Settings/OneHandedKeyboardRow.swift`의 `ScreenShortSideReaderView`)는 창에 붙고 떨어질 때와 레이아웃마다 이 값에
/// 지금 화면 크기를 넘기고, 돌려받은 값이 있을 때만 공유 상태(줄과 목록이 함께 쓴다)에 알린다.
///
/// - **화면을 모르면(창에서 떨어짐) 알리지 않는다** — 내비게이션 전환이 끝나면 뒤 화면 읽개가 창에서 떨어지는데, 그때 '모름'을 알리면
///   앞 화면 읽개가 알린 값을 지워 넓은 화면 목록에서 가운데가 사라졌다(2026-12-13 검증 지적). 처음의 '모름'은 상태 초기값이 맡는다.
/// - 같은 값은 다시 알리지 않는다 — 레이아웃마다 SwiftUI 상태를 건드리지 않는다(같은 값이 상태 갱신 → 레이아웃으로 도는 것도 막는다).
/// - 짧은 변은 화면 너비·높이 중 작은 쪽이다(회전에 바뀌지 않는다). 판정은 `KeypadPosition.offersMiddle(screenShortSide:)`.
public struct ScreenShortSideReport: Equatable, Sendable {

    /// 마지막으로 알린 짧은 변 — nil이면 아직 알린 적 없음
    public private(set) var lastReported: Double?

    public init() {}

    /// 화면 너비·높이의 짧은 변
    public static func shortSide(width: Double, height: Double) -> Double {
        min(width, height)
    }

    /// 지금 화면 크기(창이 없으면 nil)를 받아 알릴 짧은 변을 돌려준다. 알릴 것이 없으면 nil
    public mutating func next(screenWidth width: Double?, screenHeight height: Double?) -> Double? {
        guard let width, let height else { return nil }
        let side = Self.shortSide(width: width, height: height)
        guard side != lastReported else { return nil }
        lastReported = side
        return side
    }
}
