/// 낱말마다 고르는 칩 — 구절 찾기 판과 채움글 찾기 판이 **같이 쓰는** 것(v1.6.0, PDR `docs/v1.6.0/design-reviews/bible-search-word-chips.md`,
/// `snippet-search-tool.md` '2026-12-22 개정 — 낱말마다 고르는 칩'). 두 도구가 '똑같이 움직인다'는 것을 이 한 곳이 지킨다.
///
/// 따로 두는 것: 낱말 나누기(구절 = 띄어쓰기, 채움글 = `SnippetSearchQuery.words`), 찾기와 수, 거르기 규칙, 판 상태, 세는 일의 배선.

/// 칩 종류 — 넣는 길이 칩마다 다르다
public enum SearchWordChipKind: Equatable, Sendable {
    /// 처음 찾은 말 — 그 말을 지우고 넣는다(지금 길)
    case first
    /// 마지막 낱말 — 그 낱말을 지우고 넣는다(커서 바로 앞이라 지울 수 있다)
    case lastWord
    /// 앞쪽 낱말 — 아무것도 지우지 않고 커서 자리에 넣는다
    case earlierWord
}

/// 앞쪽 낱말로 찾은 글을 넣을 때의 글
public enum SearchWordInsertion {

    /// 꼬리가 글자로 끝나면 앞에 띄어쓰기 하나를 더한다 — 친 글 바로 뒤에 붙지 않게.
    /// 꼬리가 비었거나 띄어쓰기·줄바꿈으로 끝나면 더하지 않는다(판이 열린 동안은 판을 닫는 기준이 이미 그런 꼬리를 막는다)
    /// - Parameter text: 넣을 글(구절은 머리말까지 붙인 글)
    public static func earlierWordText(_ text: String, tail: String) -> String {
        let needsSpace = tail.last.map { !$0.isWhitespace } ?? false
        return needsSpace ? " " + text : text
    }
}
