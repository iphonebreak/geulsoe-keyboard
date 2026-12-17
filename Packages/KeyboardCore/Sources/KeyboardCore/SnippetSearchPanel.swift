import TadakDomain

/// 고르기 줄에서 고르는 것 — 목록 판은 전체·단축어, 제목·내용, 훑어보기는 묶음
public enum SnippetSearchScope: Hashable, Sendable {
    case all
    case titles
    case bodies
    /// 묶음 **번호** — 이름이 같은 팩이 둘일 수 있다
    case section(Int)
}

/// 고르기 칩 하나
public struct SnippetSearchFilter: Equatable, Identifiable, Sendable {
    public let scope: SnippetSearchScope
    public let name: String
    public let count: Int

    public var id: SnippetSearchScope { scope }
    public var chipLabel: String { SnippetSearchText.chip(name: name, count: count) }
}

/// 채움글 찾기 판 — **값 하나**(PDR `snippet-search-tool.md` 4절). 뷰 상태가 이 값을 들면 열림, nil이면 닫힘이다.
///
/// 고른 칩도 여기 있다 — 다시 찾으면 목록과 함께 '전체'로 돌아가야 해서 뷰의 `@State`에 두지 않는다. 열린 동안 다시 찾지 않는다(얼림).
/// ★ 찾은 말·목록은 사용자 유래다 — 판이 닫히면 사라지고, 저장·로그·분석 어디에도 넣지 않는다(보안 규칙).
public struct SnippetSearchPanel: Sendable {

    public enum Content: Equatable, Sendable {
        case results(SnippetSearchResult)
        /// 낱말이 없거나, 선택 영역이 있거나, 방금 채움글을 넣었다
        case browse
        case notFound(query: String)
        /// 채움글 사용이 꺼짐
        case featureOff
        /// 채움글은 켜졌는데 넣을 글이 없음
        case empty
    }

    /// 스크롤을 맨 위로 되돌릴 때를 아는 값 — 고른 칩이나 찾은 말이 바뀌면 달라진다
    public struct ListID: Hashable, Sendable {
        let scope: SnippetSearchScope
        let deletion: String
    }

    public let catalog: SnippetSearchCatalog
    public let content: Content
    public let filters: [SnippetSearchFilter]
    public let selected: SnippetSearchScope
    /// 지금 고른 칩의 줄들
    public let rows: [SnippetSearchItemID]

    init(catalog: SnippetSearchCatalog, content: Content) {
        let filters = Self.filters(for: content, catalog: catalog)
        self.init(catalog: catalog, content: content, filters: filters, selected: filters.first?.scope ?? .all)
    }

    private init(catalog: SnippetSearchCatalog, content: Content, filters: [SnippetSearchFilter], selected: SnippetSearchScope) {
        self.catalog = catalog
        self.content = content
        self.filters = filters
        self.selected = selected
        self.rows = Self.rows(for: content, scope: selected, catalog: catalog)
    }

    // MARK: 그릴 것

    /// 찾은 말 — 목록 판만
    public var query: String? {
        guard case .results(let result) = content else { return nil }
        return result.hits.query.text
    }

    /// 다시 찾기 칩이 있으면 그 결과
    public var narrower: SnippetSearchHits? {
        guard case .results(let result) = content else { return nil }
        return result.narrower
    }

    /// 안내 판이면 가운데 두 줄, 줄이 있는 판이면 nil
    public var messageLines: [String]? {
        switch content {
        case .results, .browse: nil
        case .notFound(let query): SnippetSearchText.notFoundLines(query: query)
        case .featureOff: SnippetSearchText.featureOffLines
        case .empty: SnippetSearchText.emptyLines
        }
    }

    public var listID: ListID {
        guard case .results(let result) = content else { return ListID(scope: selected, deletion: "") }
        return ListID(scope: selected, deletion: result.hits.query.deletion)
    }

    // MARK: VoiceOver

    /// 판이 열릴 때·다시 찾은 뒤 한 번 읽는 말
    public var announcement: String {
        if let messageLines { return SnippetSearchText.spokenNotice(messageLines) }
        if let query { return SnippetSearchText.spokenCount(name: query, count: rows.count) }
        return filterValue
    }

    /// 고르기 줄 이름
    public var filterLabel: String {
        query == nil ? SnippetSearchText.browseFilterLabel : SnippetSearchText.resultsFilterLabel
    }

    /// 고르기 줄 값 — 「단축어, 제목, 42개」
    public var filterValue: String {
        filters.first { $0.scope == selected }.map { SnippetSearchText.spokenCount(name: $0.name, count: $0.count) } ?? ""
    }

    /// 위아래로 쓸어 옮겨 갈 이웃 칩 — 끝에서 멈춘다(책 고르기 줄과 같은 관례)
    public func neighbor(offset: Int) -> SnippetSearchScope? {
        guard let current = filters.firstIndex(where: { $0.scope == selected }), filters.indices.contains(current + offset) else { return nil }
        return filters[current + offset].scope
    }

    // MARK: 바꾸기

    /// 다른 칩을 고른 판. 없는 칩이면 그대로
    public func selecting(_ scope: SnippetSearchScope) -> SnippetSearchPanel {
        guard scope != selected, filters.contains(where: { $0.scope == scope }) else { return self }
        return SnippetSearchPanel(catalog: catalog, content: content, filters: filters, selected: scope)
    }

    /// 마지막 낱말로 다시 찾은 판 — 고르기는 '전체'로, 지울 글도 그 낱말부터. 다시 찾을 것이 없으면 nil
    public func narrowed() -> SnippetSearchPanel? {
        narrower.map { SnippetSearchPanel(catalog: catalog, content: .results(SnippetSearchResult(hits: $0, narrower: nil))) }
    }

    private static func filters(for content: Content, catalog: SnippetSearchCatalog) -> [SnippetSearchFilter] {
        switch content {
        case .results(let result):
            let hits = result.hits
            return [SnippetSearchFilter(scope: .all, name: SnippetSearchText.allName, count: hits.count),
                    SnippetSearchFilter(scope: .titles, name: SnippetSearchText.titlesName, count: hits.titles.count),
                    SnippetSearchFilter(scope: .bodies, name: SnippetSearchText.bodiesName, count: hits.bodies.count)]
                .filter { $0.count > 0 }
        case .browse:
            return catalog.sections.enumerated().map { index, section in
                SnippetSearchFilter(scope: .section(index), name: SnippetCandidateText.originName(section.origin), count: section.count)
            }
        case .notFound, .featureOff, .empty:
            return []
        }
    }

    private static func rows(for content: Content, scope: SnippetSearchScope, catalog: SnippetSearchCatalog) -> [SnippetSearchItemID] {
        switch (content, scope) {
        case (.results(let result), .all): result.hits.titles + result.hits.bodies
        case (.results(let result), .titles): result.hits.titles
        case (.results(let result), .bodies): result.hits.bodies
        case (.browse, .section(let section)):
            catalog.sections[section].indices.map { SnippetSearchItemID(section: section, item: $0) }
        default: []
        }
    }
}

private extension SnippetSearchCatalog.Section {
    var indices: Range<Int> { 0..<count }
}
