import TadakDomain

/// 채움글 찾기 도구를 눌렀을 때 할 일
public enum SnippetSearchToolAction: Sendable {
    case none
    case closePanel
    case open(SnippetSearchPanel)
}

/// 줄을 눌렀을 때 넣을 것
public enum SnippetSearchInsertion: Equatable, Sendable {
    case none
    /// 찾은 목록 — 찾은 말부터 커서까지를 지우고 넣는다(`insertSnippet` 그대로)
    case replace(SnippetSuggestion)
    /// 훑어보기·앞쪽 낱말 칩 — 지우는 글 없이 넣는다(`insertBrowsedSnippet`)
    case insert(String)
}

/// 채움글 찾기 판정 한 곳(PDR `snippet-search-tool.md` 4~6절) — 조립 지점은 `swift test`가 닿지 않아 결과대로만 움직인다.
public enum SnippetSearchGate {

    /// 도구를 누름. 순서: 열려 있으면 닫기 → 비밀번호 칸이면 없음 → 꺼짐 → 넣을 글 없음 → 훑어보기 → 찾기(**여기서 한 번**).
    ///
    /// 기본 제공 문구도 찾는다(2026-12-29 단축어와 제목, 2026-12-31부터 헌법만 빼고 내용까지). 찾아서 0개면 가져온 팩이나 내 채움글이 있을 때 '찾은 채움글이 없어요',
    /// 둘 다 없으면(기본 제공 문구만 켜 둔 사람) 훑어보기다 — 2026-12-21 답 '팩이 없을 때만 훑어보기' 그대로.
    /// '넣을 글 없음'은 기본 제공까지 센 재료로 본다(그대로).
    ///
    /// 선택 영역이 있거나 방금 채움글을 넣었으면 찾지 않고 훑어보기를 연다 — 찾은 목록의 줄은 `insertSnippet`이 거절해
    /// 눌러도 들어가지 않는 판이 된다. `tail`은 조합을 확정한 **뒤**의 꼬리다
    /// - Parameter catalog: 채움글을 켜 두었을 때의 재료. nil이면 넣을 글이 없는 것으로 본다
    public static func toolTap(
        panel: SnippetSearchPanel?, isSecureTextEntry: Bool, isSnippetsEnabled: Bool, catalog: SnippetSearchCatalog?, tail: String,
        tailIsTruncated: Bool, hasSelectedText: Bool, isHeldAfterInsertion: Bool
    ) -> SnippetSearchToolAction {
        guard panel == nil else { return .closePanel }
        guard !isSecureTextEntry else { return .none }
        let catalog = catalog ?? SnippetSearchCatalog()
        func open(_ content: SnippetSearchPanel.Content) -> SnippetSearchToolAction { .open(SnippetSearchPanel(catalog: catalog, content: content)) }
        guard isSnippetsEnabled else { return open(.featureOff) }
        guard !catalog.isEmpty else { return open(.empty) }
        guard ReplacementGate.allowsSnippetInsertion(isHeldAfterInsertion: isHeldAfterInsertion, hasSelectedText: hasSelectedText) else {
            return open(.browse)
        }
        let windows = SnippetSearchQuery.windows(inTail: tail, isTruncated: tailIsTruncated)
        guard let lastWord = windows.last else { return open(.browse) }
        if let result = SnippetSearcher.search(windows, in: catalog) { return open(.results(result)) }
        return open(catalog.hasImportedOrOwnSnippets ? .notFound(query: lastWord.text) : .browse)
    }

    /// 판을 열어 둘까 — 비밀번호 칸이면 모두 닫는다. **목록만** 꼬리·보류·선택 영역을 본다(눌러도 거절되는 판을 남기지 않는다).
    /// 재료가 바뀌었을 때·다른 판을 열 때는 조립 지점이 그냥 닫는다
    public static func keepsOpen(
        _ panel: SnippetSearchPanel, tail: String, allowsInsertion: Bool, isSecureTextEntry: Bool
    ) -> Bool {
        guard !isSecureTextEntry else { return false }
        guard case .results(let result) = panel.content else { return true }
        return allowsInsertion && tail.hasSuffix(result.hits.query.deletion)
    }

    /// 줄을 누름 — 판이 열려 있고 **지금 그 판의 목록에 있는** 줄일 때만. 빨리 두 번 누르면 첫 누름이 판을 닫아(nil) 둘째가 여기서 걸린다.
    /// 찾은 목록의 마지막 방어는 여전히 `insertSnippet`의 꼬리 정합이다.
    ///
    /// 낱말 칩(2026-12-22): 처음 칩은 처음 찾은 말의 지울 글, 마지막 낱말 칩은 그 낱말의 지울 글을 바꾼다. **앞쪽 낱말 칩은 지우지 않고**
    /// 앞에 띄어쓰기 하나를 더해 넣는다(`SearchWordInsertion` — 구절 찾기와 한 벌). 지우지 않아 꼬리 정합이 없으므로 선택 영역·방금 넣은 뒤
    /// 보류를 여기서 본다(훑어보기 줄과 다른 점 — 훑어보기는 선택·보류에서 일부러 여는 판이다)
    /// - Parameters:
    ///   - tail: 지금 꼬리 — 앞쪽 낱말로 넣을 때 앞 띄어쓰기를 정한다
    ///   - hasSelectedText: 선택 영역이 있나(비밀번호 칸이면 거짓)
    ///   - isHeldAfterInsertion: 방금 채움글을 넣은 뒤 보류 중인가
    public static func rowTap(
        _ id: SnippetSearchItemID, panel: SnippetSearchPanel?, tail: String, hasSelectedText: Bool, isHeldAfterInsertion: Bool
    ) -> SnippetSearchInsertion {
        guard let panel, panel.rows.contains(id), let item = panel.catalog.item(id) else { return .none }
        switch panel.content {
        case .results(let result):
            func replacing(_ deletion: String) -> SnippetSearchInsertion {
                .replace(SnippetSuggestion(trigger: deletion, title: item.title, body: item.body))
            }
            guard let chip = panel.wordChoices?.selected else { return replacing(result.hits.query.deletion) }
            switch chip.kind {
            case .first:
                return replacing(result.hits.query.deletion)
            case .lastWord:
                return replacing(chip.hits.query.deletion)
            case .earlierWord:
                guard ReplacementGate.allowsSnippetInsertion(isHeldAfterInsertion: isHeldAfterInsertion,
                                                             hasSelectedText: hasSelectedText) else { return .none }
                return .insert(SearchWordInsertion.earlierWordText(item.body, tail: tail))
            }
        case .browse:
            return .insert(item.body)
        case .notFound, .featureOff, .empty:
            return .none
        }
    }
}

public extension InputController {

    /// 줄 누름 판정대로 넣는다 — 실제로 들어갔으면 true
    @discardableResult
    func insertSearched(_ insertion: SnippetSearchInsertion) -> Bool {
        switch insertion {
        case .none: false
        case .replace(let suggestion): insertSnippet(suggestion)
        case .insert(let body): insertBrowsedSnippet(body)
        }
    }
}
