/// 키캡 인식기(`KeyTouchRecognizer`)를 **다른 인식기가 밀어낼 수 있는가** — iOS 터치 층의 판정만 모은 것(macOS 시험 고정).
///
/// **왜 (v1.6.0, 조사 `docs/v1.6.0/design-reviews/chip-key-same-moment-research.md`):** 키보드 화면은 SwiftUI 호스트 하나 위에 있고,
/// 칩·추천단어·도구 버튼의 SwiftUI 제스처는 **호스트 뷰에 붙은 UIKit 인식기**가 처리한다. UIKit은 기본으로 두 인식기가 함께 인식하지
/// 못하게 하므로, 칩을 누르는 순간 그 인식기가 인식하면 같은 때 눌려 있던 키캡 인식기(누름 내내 `.possible`)가 실패로 밀려 초기화되고,
/// 키캡은 그것을 터치 잃음으로 받아 **손 뗌에 낼 글자를 버렸다**(SE2 실기 — 칩과 글자를 같은 순간 누르면 글자가 사라짐).
///
/// - **창(window)에 붙은 인식기에는 지금처럼 밀린다** — 홈 바 판정기(아래 가장자리 밀기)처럼 시스템이 창에 붙이는 것이다.
///   그쪽이 이기면 누름을 버리는 것이 1.4.0부터의 뜻이다(시스템 취소와 같다)
/// - **붙은 뷰를 모르는 인식기**(뷰에서 떨어진 것)에도 밀린다 — 무엇인지 모르면 옛 동작을 지킨다
/// - **그 밖의 뷰에 붙은 인식기**(SwiftUI 호스트·칩·버튼)에는 밀리지 않는다 — 칩과 글자가 둘 다 들어간다
///
/// 키캡 인식기는 끝까지 인식하지 않으므로(`.possible` → 끝나면 `.failed`) 반대로 다른 인식기를 막는 일은 없다 — 이 판정은 한쪽 방향뿐이다.
enum KeyTouchPrevention {

    /// 막으려는 인식기가 붙은 곳
    enum Host: Equatable {
        /// 창 자체(`UIWindow`와 그 하위 클래스)
        case window
        /// 창이 아닌 뷰 — SwiftUI 호스트 뷰, 다른 키, 칩 등
        case view
        /// 뷰에 붙어 있지 않다(`view == nil`)
        case detached
    }

    /// 키캡 인식기가 `host`에 붙은 인식기에 밀릴 수 있는가 — UIKit `canBePrevented(by:)`의 답
    static func canBePrevented(byRecognizerOn host: Host) -> Bool {
        switch host {
        case .window, .detached: true
        case .view: false
        }
    }
}
