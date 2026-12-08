import TadakDomain

/// 구절 판(자판 자리)에 무엇을 그리나 — `KeyboardViewState.bibleSearchPanelContent`.
///
/// 결과 판 말고 둘은 **안내 판**이다 — 책 필터·결과 목록 없이 가운데 문구와 '돌아가기'만 있고(클립보드 판의 빈 상태와 같은 모양),
/// 열린 동안 얼린다: 조립 지점의 「결과가 사라지면 닫기」·「꼬리가 어긋나면 닫기」를 받지 않는다(걸면 열자마자 닫힌다).
/// 설계: `docs/v1.5.0/design-reviews/bible-tool-always-visible.md`
public enum BibleSearchPanelContent: Equatable, Sendable {
    /// 찾은 구절 목록(책 필터 + 결과)
    case results
    /// 단어 없음 — 가운데 '단어를 찾을 수 없어요'(2026-12-07 사장님 결정)
    case noWord
    /// 기능 꺼짐 — 가운데 '단어로 구절 찾기가 꺼져 있어요' / '글쇠 앱 툴바 탭의 채움글에서 켜 주세요'(2026-12-08 사장님 결정)
    case featureOff

    /// 가운데 안내 줄 — 결과 판이면 nil(목록을 그린다)
    public var messageLines: [String]? {
        switch self {
        case .results: nil
        case .noWord: [BibleSearchText.noWordNotice]
        case .featureOff: BibleSearchText.featureOffLines
        }
    }

    /// 판이 열릴 때 VoiceOver가 한 번 읽는 알림 — 결과 판이면 nil
    public var announcement: String? {
        switch self {
        case .results: nil
        case .noWord: BibleSearchText.noWordNotice
        case .featureOff: BibleSearchText.featureOffNotice
        }
    }
}
