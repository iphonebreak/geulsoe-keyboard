import TadakDomain

// v1.5.0 이모지 도구 배지 — PDR `docs/v1.5.0/design-reviews/emoji-tool-badge.md`(사장님 결정 2026-11-26).
//
// 도구 줄이 보일 때 커서 앞 단어에 관련 이모지가 있으면 이모지 도구 자리에 `[😊 20]`을 그린다.
// 누르면 이모지 자판이 맨 앞 '추천' 탭으로 열린다. 묶음은 새 데이터가 아니라 이모지 칩과 같은
// `EmojiCandidateResolver.candidates(for:)`이고, **배지 개수와 추천 탭이 같은 값을 쓴다**(20이면 20개).
// 기록·저장 없음(보안 규칙).

public enum EmojiToolBadge {

    /// 이 수를 넘으면 정확한 수를 말하지 않는다(사장님 결정 — 가장 큰 묶음이 115개라 99+가 실제로 뜬다).
    /// 표기는 채움글 찾기 배지와 함께 `ToolBadgeCount` 한 곳(v1.6.0)
    public static let displayCap = ToolBadgeCount.displayCap

    /// 배지와 추천 탭에 쓸 이모지 — 비면 배지 없음(평소 이모지 도구 버튼).
    /// - Parameters:
    ///   - word: 커서 앞 한글 단어(`InputController.currentWord`)
    ///   - isAllowed: `KeyboardSettings.allowsEmojiToolBadge(isSecureTextEntry:)` — 닫혀 있으면 역색인을 보지 않는다
    ///   - resolver: 게이트가 열렸을 때만 평가한다 — 조립 지점의 묶음 사전은 지연 생성이라, 기능을 끈 사용자는
    ///     `emoji.tde`를 열지도 손질 목록을 읽지도 않는다(이모지 칩 경로와 같은 약속)
    public static func recommendations(
        for word: String, isAllowed: Bool, resolver: @autoclosure () -> EmojiCandidateResolver
    ) -> [String] {
        guard isAllowed, !word.isEmpty else { return [] }
        return resolver().candidates(for: word)
    }

    /// 배지에 실을 개수 — 빈 목록이면 nil(배지 없음)
    public static func badgeCount(for recommendations: [String]) -> Int? {
        recommendations.isEmpty ? nil : recommendations.count
    }

    /// 이번 추천 막대 재계산에 실을 배지 개수.
    ///
    /// 커서 도구(◀▶·스페이스 트랙패드)로 옮긴 직후에는 꼬리를 비운 채(문맥 모름) 한 번 다시 그리고, 곧 호스트의
    /// `textDidChange`가 새 문맥으로 꼬리를 다시 세운다. 그 사이에 다시 계산하면 배지가 아이콘으로 바뀌었다 돌아오며
    /// 한 걸음마다 깜빡이고 도구 자리도 출렁인다 — 그래서 **문맥을 모를 때는 앞 값을 그대로 둔다**
    /// (시프트 키 자동 대문자와 같은 규칙, `InputController.syncWithDocument` 끝 주석).
    public static func nextBadgeCount(previous: Int?, isContextKnown: Bool, recompute: () -> Int?) -> Int? {
        isContextKnown ? recompute() : previous
    }

    /// 추천 탭 목록을 남겨 둘까 — 판이 열려 있고 게이트가 열린 동안만. 판이 닫혔으면 버리고, 판이 열린 채
    /// 게이트가 닫히면(설정에서 끔, 같은 앱 안에서 비밀번호 칸으로 옮김) 탭을 거둔다. 판 자체는 이모지 자판이라 닫지 않는다
    public static func keepsRecommendations(isPanelOpen: Bool, isAllowed: Bool) -> Bool {
        isPanelOpen && isAllowed
    }

    /// 화면에 그리는 숫자 — 99 이하는 그대로, 넘으면 `99+`
    public static func label(count: Int) -> String { ToolBadgeCount.label(count: count) }

    /// 낭독 — 성경 배지처럼 「무엇, 얼마나, 누르면 무엇」 세 토막. 이름은 도구 정의에서 가져온다.
    /// `99+`를 그대로 읽으면 「구십구 더하기」로 들려 「99개 이상」으로 읽는다.
    /// 판이 열려 있으면 배지를 누르면 닫히므로(이모지 도구 토글) 셋째 토막도 닫기로 말한다
    public static func accessibilityLabel(count: Int, isPanelOpen: Bool = false) -> String {
        let amount = ToolBadgeCount.spokenAmount(count: count)
        let action = isPanelOpen ? "이모지 자판 닫기" : "추천 탭 열기"
        return "\(ToolbarTool.emoji.displayName), 추천 \(amount), \(action)"
    }
}
