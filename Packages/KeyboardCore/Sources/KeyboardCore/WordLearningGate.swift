import Foundation

// v1.6.0 — 낱말이 확정될 때 할 일(사장님 결정 2026-12-21, 조사 `docs/v1.6.0/release/investigate-suggestions-toggle-revert.md`).
// 조립 지점(익스텐션 타깃)은 `swift test`가 닿지 않아 판정을 여기 둔다. 컨트롤러는 결과대로 움직이기만 한다.

/// 한글·영어 학습 콜백이 저장하기 직전에 부르는 판정 — 건너뜀 / 엔진을 다시 만들고 이번 낱말은 버림 / 배움.
///
/// **추천단어가 꺼져 있으면 엔진을 만들지도, 배우지도 않는다**(「추천단어」 하나가 한글·영어 추천과 학습을 함께 켜고 끈다 — v1.5.0).
/// 예전 한글 콜백은 이 검사 없이 학습 초기화 표시만 견줬다. 추천단어를 끈 채 뜬 키보드는 맞춘 표시가 없어(nil) 늘 '다르다'고 보고
/// 엔진을 만들었고, 추천단어 줄은 엔진이 있느냐로 정해지므로 첫 낱말 뒤부터 추천단어가 뜨고 둘째 낱말부터 배웠다(첫 커밋부터 있던 일).
///
/// 켜 둔 사용자는 그대로다 — 표시가 같으면 배우고, 다르면(키보드가 떠 있는 채로 설정 앱이 학습을 초기화 — 아이패드 화면 나누기)
/// 엔진을 다시 만들고 이번 낱말은 버린다(세션 메모리의 옛 단어가 비워진 저장소를 도로 채우지 않게).
///
/// 학습을 막는 칸(비밀번호 칸, `LearningFieldGate`, 영어는 `EnglishLearningGate`)은 이 판정 **앞**에서 거른다 — 순서를 바꾸지 않는다.
/// 이 판정은 낱말 글을 받지 않는다(보안 규칙 — 판정에 입력 글이 필요 없다).
public enum WordLearningGate {

    public enum Step: Equatable, Sendable {
        /// 아무것도 하지 않는다 — 엔진을 만들지 않고 배우지 않는다
        case skip
        /// 엔진을 이 표시로 다시 만들고 이번 낱말은 버린다
        case rebuildEngineDroppingWord(token: Int)
        /// 이번 낱말을 배운다
        case learn
    }

    /// - Parameters:
    ///   - suggestionsEnabled: 키보드가 지금 걸어 둔 설정의 '추천단어'(`KeyboardSettings.suggestionsEnabled`)
    ///   - latestSuggestionsEnabled: 학습 초기화 표시를 보려고 **같은 번에** App Group에서 새로 읽은 설정의 '추천단어'.
    ///     떠 있는 채로 설정 앱이 끈 경우(설정 재반영 120ms 전)를 막는다. 읽기를 늘리지 않으려고 표시와 한 번에 읽은 값을 쓴다
    ///   - appliedResetToken: 지금 엔진이 따르는 학습 초기화 표시. 엔진을 한 번도 만들지 않은 키보드는 nil
    ///   - latestResetToken: 새로 읽은 설정의 학습 초기화 표시
    public static func step(
        suggestionsEnabled: Bool, latestSuggestionsEnabled: Bool, appliedResetToken: Int?, latestResetToken: Int
    ) -> Step {
        // 둘 다 켜져 있어야 한다 — 걸어 둔 설정이 꺼짐이면 엔진이 없고, 새로 읽은 값이 꺼짐이면 곧 설정 재반영이 엔진을 버린다
        guard suggestionsEnabled, latestSuggestionsEnabled else { return .skip }
        guard latestResetToken == appliedResetToken else { return .rebuildEngineDroppingWord(token: latestResetToken) }
        return .learn
    }
}
