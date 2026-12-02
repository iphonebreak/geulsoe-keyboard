import Foundation

/// 자판 위치 (v1.5.0 W·P — PDR `docs/design-reviews/wide-screen-keypad.md` 0절 W1~W6·P1~P3).
///
/// 가운데 = 넓게(지금 모습), 왼쪽·오른쪽 = 키패드만 작게 한쪽에(넓은 화면 393pt, 아이폰 세로 320pt).
/// **물리 왼쪽·오른쪽**이다 — 글 방향과 무관하다(한 손 엄지 기준, PDR 4-2).
/// 한쪽 위치를 실제로 쓸 수 있는 화면인지는 KeyboardCore `KeypadPlacementRule`이 정한다 — 이 값은 「고른 값」일 뿐이다(W4).
///
/// 저장 값(raw value)은 바꾸지 않는다 — 모르는 값은 가운데로 읽히므로 이름을 바꾸면 고른 위치가 조용히 사라진다.
public enum KeypadPosition: String, Codable, Sendable, CaseIterable {
    case left, center, right

    /// 빈자리 버튼 두 번 누름의 결과(W6). 가운데에는 빈자리 버튼이 없지만 값으로는 가운데를 돌려준다
    public var opposite: KeypadPosition {
        switch self {
        case .left: .right
        case .center: .center
        case .right: .left
        }
    }
}

/// 키보드가 기억하는 자판 위치 — **키보드 전용 저장분**이자 **App Group 거울 값**의 내용(PDR 5절·5-2절).
///
/// `seenRevision`은 이 값을 정할 때 본 설정 앱의 `KeyboardSettings.keypadPositionRevision`이다.
/// 설정 앱이 새로 고르면 번호가 바뀌어 이 기억은 낡은 값이 된다(`KeypadPositionResolver`).
/// 담는 것은 정수 하나와 위치 하나뿐이다 — 입력 내용이 아니다.
public struct KeypadPositionMemory: Codable, Equatable, Sendable {
    public let seenRevision: Int
    public let position: KeypadPosition

    public init(seenRevision: Int, position: KeypadPosition) {
        self.seenRevision = seenRevision
        self.position = position
    }
}

/// 키보드 전용 기억 저장소 — 구현은 TadakData `KeyboardOwnKeypadPositionStore`(키보드 자신의 `UserDefaults`, 전체 접근 무관).
/// 조립 지점만 안다.
public protocol KeypadPositionMemoryStore: Sendable {
    /// 없거나 읽지 못하면 nil
    func load() -> KeypadPositionMemory?
    func save(_ memory: KeypadPositionMemory)
}

/// 설정 앱 표시용 **App Group 거울** 저장소(W5) — 구현은 TadakData `AppGroupKeypadPositionMirrorStore`.
///
/// 키보드가 쓰고 앱이 읽는다. 키보드의 쓰기는 **전체 접근이 있을 때만** 한다 — 그 판정은 부르는 쪽 몫이다
/// (없으면 쓰기 시도 자체를 하지 않는다, PDR 5-2). `KeyboardSettings`와 다른 키에 둔다.
public protocol KeypadPositionMirrorStore: Sendable {
    /// 없거나 읽지 못하면 nil
    func load() -> KeypadPositionMemory?
    func save(_ memory: KeypadPositionMemory)
}
