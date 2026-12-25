import TadakDomain

// v1.6.0 채움글 찾기 도구 개수 — 사장님 결정 2026-12-21(PDR `snippet-search-tool.md` '2026-12-21 개정').
//
// 도구 줄의 채움글 찾기 자리에 `[돋보기 12]`를 그린다. 모양·상한(99+)·낭독은 이모지 도구 배지(`EmojiToolBadge`)와 같다.
// 개수는 **지금 누르면 목록 판의 '전체' 칩에 보일 수**다 — 같은 `SnippetSearcher.search`를, 누를 때 찾는 것과 **같은 꼬리**
// (`tail(of:)` — 조합을 확정했다면 될 꼬리와 잘림 표시, 48자 경계 포함)로 부르므로 누를 때 다시 찾아도 같다.
// 찾기는 키 입력 경로에서 하지 않는다 — 조립 지점이 `TailSearchScheduler`(120ms 예약, 주 스레드 밖)로 센다.
// 언제 보이고 내려가나는 **구절 찾기 배지와 같은 규칙**이다(칠 때도, 커서 도구 뒤에도): 꼬리가 바뀌면 옛 수를 바로 지우고
// 예약이 끝나면 새 수를 붙인다. 커서 도구로 옮긴 직후는 꼬리를 비운 채라 수가 없다(그때 누르면 훑어보기다) — 이모지 도구 배지의
// 앞 값 두기(`EmojiToolBadge.nextBadgeCount`)는 쓰지 않는다. 호스트가 커서 앞 글을 알려 꼬리가 다시 서면 다시 센다.
// ★ 찾는 꼬리·개수는 사용자 입력 유래다 — 화면에만 쓰고 저장·로그·분석에 넣지 않는다(보안 규칙).

/// 도구 아이콘에 붙는 개수 표기 — 이모지 도구 배지와 채움글 찾기 배지가 함께 쓴다(구절 찾기는 999+ 규칙이 따로 있다, KeyboardUI `BibleCountText`)
public enum ToolBadgeCount {

    /// 이 수를 넘으면 정확한 수를 말하지 않는다(이모지 도구 배지 때 사장님 결정)
    public static let displayCap = 99

    /// 화면에 그리는 숫자 — 99 이하는 그대로, 넘으면 `99+`
    public static func label(count: Int) -> String {
        count > displayCap ? "\(displayCap)+" : "\(count)"
    }

    /// 읽어 주는 개수 — `99+`를 그대로 읽으면 '구십구 더하기'로 들려 '99개 이상'으로 읽는다
    public static func spokenAmount(count: Int) -> String {
        count > displayCap ? "\(displayCap)개 이상" : "\(count)개"
    }
}

/// 개수를 셀 꼬리 — 같은 글이어도 앞이 잘렸는지에 따라 첫 낱말을 버릴 수 있어(`SnippetSearchQuery`) 둘을 함께 열쇠로 쓴다
public struct SnippetSearchTail: Hashable, Sendable {
    public let text: String
    public let isTruncated: Bool

    public init(text: String, isTruncated: Bool) {
        self.text = text
        self.isTruncated = isTruncated
    }
}

public enum SnippetSearchToolBadge {

    /// 셀 수 있나 — 조립 지점이 주 스레드에서 본다. 거짓이면 예약을 버리고 개수를 지운다.
    ///
    /// 도구가 툴바에 있고 도구 줄이 보이며(`isToolInRow`), 비밀번호 칸이 아니고, 채움글이 켜져 있고,
    /// 선택 영역이 없고 방금 채움글을 넣은 뒤가 아닐 때(`ReplacementGate` — 그때 누르면 찾지 않고 훑어보기가 열린다)
    public static func allowsCount(
        isToolInRow: Bool, isSecureTextEntry: Bool, isSnippetsEnabled: Bool, hasSelectedText: Bool, isHeldAfterInsertion: Bool
    ) -> Bool {
        isToolInRow && !isSecureTextEntry && isSnippetsEnabled
            && ReplacementGate.allowsSnippetInsertion(isHeldAfterInsertion: isHeldAfterInsertion, hasSelectedText: hasSelectedText)
    }

    /// 셀 꼬리 — 누를 때(`commitComposition()` 뒤 `textTail`) 찾는 꼬리와 같은 것을 상태를 바꾸지 않고 낸다.
    /// 확정 뒤 꼬리를 만드는 코드는 `InputController.tailAfterCommit` 하나다(실제 확정과 같은 함수를 쓴다)
    @MainActor
    public static func tail(of controller: InputController) -> SnippetSearchTail {
        let next = controller.tailAfterCommit
        return SnippetSearchTail(text: next.text, isTruncated: next.isTruncated)
    }

    /// 개수 — 주 스레드 밖(예약된 찾기)에서 돈다. 낱말이 없거나(마지막 낱말 뒤에 띄어쓰기가 있을 때 포함 — 2026-12-22,
    /// 판정은 `SnippetSearchQuery.windows` 한 곳), 0개이거나, 찾을 재료(가져온 팩, 내 채움글)가 없으면 nil
    public static func count(for tail: SnippetSearchTail, in catalog: SnippetSearchCatalog) -> Int? {
        // 결과는 이 줄 없이도 nil로 같다(찾기가 기본 제공 묶음을 건너뛴다). 재료 없는 목록에서 낱말 창을 만들지 않고 바로 끝내려고 둔다
        guard catalog.hasWordSearchMaterial else { return nil }
        return SnippetSearcher.search(tail: tail.text, isTruncated: tail.isTruncated, in: catalog)?.hits.count
    }

    /// 위 둘을 이은 한 번의 판정 — 시험이 '개수 없는 때'를 한곳에서 본다. 조립 지점은 앞을 주 스레드에서, 뒤를 예약으로 나눠 부른다
    /// - Parameter catalog: 채움글이 꺼져 있으면 nil
    public static func count(
        isToolInRow: Bool, isSecureTextEntry: Bool, isSnippetsEnabled: Bool, hasSelectedText: Bool, isHeldAfterInsertion: Bool,
        catalog: SnippetSearchCatalog?, tail: SnippetSearchTail
    ) -> Int? {
        guard let catalog, allowsCount(isToolInRow: isToolInRow, isSecureTextEntry: isSecureTextEntry, isSnippetsEnabled: isSnippetsEnabled,
                                       hasSelectedText: hasSelectedText, isHeldAfterInsertion: isHeldAfterInsertion) else { return nil }
        return count(for: tail, in: catalog)
    }

    /// 화면에 그리는 숫자 — 이모지 도구 배지와 같은 99+ 규칙
    public static func label(count: Int) -> String { ToolBadgeCount.label(count: count) }

    /// 낭독 — 구절 찾기 배지처럼 '무엇, 얼마나, 누르면 무엇' 세 토막. 판이 열려 있으면 누르면 닫히므로 셋째 토막도 닫기로 말한다
    public static func accessibilityLabel(count: Int, isPanelOpen: Bool = false) -> String {
        "\(ToolbarTool.snippetSearch.displayName), \(ToolBadgeCount.spokenAmount(count: count)), \(isPanelOpen ? "목록 닫기" : "목록 열기")"
    }
}
