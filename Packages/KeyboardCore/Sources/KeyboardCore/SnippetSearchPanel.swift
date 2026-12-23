import Foundation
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
/// 고른 칩도 여기 있다 — 낱말을 고르면 목록과 함께 '전체'로 돌아가야 해서 뷰의 `@State`에 두지 않는다. 열린 동안 다시 찾지 않는다(얼림).
/// 낱말 칩(2026-12-22)은 판을 연 **뒤** 주 스레드 밖에서 세어 `withWordChoices`로 끼운다 — 그 전과 칩이 없는 판은 지금 그대로다.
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

    /// 스크롤을 맨 위로 되돌릴 때를 아는 값 — 고른 칩이나 찾은 말(고른 낱말)이 바뀌면 달라진다
    public struct ListID: Hashable, Sendable {
        let scope: SnippetSearchScope
        let deletion: String
        /// 고른 낱말 칩 번호 — 앞쪽 낱말 둘은 지울 글(빈 글)이 같아 번호로 가른다. 칩이 없으면 0(처음 칩과 같다 — 끼워도 스크롤이 튀지 않는다)
        public let word: Int
    }

    public let catalog: SnippetSearchCatalog
    public let content: Content
    public let filters: [SnippetSearchFilter]
    public let selected: SnippetSearchScope
    /// 지금 고른 칩의 줄들
    public let rows: [SnippetSearchItemID]
    /// 낱말마다 고르는 칩 — 목록 판에서 세기가 끝난 뒤에만 있다. nil이면 줄 맨 앞은 굵은 찾은 말 글자(지금 그대로)
    public let wordChoices: SnippetSearchWordChoices?

    init(catalog: SnippetSearchCatalog, content: Content) {
        let filters = Self.filters(for: content, hits: Self.hits(content, nil), catalog: catalog)
        self.init(catalog: catalog, content: content, wordChoices: nil, filters: filters, selected: filters.first?.scope ?? .all)
    }

    private init(
        catalog: SnippetSearchCatalog, content: Content, wordChoices: SnippetSearchWordChoices?, filters: [SnippetSearchFilter],
        selected: SnippetSearchScope
    ) {
        self.catalog = catalog
        self.content = content
        self.wordChoices = wordChoices
        self.filters = filters
        self.selected = selected
        self.rows = Self.rows(for: content, hits: Self.hits(content, wordChoices), scope: selected, catalog: catalog)
    }

    /// 지금 목록을 낸 결과 — 고른 낱말 칩, 없으면 처음 결과. 목록 판이 아니면 nil
    private static func hits(_ content: Content, _ wordChoices: SnippetSearchWordChoices?) -> SnippetSearchHits? {
        guard case .results(let result) = content else { return nil }
        return wordChoices?.selected.hits ?? result.hits
    }

    // MARK: 그릴 것

    /// 처음 찾은 말 — 목록 판만. 낱말 칩이 없을 때 줄 맨 앞의 굵은 글자다
    public var query: String? {
        firstResult?.hits.query.text
    }

    /// 처음 결과(판을 연 그 결과) — 목록 판만. 판을 열어 둘지(`SnippetSearchGate.keepsOpen`)와 늦은 칩 받기가 이것을 본다
    public var firstResult: SnippetSearchResult? {
        guard case .results(let result) = content else { return nil }
        return result
    }

    /// 지금 목록의 찾을 말 — 고른 낱말(형광펜·처음 칩이면 처음 찾은 말). 목록 판이 아니면 nil
    public var searchedQuery: SnippetSearchQuery? {
        Self.hits(content, wordChoices)?.query
    }

    /// 지금 목록의 내용을 찾은 띄어쓰기 규칙 — 형광펜·둘째 줄이 같은 규칙으로 칠한다(2026-12-23). 목록 판이 아니면 nil
    public var searchedBodyRule: SnippetBodyRule? {
        Self.hits(content, wordChoices)?.bodyRule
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
        guard case .results(let result) = content else { return ListID(scope: selected, deletion: "", word: 0) }
        let word = wordChoices?.selectedIndex ?? 0
        return ListID(scope: selected, deletion: wordChoices?.selected.hits.query.deletion ?? result.hits.query.deletion, word: word)
    }

    // MARK: VoiceOver

    /// 판이 열릴 때 한 번 읽는 말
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

    /// 다른 칩을 고른 판. 없는 칩이면 그대로. 고른 낱말은 그대로 둔다
    public func selecting(_ scope: SnippetSearchScope) -> SnippetSearchPanel {
        guard scope != selected, filters.contains(where: { $0.scope == scope }) else { return self }
        return SnippetSearchPanel(catalog: catalog, content: content, wordChoices: wordChoices, filters: filters, selected: scope)
    }

    /// 다 센 낱말 칩을 끼운 판 — 처음 칩이 골라져 있어 목록·고른 종류·스크롤 자리가 그대로다. 목록 판이 아니면 그대로
    public func withWordChoices(_ choices: SnippetSearchWordChoices) -> SnippetSearchPanel {
        guard case .results = content else { return self }
        return SnippetSearchPanel(catalog: catalog, content: content, wordChoices: choices, filters: filters, selected: selected)
    }

    /// 낱말 칩 묶음에 한 일(접힌 칩 누름·펼친 칩 누름·VoiceOver 쓸기)을 적용한 판(2026-12-22 접기 — 구절 찾기 판과 한 벌인
    /// `SearchWordFold.step`). 고른 낱말이 바뀌면 그 낱말의 목록·종류 '전체'(목록은 `listID`가 바뀌어 맨 위로), 펼치기·접기만이면 목록과 종류 고르기가 그대로다.
    /// 칩이 없거나 아무 일도 없으면 nil. 누름을 받을지(0.4초)는 부르는 쪽이 먼저 본다
    public func applyingWordAction(_ action: SearchWordAction, at now: TimeInterval) -> SnippetSearchPanel? {
        guard let choices = wordChoices, let next = choices.applying(action, at: now) else { return nil }
        guard next.selectedIndex != choices.selectedIndex else {
            return SnippetSearchPanel(catalog: catalog, content: content, wordChoices: next, filters: filters, selected: selected)
        }
        return replacingWordChoices(next)
    }

    private func replacingWordChoices(_ next: SnippetSearchWordChoices) -> SnippetSearchPanel {
        let filters = Self.filters(for: content, hits: next.selected.hits, catalog: catalog)
        return SnippetSearchPanel(catalog: catalog, content: content, wordChoices: next, filters: filters, selected: filters.first?.scope ?? .all)
    }

    private static func filters(for content: Content, hits: SnippetSearchHits?, catalog: SnippetSearchCatalog) -> [SnippetSearchFilter] {
        switch content {
        case .results:
            guard let hits else { return [] }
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

    private static func rows(
        for content: Content, hits: SnippetSearchHits?, scope: SnippetSearchScope, catalog: SnippetSearchCatalog
    ) -> [SnippetSearchItemID] {
        switch (content, scope) {
        case (.results, .all): hits.map { $0.titles + $0.bodies } ?? []
        case (.results, .titles): hits?.titles ?? []
        case (.results, .bodies): hits?.bodies ?? []
        case (.browse, .section(let section)):
            catalog.sections[section].indices.map { SnippetSearchItemID(section: section, item: $0) }
        default: []
        }
    }
}

private extension SnippetSearchCatalog.Section {
    var indices: Range<Int> { 0..<count }
}
