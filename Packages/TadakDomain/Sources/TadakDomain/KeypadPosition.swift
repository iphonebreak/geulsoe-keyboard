import Foundation

/// 자판 위치 (v1.5.0 W·P — PDR `docs/v1.5.0/design-reviews/wide-screen-keypad.md` 0절 W1~W6·P1~P3, 14절 R1~R7).
///
/// 끔 = 넓게(아이패드는 꽉 채우기), 왼쪽·오른쪽 = 키패드만 작게 한쪽에, 가운데 = 넓은 화면에서 작은 키패드를 가운데에
/// (아이폰 세로는 끔과 같이 넓게 — 14절 R2, 그래서 아이폰에서는 고를 수 없다 — 16절 2026-12-13). 작은 키패드 폭은 `KeypadWidthLevel`이 정한다.
/// **물리 왼쪽·오른쪽**이다 — 글 방향과 무관하다(한 손 엄지 기준, PDR 4-2).
/// 한쪽 위치를 실제로 쓸 수 있는 화면인지는 KeyboardCore `KeypadPlacementRule`이 정한다 — 이 값은 「고른 값」일 뿐이다(W4).
///
/// ## 저장 값(raw value)은 바꾸지 않는다
///
/// 모르는 값은 끔으로 읽히므로 원시값을 바꾸면 고른 위치가 조용히 사라진다.
/// **끔의 원시값이 `"center"`인 것은 역사다** — 1.5.0 첫 구현에서 끔을 「가운데」라 불렀다(2026-12-03 개정 전).
/// 이름은 `full`로 바꾸고 원시값은 두었다. 새 「가운데」는 `"middle"`이다 — 같은 이름에 뜻만 바꾸면 고치지 않은 사용처가
/// 조용히 새 뜻으로 컴파일되기 때문이다(14-2절).
public enum KeypadPosition: String, Codable, Sendable, CaseIterable {
    /// 끔 — 넓은 자판(설정 기본값)
    case full = "center"
    case left
    case right
    /// 가운데 — 넓은 화면에서 작은 키패드를 가운데에(v1.5.0 14절 R2)
    case middle

    /// 보이는 이름 — 애플 설정(한 손 키보드)과 같은 낱말. 설정 앱 목록·키보드 툴바 VoiceOver 값이 함께 쓴다
    public var displayName: String {
        switch self {
        case .full: "끔"
        case .left: "왼쪽"
        case .middle: "가운데"
        case .right: "오른쪽"
        }
    }

    /// 툴바 「한 손 키보드」 도구 한 번 누름의 결과(14절 R1, 2026-12-13 개정, **2026-12-22 개정 — 순환에 끔을 넣었다**, v1.6.0).
    ///
    /// - `includesMiddle` 참(넓은 화면): 왼쪽 → 오른쪽 → 가운데 → 끔 → 왼쪽
    /// - `includesMiddle` 거짓(아이폰 세로 — 가운데가 끔과 같은 꽉 찬 자판이라 고를 까닭이 없다): 왼쪽 → 오른쪽 → 끔 → 왼쪽
    /// - 끔에서는 왼쪽으로 시작한다. 가운데 없는 화면에 저장돼 있던 가운데는 끔으로 보이므로(`shown`) 끔처럼 왼쪽으로 간다
    /// - 2026-12-22 전에는 끔으로 가지 않았다(끄기는 설정 앱에서만) — 사장님 결정 「왼쪽 오른쪽 끔 이렇게 순환」·「가운데 다음에 끔」
    ///
    /// **키보드에서 화면 종류로 `includesMiddle`을 내는 일은 KeyboardCore `KeypadPlacement.Kind.offersMiddle` 한 곳이다** — 이 값은 그 결과만 받는다.
    /// (설정 앱은 키보드 뷰 폭을 몰라 짝 판정 `offersMiddle(screenShortSide:)`를 쓴다 — 같은 600pt 기준, 아래)
    public func cycled(includesMiddle: Bool) -> KeypadPosition {
        switch self {
        case .full: .left
        case .left: .right
        case .right: includesMiddle ? .middle : .full
        case .middle: includesMiddle ? .full : .left
        }
    }

    /// 이 화면에 보일 값 — 가운데 없는 화면(아이폰)에서 저장된 가운데는 **끔**으로 보인다(2026-12-13 사장님 결정).
    /// 저장값은 고쳐 쓰지 않는다 — 보이는 곳(설정 앱 줄·목록 체크, 키보드 도구 VoiceOver 값)만 이 값을 쓴다.
    public func shown(includesMiddle: Bool) -> KeypadPosition {
        self == .middle && !includesMiddle ? .full : self
    }

    /// 설정 앱 「한 손 키보드」 목록 — 애플과 같은 순서(끔, 왼쪽, 오른쪽)에 가운데는 왼쪽·오른쪽 사이(가운데 있는 화면만 — 2026-12-13)
    public static func choices(includesMiddle: Bool) -> [KeypadPosition] {
        includesMiddle ? [.full, .left, .middle, .right] : [.full, .left, .right]
    }

    /// 넓은 화면 기준(pt) — 화면 짧은 변(키보드는 키보드 뷰 폭도)이 이 값 이상이면 넓은 화면이다.
    /// **이 수는 여기 하나다** — KeyboardCore `KeypadPlacementRule.wideScreenMinimumWidth`가 이 값을 그대로 쓴다
    /// (설정 앱은 KeyboardCore를 직접 링크하지 않아 TadakDomain에 둔다 — PDR 16-4절).
    public static let wideScreenMinimumWidth: Double = 600

    /// **설정 앱**이 「한 손 키보드」 목록·줄 값에 가운데를 보일지 — 지금 설정 앱이 떠 있는 **화면**(창이 아니라)의 짧은 변만 본다
    /// (2026-12-13 이어서, 사장님 답 「설정 앱도 화면 크기로 판단」). 아이패드·펼친 듀오는 참, 일반 폰·접은 듀오는 거짓.
    ///
    /// 키보드 쪽 판정 KeyboardCore `KeypadPlacement.Kind.offersMiddle`(넓은 화면 = 짧은 변 ≥ 600 ∧ **키보드 뷰 폭 ≥ 600**)과 같은 기준이다.
    /// 설정 앱은 키보드 뷰 폭을 알 수 없어 둘째 조건이 없다 — 그래서 이 판정은 키보드 판정의 **필요조건**이다
    /// (키보드가 가운데를 내는 화면이면 이 값도 참, 거꾸로는 아이패드 플로팅·Slide Over처럼 키보드만 좁은 때 갈린다).
    public static func offersMiddle(screenShortSide: Double) -> Bool {
        screenShortSide >= wideScreenMinimumWidth
    }
}

/// 작은 키패드 폭 단계(v1.5.0 14절 R4·R5) — 설정 앱 「한 손 키보드」 화면에서 고른다.
///
/// 실제 폭(아이폰 280/320/360pt, 넓은 화면 320/393/560pt)은 화면 판정과 함께 KeyboardCore `KeypadPlacementRule`이 낸다.
/// **앱에서만 바꾼다** — 앱 → 키보드 읽기라 전체 접근과 무관하고 거울·키보드 기억이 없다.
/// 저장 값(raw value)은 바꾸지 않는다 — 모르는 값은 보통으로 읽힌다.
public enum KeypadWidthLevel: String, Codable, Sendable, CaseIterable {
    case narrow
    case standard
    case wide

    /// 설정 앱에 보이는 이름
    public var displayName: String {
        switch self {
        case .narrow: "좁게"
        case .standard: "보통"
        case .wide: "넓게"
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
