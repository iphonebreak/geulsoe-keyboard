import TadakDomain

/// 채움글 찾기의 재료 — 매처를 만들 때 메모리에 있는 **그 배열을 나눠 쓴다**(PDR `snippet-search-tool.md` 3-1·8절).
///
/// 내 채움글·켜 둔 외부 팩·켜 둔 기본 제공 문구 팩만 든다(성경·날짜 없음). 묶음 순서는 `SnippetSourceComposer.compose`의 순서 그대로다.
/// **기본 제공 묶음은 단축어와 제목으로만 찾는다**(2026-12-29 사장님 결정 — `searchesBody`. 그 전 2026-12-21에는 아예 찾지 않았다).
/// 훑어보기·'넣을 글 없음' 판정은 모든 묶음을 본다.
/// 본문이 빈 항목은 뺀다. 찾은 자리는 `SnippetSearchItemID`로만 들고 글은 그릴 때 꺼낸다.
public struct SnippetSearchCatalog: Sendable {

    /// 묶음 하나 — 내 채움글, 외부 팩, 기본 제공 팩
    public struct Section: Sendable {
        enum Items: Sendable {
            case entries([SnippetEntry])
            case template(PackTemplate)
        }

        public let origin: SnippetOrigin
        let items: Items

        /// 내용까지 찾는 묶음인가 — 가져온 팩과 내 채움글은 참. 기본 제공 문구(국가 상징문, 인사와 상용구)는 거짓이라
        /// **단축어와 제목만** 보고, 숫자만 친 낱말은 그 숫자가 통째로 같은 번호일 때만 맞는다(`SnippetSearcher.hits`)
        /// (2026-12-29 사장님 결정, PDR `snippet-search-tool.md` '2026-12-29 개정' — 헌법 조문이 '사랑'에 섞이지 않게)
        public var searchesBody: Bool {
            if case .builtIn = origin { return false }
            return true
        }

        public var count: Int {
            switch items {
            case .entries(let entries): entries.count
            case .template(let template): template.items.count
            }
        }
    }

    public private(set) var sections: [Section] = []

    public init() {}

    /// 넣을 글이 하나도 없나 — 빈 묶음은 만들지 않으므로 묶음이 없으면 빈 것이다
    public var isEmpty: Bool { sections.isEmpty }

    public var itemCount: Int { sections.reduce(0) { $0 + $1.count } }

    /// 켜 둔 가져온 팩이나 내 채움글이 하나라도 있나 — 찾아서 0개일 때 '찾은 채움글이 없어요'를 보일지, 훑어보기를 열지 가른다
    /// (2026-12-29 — 기본 제공 문구만 켜 둔 사람은 훑어보기, `SnippetSearchGate.toolTap`)
    public var hasImportedOrOwnSnippets: Bool {
        sections.contains { if case .builtIn = $0.origin { false } else { true } }
    }

    /// 화면에 보일 항목 하나. 번호가 어긋나면 nil
    public func item(_ id: SnippetSearchItemID) -> SnippetSearchItem? {
        guard sections.indices.contains(id.section), id.item >= 0, id.item < sections[id.section].count else { return nil }
        let section = sections[id.section]
        switch section.items {
        case .entries(let entries):
            let entry = entries[id.item]
            // 제목이 비었으면 단축어, 그것도 없으면 본문 첫 줄 — 빈 줄을 보이지 않는다
            let title = [entry.title, entry.primaryTrigger].first { !$0.isEmpty } ?? SnippetPreviewLine.firstLine(of: entry.body)
            return SnippetSearchItem(origin: section.origin, title: title, body: entry.body, ownTitle: entry.title,
                                     triggers: entry.triggers, number: nil)
        case .template(let template):
            let item = template.items[id.item]
            return SnippetSearchItem(origin: section.origin, title: template.title(for: item), body: item.body, ownTitle: item.title,
                                     triggers: [], number: item.n)
        }
    }

    /// 항목 본문만 — 찾기(`SnippetSearcher`의 붙인 말·모두 무시 단계)가 쓴다. 줄 글을 만들지 않는다. 번호가 어긋나면 nil
    func body(_ id: SnippetSearchItemID) -> String? {
        guard sections.indices.contains(id.section), id.item >= 0, id.item < sections[id.section].count else { return nil }
        switch sections[id.section].items {
        case .entries(let entries): return entries[id.item].body
        case .template(let template): return template.items[id.item].body
        }
    }

    // MARK: 만들기 — `SnippetSourceComposer`만 부른다

    mutating func append(entries: [SnippetEntry], origin: SnippetOrigin) {
        // 빈 것이 없으면 배열을 그대로 나눠 쓴다(사본 없음)
        let usable = entries.contains { $0.body.isEmpty } ? entries.filter { !$0.body.isEmpty } : entries
        guard !usable.isEmpty else { return }
        sections.append(Section(origin: origin, items: .entries(usable)))
    }

    mutating func append(template: PackTemplate, origin: SnippetOrigin) {
        var usable = template
        if template.items.contains(where: { $0.body.isEmpty }) { usable.items = template.items.filter { !$0.body.isEmpty } }
        guard !usable.items.isEmpty else { return }
        sections.append(Section(origin: origin, items: .template(usable)))
    }

    /// 기본 제공 팩 — 띄어쓰기만 다른 옛 중복이 있어 **같은 팩 안에서 제목과 본문이 같으면 앞의 하나만** 싣는다.
    /// 뒤의 중복은 버리지 않고 **단축어를 앞 항목에 모은다**(2026-12-29 — '국기맹세'가 '국기에 대한 맹세'에 합쳐지며 사라졌다).
    /// 띄어쓰기를 빼면 같은 단축어(`SnippetEntry.normalizedTrigger`)는 하나만. 항목 수·차례·제목·본문은 그대로다
    mutating func append(builtIn entries: [SnippetEntry], packID: String) {
        var unique: [SnippetEntry] = []
        var keptIndex: [TitleAndBody: Int] = [:]
        for entry in entries {
            let key = TitleAndBody(title: entry.title, body: entry.body)
            guard let index = keptIndex[key] else {
                keptIndex[key] = unique.count
                unique.append(entry)
                continue
            }
            let kept = unique[index]
            var seen = Set(kept.triggers.map(SnippetEntry.normalizedTrigger))
            let added = entry.triggers.filter { seen.insert(SnippetEntry.normalizedTrigger($0)).inserted }
            guard !added.isEmpty else { continue }
            unique[index] = SnippetEntry(triggers: kept.triggers + added, title: kept.title, body: kept.body)
        }
        append(entries: unique, origin: .builtIn(id: packID))
    }

    private struct TitleAndBody: Hashable {
        let title: String
        let body: String
    }
}

/// 항목의 자리 — 묶음 번호와 그 안의 번호. 이름이 같은 팩이 둘이어도 섞이지 않는다
public struct SnippetSearchItemID: Hashable, Sendable {
    public let section: Int
    public let item: Int

    public init(section: Int, item: Int) {
        self.section = section
        self.item = item
    }
}

/// 한 줄에 보이고 넣을 글 — 줄을 그리거나 누를 때만 만든다
public struct SnippetSearchItem: Equatable, Sendable {
    public let origin: SnippetOrigin
    public let title: String
    public let body: String
    /// 직접 적은 제목 — 찾기는 이것만 본다(번호 틀로 만든 제목은 보이기만 한다)
    let ownTitle: String
    let triggers: [String]
    /// 번호형 팩의 번호
    let number: Int?
}
