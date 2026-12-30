import Foundation
import TadakDomain
import Testing
@testable import KeyboardCore

/// 찾는 범위와 맞추는 규칙(PDR `snippet-search-tool.md` 3절) — 본문은 시험용으로 지어낸 글이다
@Suite("채움글 찾기 — 찾기")
struct SnippetSearcherTests {

    static func entry(_ triggers: [String], _ title: String, _ body: String) -> SnippetEntry {
        SnippetEntry(triggers: triggers, title: title, body: body)
    }

    static let songs = ExternalPack(name: "노래", license: "자체", mode: .numbered, template: PackTemplate(
        patterns: [TemplatePattern(prefix: "노래", suffix: "장")], titleFormat: "노래 {n}장",
        items: [PackTemplateItem(n: 40, title: "큰 사랑 노래", body: "첫 줄\n둘째 줄"),
                PackTemplateItem(n: 405, title: "", body: "나 같은 사람\n사랑을 부르네"),
                PackTemplateItem(n: 406, title: "사랑의 빛", body: "빛이 있네")]))

    static func catalog(
        order: [SnippetSourceSlot] = [.userSnippets, .pack("song")], user: [SnippetEntry] = [],
        packs: [String: ExternalPack] = ["song": songs], builtIn: [SnippetSourceComposer.BuiltInGroup] = []
    ) -> SnippetSearchCatalog {
        SnippetSourceComposer.compose(order: order, userEntries: user, packs: packs, builtInGroups: builtIn).searchCatalog
    }

    private func find(_ tail: String, in catalog: SnippetSearchCatalog, truncated: Bool = false) -> SnippetSearchResult? {
        SnippetSearcher.search(tail: tail, isTruncated: truncated, in: catalog)
    }

    private func user(_ entries: SnippetEntry...) -> SnippetSearchCatalog {
        Self.catalog(order: [.userSnippets], user: entries, packs: [:])
    }

    private func id(_ section: Int, _ item: Int) -> SnippetSearchItemID { SnippetSearchItemID(section: section, item: item) }

    // MARK: 맞추는 규칙

    @Test("단축어·제목은 띄어쓰기를 빼고 어디든")
    func triggerAndTitleAnywhere() {
        let catalog = user(Self.entry(["우리집주소"], "집", "본문"), Self.entry([], "회사 주 소", "본문"), Self.entry(["전화"], "전화", "본문"))
        #expect(find("주소", in: catalog)?.hits.titles == [id(0, 0), id(0, 1)])
        #expect(find("집 주소", in: catalog)?.hits.titles == [id(0, 0)], "찾을 말의 띄어쓰기도 뺀다")
    }

    @Test("내용은 낱말 첫머리만 — '축하'는 '송축하리'에 안 걸린다")
    func bodyAtWordStartOnly() {
        let catalog = user(Self.entry(["가"], "가", "송축하리"), Self.entry(["나"], "나", "모두 축하해"), Self.entry(["다"], "다", "축하합니다"))
        #expect(find("축하", in: catalog)?.hits.bodies == [id(0, 1), id(0, 2)])
    }

    @Test("내용 — 앞이 문장부호·줄바꿈·낱자·이모지면 첫머리다", arguments: ["“사랑", "가·사랑", "첫 줄\n사랑", "(사랑", "ㅎ사랑", "🙂사랑", "ㆍ사랑", "…사랑", "👨‍👩‍👧사랑"])
    func bodyBoundaries(body: String) {
        #expect(find("사랑", in: user(Self.entry(["가"], "가", body)))?.hits.bodies.count == 1)
    }

    @Test("내용 — 앞이 글자·숫자면 첫머리가 아니다", arguments: ["첫사랑", "a사랑", "7사랑", "é사랑", "e\u{301}사랑", "愛사랑", "1️⃣사랑", "яа사랑"])
    func bodyInsideWord(body: String) {
        #expect(find("사랑", in: user(Self.entry(["가"], "가", body))) == nil)
    }

    @Test("내용의 첫 일치가 낱말 속이어도 뒤의 첫머리를 찾는다")
    func laterWordStart() {
        #expect(find("사랑", in: user(Self.entry(["가"], "가", "첫사랑 그리고 사랑")))?.hits.bodies.count == 1)
    }

    @Test("내용 — 찾을 말의 이어진 띄어쓰기는 한 칸으로 본다")
    func bodyMultiWord() {
        let catalog = user(Self.entry(["가"], "가", "나 같은 사람"))
        #expect(find("나  같은", in: catalog)?.hits.query.text == "나 같은")
        #expect(find("나  같은", in: catalog)?.hits.query.deletion == "나  같은")
    }

    @Test("A~Z만 대소문자를 가리지 않는다")
    func asciiCaseInsensitive() {
        let catalog = user(Self.entry(["ADDR"], "Home", "With LOVE"))
        #expect(find("love", in: catalog)?.hits.bodies.count == 1)
        #expect(find("With", in: catalog)?.hits.bodies.count == 1)
        #expect(find("addr", in: catalog)?.hits.titles.count == 1)
        #expect(find("hOME", in: catalog)?.hits.titles.count == 1)
        #expect(find("é", in: user(Self.entry(["가"], "가", "É"))) == nil)
        #expect(find("a", in: user(Self.entry(["가"], "가", "!A"))) != nil)
        #expect(find("가", in: user(Self.entry(["나"], "나", "@`[{"))) == nil)
    }

    @Test("번호는 숫자로만 친 한 낱말이 똑같을 때만 — 40으로 405는 안 걸린다")
    func numberMatch() {
        let catalog = Self.catalog()
        #expect(find("405", in: catalog)?.hits.titles == [id(0, 1)])
        #expect(find("40", in: catalog)?.hits.titles == [id(0, 0)])
        #expect(find("4", in: catalog) == nil)
        #expect(find("0405", in: catalog) == nil)
    }

    @Test("번호 틀의 글자는 찾지 않는다 · 빈 제목은 틀 제목으로 찾지 않는다")
    func templateWordsNotSearched() {
        #expect(find("노래", in: Self.catalog())?.hits.titles == [id(0, 0)], "제목에 든 것만")
        #expect(find("장", in: Self.catalog()) == nil)
        #expect(find("405장", in: Self.catalog()) == nil)
    }

    @Test("단축어·제목에 걸린 항목은 내용에 또 있어도 한 번만")
    func countsOnce() {
        let result = find("사랑", in: user(Self.entry(["사랑글"], "사랑", "사랑 사랑")))
        #expect(result?.hits.titles.count == 1)
        #expect(result?.hits.bodies.isEmpty == true)
        #expect(result?.hits.count == 1)
    }

    @Test("단축어가 없는 항목도 찾는다 · 본문이 빈 항목은 재료에서 뺀다")
    func emptyTriggerAndEmptyBody() {
        let catalog = user(Self.entry([], "사랑", ""), Self.entry([], "은혜", "사랑 이야기"))
        #expect(find("사랑", in: catalog)?.hits.bodies == [id(0, 0)])
        #expect(catalog.itemCount == 1)
    }

    @Test("한 글자도 찾는다")
    func oneCharacter() {
        #expect(find("나", in: Self.catalog())?.hits.bodies == [id(0, 1)])
    }

    @Test("자모를 풀어 쓴 커서 앞 글도 찾는다(찾을 말만 NFC)")
    func decomposedTail() {
        #expect(find("사랑".decomposedStringWithCanonicalMapping, in: Self.catalog())?.hits.count == 3)
    }

    // MARK: 낱말 줄이기·마지막 낱말

    @Test("걸리는 가장 긴 말을 쓴다")
    func longestWindowWins() {
        let catalog = user(Self.entry(["가"], "가", "나 같은 사람"), Self.entry(["나"], "나", "사람 사람"))
        #expect(find("어제 그 사람", in: catalog)?.hits.query.text == "사람")
        #expect(find("어제 같은 사람", in: catalog)?.hits.query.text == "같은 사람")
        let longer = find("어제 나 같은 사람.", in: catalog)
        #expect(longer?.hits.query.text == "나 같은 사람")
        #expect(longer?.hits.query.deletion == "나 같은 사람.")
        #expect(longer?.lastWord?.query.text == "사람")
        #expect(longer?.lastWord?.query.deletion == "사람.")
        #expect(longer?.hits.count == 1)
        #expect(longer?.lastWord?.count == 2)
        #expect(find("어제 나 같은 사람 ", in: catalog) == nil, "2026-12-22 — 띄어쓰기 뒤에는 찾지 않는다")
    }

    @Test("한 낱말이면 마지막 낱말 결과가 없고, 개수가 같아도 있다(2026-12-22 — 낱말 칩은 지우는 글이 달라 같은 목록이어도 둔다)")
    func lastWordPresence() {
        #expect(find("사랑", in: Self.catalog())?.lastWord == nil)
        #expect(find("빛이 있네", in: Self.catalog())?.lastWord?.count == 1, "'있네'도 한 개 — 그래도 있다")
    }

    /// 정답 — 긴 말부터 하나씩 **모든 항목**을 본다(지름길 없음). 차례는 설계 `joined-space-search.md` 4절 그대로:
    /// 창마다 단축어·제목 ∪ 내용(똑같은 말, 한 항목도 없으면 붙인 말), 모두 0이면 내용 모두 무시(긴 창부터)
    static func longestFirst(_ windows: [SnippetSearchQuery], in catalog: SnippetSearchCatalog) -> SnippetSearchResult? {
        guard let last = windows.last else { return nil }
        func lastWord(_ query: SnippetSearchQuery) -> SnippetSearchHits? {
            query.wordCount == 1 ? nil : fullWordHits(last, in: catalog)
        }
        for query in windows {
            var hits = SnippetSearcher.hits(for: query, in: catalog)
            if hits.bodies.isEmpty, SpacedQueryRule.allowsJoining(query.text) {
                let joined = fullBodies(query, .joined, in: catalog, excluding: Set(hits.titles))
                if !joined.isEmpty { hits = SnippetSearchHits(query: query, titles: hits.titles, bodies: joined, bodyRule: .joined) }
            }
            guard hits.count > 0 else { continue }
            return SnippetSearchResult(hits: hits, lastWord: lastWord(query))
        }
        for query in windows where SpacedQueryRule.allowsAnywhere(query.text) {
            let anywhere = fullBodies(query, .anywhere, in: catalog, excluding: [])
            guard !anywhere.isEmpty else { continue }
            return SnippetSearchResult(hits: SnippetSearchHits(query: query, titles: [], bodies: anywhere, bodyRule: .anywhere),
                                       lastWord: lastWord(query))
        }
        return nil
    }

    /// 낱말 하나의 값 — 똑같은 말, 0이고 4글자 이상이면 내용 모두 무시(모든 항목)
    static func fullWordHits(_ query: SnippetSearchQuery, in catalog: SnippetSearchCatalog) -> SnippetSearchHits {
        let exact = SnippetSearcher.hits(for: query, in: catalog)
        guard exact.count == 0, SpacedQueryRule.allowsAnywhere(query.text) else { return exact }
        return SnippetSearchHits(query: query, titles: [], bodies: fullBodies(query, .anywhere, in: catalog, excluding: []), bodyRule: .anywhere)
    }

    /// 모든 항목에서 내용만 `rule`로. 기본 제공 묶음은 헌법 항목(단축어가 '헌법'으로 시작)과 숫자만 친 낱말일 때 내용을 안 본다
    /// (2026-12-31 — 그 전 2026-12-29에는 기본 제공 묶음의 내용을 하나도 안 봤다). 헌법 판정은 재료의 표시가 아니라 항목 단축어로 따로 한다
    static func fullBodies(
        _ query: SnippetSearchQuery, _ rule: SnippetBodyRule, in catalog: SnippetSearchCatalog, excluding: Set<SnippetSearchItemID>
    ) -> [SnippetSearchItemID] {
        let scanner = SnippetTextScanner(query: query.text)
        var found: [SnippetSearchItemID] = []
        for (section, value) in catalog.sections.enumerated() {
            for item in 0..<value.count {
                let id = SnippetSearchItemID(section: section, item: item)
                if case .builtIn = value.origin {
                    guard query.number == nil, let entry = catalog.item(id), !entry.triggers.contains(where: { $0.hasPrefix("헌법") }) else { continue }
                }
                guard !excluding.contains(id), let body = catalog.body(id), scanner.firstWordStart(in: body, rule: rule) != nil else { continue }
                found.append(id)
            }
        }
        return found
    }

    @Test("★ 지름길 두 갈래로 봐도 모든 항목을 본 것과 결과·순서·단계가 같다 — 무작위 4,000번")
    func narrowedScanMatchesFullScan() {
        // 씨앗을 고정한다 — 단계별 개수 단언이 실행마다 흔들리지 않게(2026-12-23)
        var generator = SnippetSeededGenerator(seed: 0x2026_1223)
        let alphabet = ["가", "가", "나", "나", "다", "A", "a", "4", "4", "1", " ", " ", " ", ".", "ㅅ", "ᆢ", "e\u{301}", "\u{600}", "😀", "\n"]
        func make(_ upper: Int) -> String { (0..<Int.random(in: 0...upper, using: &generator)).map { _ in alphabet.randomElement(using: &generator)! }.joined() }
        var multiWordHits = 0
        var rules: [SnippetBodyRule: Int] = [:]
        for _ in 0..<4_000 {
            let tail = make(9)
            // 반은 친 글을 넣는다 — 그러지 않으면 여러 낱말이 걸리는 일이 드물다. 띄어쓰기를 뺀 것(붙인 말)·
            // 글자 사이에 띄어쓰기를 끼운 것(모두 무시)도 섞는다(2026-12-23)
            func body() -> String {
                let typed: String
                switch Int.random(in: 0..<6, using: &generator) {
                case 0, 1: typed = tail
                case 2: typed = tail.filter { !$0.isWhitespace }
                case 3: typed = tail.map { Bool.random(using: &generator) ? "\($0) " : "\($0)" }.joined()
                default: typed = ""
                }
                return "글 " + make(10) + typed
            }
            let songs = ExternalPack(name: "노래", license: "", mode: .numbered, template: PackTemplate(
                patterns: [TemplatePattern(prefix: "노래", suffix: "장")], titleFormat: "노래 {n}장",
                items: [4, 44].map { PackTemplateItem(n: $0, title: make(5), body: body()) }))
            // 기본 제공 묶음도 섞는다 — 헌법 항목(단축어가 '헌법'으로 시작)은 단축어·제목만, 나머지는 내용까지(2026-12-31)
            let builtIn = SnippetSourceComposer.BuiltInGroup(packID: SnippetPack.greetings, entries: (0..<4).map { index in
                Self.entry([(index.isMultiple(of: 2) ? "헌법" : "") + make(4)], make(5), body())
            })
            let catalog = Self.catalog(user: (0..<4).map { _ in Self.entry([make(4)], make(5), body()) }, packs: ["song": songs], builtIn: [builtIn])
            let windows = SnippetSearchQuery.windows(inTail: tail, isTruncated: false)
            let result = SnippetSearcher.search(windows, in: catalog)
            #expect(result == Self.longestFirst(windows, in: catalog))
            if let result, result.hits.query.wordCount > 1 { multiWordHits += 1 }
            if let rule = result?.hits.bodyRule, !(result?.hits.bodies.isEmpty ?? true) { rules[rule, default: 0] += 1 }
        }
        #expect(multiWordHits > 500, "여러 낱말이 걸리는 경우가 실제로 나와야 한다")
        #expect(rules[.joined, default: 0] > 40, "붙인 말로 걸리는 경우가 실제로 나와야 한다")
        #expect(rules[.anywhere, default: 0] > 5, "모두 무시로 걸리는 경우가 실제로 나와야 한다")
    }

    @Test("마지막 낱말이 숫자뿐이어도 긴 말은 모든 항목에서 찾는다 — 기본 제공 '헌법 10조'는 '1'로는 안 걸려도 '헌법 1'로는 걸린다(2026-12-29)")
    func numberLastWordDoesNotNarrow() {
        let group = SnippetSourceComposer.BuiltInGroup(packID: SnippetPack.anthem, entries: [
            Self.entry(["헌법 1조"], "헌법 제1조", "본문"), Self.entry(["헌법 10조"], "헌법 제10조", "본문"),
        ])
        let catalog = Self.catalog(order: [], packs: [:], builtIn: [group])
        #expect(find("1", in: catalog)?.hits.titles == [id(0, 0)])
        let result = find("헌법 1", in: catalog)
        #expect(result?.hits.titles == [id(0, 0), id(0, 1)])
        #expect(result?.lastWord?.titles == [id(0, 0)], "마지막 낱말 칩은 '1' 하나를 친 것과 같다")
        let windows = SnippetSearchQuery.windows(inTail: "헌법 1", isTruncated: false)
        #expect(SnippetSearcher.search(windows, in: catalog) == Self.longestFirst(windows, in: catalog))
    }

    @Test("★ 숫자 낱말로 끝나는 꼬리 — 지름길로 봐도 모든 항목을 본 것과 같다, 기본 제공 묶음 섞음(무작위 3,000번, 2026-12-29)")
    func numberTailsMatchFullScan() {
        var generator = SnippetSeededGenerator(seed: 0x2026_1229)
        let alphabet = ["가", "나", " ", " ", "1", "4", "4", "14"]
        func make(_ upper: Int) -> String { (0..<Int.random(in: 1...upper, using: &generator)).map { _ in alphabet.randomElement(using: &generator)! }.joined() }
        var numberLastMultiWord = 0
        for _ in 0..<3_000 {
            // 낱말 + 띄어쓰기 + 숫자 — '가 1'이 '가 14'에 맞는데 '1'은 통째로 같은 번호가 아닌 꼴이 자주 나온다
            let tail = make(4) + " " + ["1", "4", "14", "41", "44"].randomElement(using: &generator)!
            let builtIn = SnippetSourceComposer.BuiltInGroup(packID: SnippetPack.anthem, entries: (0..<4).map { index in
                Self.entry([(index.isMultiple(of: 2) ? "헌법 " : "") + make(5)], make(5), make(6))
            })
            let catalog = Self.catalog(user: [Self.entry([make(4)], make(5), make(6))], builtIn: [builtIn])
            let windows = SnippetSearchQuery.windows(inTail: tail, isTruncated: false)
            let result = SnippetSearcher.search(windows, in: catalog)
            #expect(result == Self.longestFirst(windows, in: catalog), "\(tail)")
            if windows.last?.number != nil, let result, result.hits.query.wordCount > 1 { numberLastMultiWord += 1 }
        }
        #expect(numberLastMultiWord > 300, "숫자로 끝나는 여러 낱말 말이 실제로 걸려야 한다")
    }

    @Test("옛 결합형 낱자에 붙은 말 — 마지막 낱말만으로는 안 걸려도 긴 말은 찾는다")
    func lastWordGluedToOldJamo() {
        let catalog = user(Self.entry([], "제목", "모두 가ᆢ나 있네"))
        let result = find("가ᆢ나", in: catalog)
        #expect(result?.hits.bodies == [id(0, 0)])
        #expect(result?.hits.query.wordCount == 2)
        #expect(result?.lastWord?.count == 0)
    }

    @Test("아무것도 안 걸리면 nil")
    func nothing() {
        #expect(find("어제 만난 컴퓨터", in: Self.catalog()) == nil)
        #expect(find("", in: Self.catalog()) == nil)
    }

    // MARK: 순서·재료

    @Test("첫머리 → 가운데 → 내용, 층 안은 채움글 순서·항목 순서. 기본 제공 묶음은 같은 층에서 마지막, 내용은 헌법만 안 본다(2026-12-31)")
    func order() {
        let group = SnippetSourceComposer.BuiltInGroup(packID: SnippetPack.greetings, entries: [
            Self.entry(["사랑해요"], "인사", "본문"), Self.entry(["축하"], "큰 사랑", "본문"), Self.entry(["감사"], "감사", "사랑합니다"),
            Self.entry(["헌법 1조"], "헌법 제1조", "사랑의 조문"),
        ])
        let catalog = Self.catalog(
            order: [.pack("song"), .userSnippets], user: [Self.entry(["내사랑"], "내것", "본문"), Self.entry(["사랑"], "둘째", "본문")], builtIn: [group])
        let result = find("사랑", in: catalog)
        #expect(result?.hits.titles == [id(0, 2), id(1, 1), id(2, 0), id(0, 0), id(1, 0), id(2, 1)])
        #expect(result?.hits.bodies == [id(0, 1), id(2, 2)], "기본 제공의 내용 '사랑합니다'는 내용 층 끝에, 헌법의 '사랑의 조문'은 안 걸린다")
        #expect(catalog.sections.map(\.origin) == [.pack(name: "노래"), .user, .builtIn(id: SnippetPack.greetings)])
    }

    @Test("실리지 않은 팩은 재료에도 없다 · 빈 묶음은 만들지 않는다")
    func excludedPacks() {
        #expect(Self.catalog(order: [.userSnippets, .pack("song")], packs: [:]).sections.isEmpty)
        #expect(Self.catalog().sections.count == 1, "내 채움글이 비었다")
    }

    @Test("매처가 받는 문구·템플릿은 그대로다 — 재료를 더해도")
    func matcherSourcesUnchanged() {
        let blank = Self.entry(["빈"], "빈", "")
        let sources = SnippetSourceComposer.compose(
            order: [.userSnippets, .pack("song")], userEntries: [blank, blank], packs: ["song": Self.songs], builtInGroups: [])
        #expect(sources.entries == [blank, blank])
        #expect(sources.templates != nil)
    }

    @Test("기본 제공 팩 — 같은 팩 안에서 제목과 본문이 같은 항목은 하나만. 국가 상징문 137, 인사와 상용구 25")
    func bundledDeduplication() throws {
        let catalog = try Self.bundledCatalog()
        #expect(catalog.sections.map(\.count) == [137, 25])
    }

    @Test("내 채움글과 외부 팩의 중복은 손대지 않는다")
    func userDuplicatesStay() {
        let same = Self.entry(["가"], "가", "본문")
        #expect(user(same, same).itemCount == 2)
    }

    static func bundledCatalog() throws -> SnippetSearchCatalog {
        let resources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("TadakData/Sources/TadakData/Resources")
        func load(_ name: String) throws -> [SnippetEntry] {
            try JSONDecoder().decode([SnippetEntry].self, from: Data(contentsOf: resources.appendingPathComponent("\(name).json")))
        }
        return SnippetSourceComposer.compose(order: [], userEntries: [], packs: [:], builtInGroups: [
            .init(packID: SnippetPack.anthem, entries: try load("Snippets")),
            .init(packID: SnippetPack.greetings, entries: try load("Greetings")),
        ]).searchCatalog
    }

    // MARK: 느린 정답과 비교

    /// 글자 단위로 다시 쓴 정답 — 바이트 찾기와 같은 답이어야 한다
    private enum Reference {
        static func isWord(_ c: Character) -> Bool {
            guard let scalar = c.unicodeScalars.first else { return false }
            if (0x3130...0x318F).contains(scalar.value) || (0x1100...0x11FF).contains(scalar.value) { return false }
            return c.isLetter || c.isNumber
        }
        static func fold(_ c: Character) -> Character {
            guard let ascii = c.asciiValue, (65...90).contains(ascii) else { return c }
            return Character(UnicodeScalar(ascii + 32))
        }
        static func body(_ needle: String, _ text: String) -> Bool {
            let n = needle.map(fold), t = text.map(fold)
            guard t.count >= n.count else { return false }
            return (0...(t.count - n.count)).contains { i in
                Array(t[i..<(i + n.count)]) == n && (i == 0 || !isWord(t[i - 1]))
            }
        }
        /// 숫자만인 찾을 말 — 원문에서 앞뒤 글자가 ASCII 숫자가 아닌 자리만. nil = 안 걸림, true = 첫머리(앞이 띄어쓰기뿐)
        static func wholeNumber(_ needle: String, _ text: String) -> Bool? {
            let n = Array(needle), t = Array(text)
            guard t.count >= n.count else { return nil }
            func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }
            let starts = (0...(t.count - n.count)).filter { i in
                Array(t[i..<(i + n.count)]) == n && (i == 0 || !isDigit(t[i - 1])) && (i + n.count == t.count || !isDigit(t[i + n.count]))
            }
            guard let first = starts.first else { return nil }
            return t[..<first].allSatisfy(\.isWhitespace)
        }

        /// nil = 안 걸림, true = 첫머리
        static func compact(_ needle: String, _ text: String) -> Bool? {
            let n = needle.filter { !$0.isWhitespace }.map(fold), t = text.filter { !$0.isWhitespace }.map(fold)
            guard t.count >= n.count else { return nil }
            let starts = (0...(t.count - n.count)).filter { Array(t[$0..<($0 + n.count)]) == n }
            return starts.isEmpty ? nil : starts.contains(0)
        }
    }

    @Test("★ 바이트 찾기 = 글자 단위 정답 — 무작위 4,000번, 내 채움글과 기본 제공 묶음(헌법과 나머지) 모두(2026-12-31)")
    func matchesReference() {
        let pieces = ["사랑", "사", "랑", "은혜", "a", "A", "b", "7", " ", "\n", "\u{3000}", ",", "·", "“", "ㅅ", "ㆍ", "🙂", "é", "愛", "1", "0", "17"]
        let words = ["사랑", "사", "a", "Ab", "7", "사랑 은혜", "랑 사", "은혜", "愛", "사,랑", "1", "17", "0", "사1"]
        var random = SplitMix(seed: 7)
        func make(_ upper: Int) -> String {
            (0..<Int.random(in: 1...upper, using: &random)).map { _ in pieces.randomElement(using: &random)! }.joined()
        }
        for _ in 0..<4_000 {
            let entry = Self.entry([make(3)], make(4), make(12))
            let word = words.randomElement(using: &random)!
            let query = SnippetSearchQuery.windows(inTail: word, isTruncated: false)[0]
            let hits = SnippetSearcher.hits(for: query, in: user(entry))
            let heads = [Reference.compact(word, entry.triggers[0]), Reference.compact(word, entry.title)].compactMap { $0 }
            #expect(hits.titles.count == (heads.isEmpty ? 0 : 1), "\(word) / \(entry)")
            #expect(hits.bodies.count == (heads.isEmpty && Reference.body(word, entry.body) ? 1 : 0), "\(word) / \(entry)")

            // 기본 제공 묶음 — 숫자만 친 낱말은 단축어·제목에서 통째로 같은 수만, 내용은 헌법이 아니고 숫자만 친 낱말이 아닐 때만
            // (2026-12-31). 머리 여부는 같은 첫머리 둘과 견줘 본다
            let lead = Self.entry([word], word, "본문")
            let isNumber = Int(word).map { String($0) == word } ?? false
            for constitution in [false, true] {
                let target = constitution ? Self.entry(["헌법" + entry.triggers[0]], entry.title, entry.body) : entry
                // (뒤에 둔 `lead`는 늘 첫머리 — 앞의 항목이 첫머리면 앞, 가운데면 `lead` 뒤에 온다)
                let builtIn = Self.catalog(order: [], packs: [:], builtIn: [.init(packID: SnippetPack.greetings, entries: [target, lead])])
                let builtInHits = SnippetSearcher.hits(for: query, in: builtIn)
                let named = [target.triggers[0], target.title].compactMap { isNumber ? Reference.wholeNumber(word, $0) : Reference.compact(word, $0) }
                let byBody = named.isEmpty && !constitution && !isNumber && Reference.body(word, target.body)
                let expected = named.isEmpty ? [id(0, 1)] : named.contains(true) ? [id(0, 0), id(0, 1)] : [id(0, 1), id(0, 0)]
                #expect(builtInHits.titles == expected, "\(word) / \(target)")
                #expect(builtInHits.bodies == (byBody ? [id(0, 0)] : []), "\(word) / \(target)")
            }
        }
    }

    @Test("띄어쓰기로 보는 글자가 Character.isWhitespace와 똑같다 — 모든 유니코드 스칼라")
    func whitespaceMatchesCharacter() {
        var wrong: [UInt32] = []
        for value in UInt32(0)...0x10FFFF {
            guard let scalar = Unicode.Scalar(value) else { continue }
            let length = Array(String(scalar).utf8).withUnsafeBufferPointer { SnippetTextScanner.whitespaceLength($0, at: 0) }
            if (length > 0) != Character(scalar).isWhitespace || (length > 0 && length != String(scalar).utf8.count) { wrong.append(value) }
        }
        #expect(wrong.isEmpty, "\(wrong.prefix(10))")
    }

    @Test("이어져 있지 않은 글(NSString에서 온 것)도 찾는다")
    func nonContiguousStorage() {
        let bridged = NSString(string: "첫사랑 그리고 사랑") as String
        #expect(find("사랑", in: user(Self.entry(["가"], "가", bridged)))?.hits.bodies.count == 1)
    }
}

/// 씨앗이 같으면 같은 수열을 내는 생성기(SplitMix64) — 무작위 시험을 실행마다 같게 한다
private struct SnippetSeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
