import Foundation
import HangulEngine
import TadakDomain
import Testing
@testable import KeyboardCore

/// 낱말로 찾는 범위와 도구 아이콘의 개수 — 2026-12-21 사장님 결정(개수, 팩이 없을 때만 훑어보기)에
/// 2026-12-29 개정(기본 제공 문구도 단축어와 제목으로 찾는다)과 2026-12-31 개정(헌법만 빼고 내용까지)을 더한 것
/// (PDR `snippet-search-tool.md` '2026-12-21 개정'·'2026-12-29 개정'·'2026-12-31 개정'). 본문은 시험용으로 지어낸 글이다
@Suite("채움글 찾기 — 찾는 범위와 도구 개수")
struct SnippetSearchToolBadgeTests {

    private static let greetings = SnippetSourceComposer.BuiltInGroup(packID: SnippetPack.greetings, entries: [
        SnippetSearcherTests.entry(["사랑인사"], "사랑 인사", "사랑합니다"),
        SnippetSearcherTests.entry(["감사"], "감사 인사", "감사합니다"),
    ])
    private static let anthem = SnippetSourceComposer.BuiltInGroup(packID: SnippetPack.anthem, entries: [
        SnippetSearcherTests.entry(["애국가"], "애국가 1절", "동해 물과 사랑"),
        // 헌법 항목(단축어가 '헌법'으로 시작) — 단축어와 제목만, 내용 '모든 국민은 사랑'은 보지 않는다(2026-12-31)
        SnippetSearcherTests.entry(["헌법 1조"], "헌법 제1조", "모든 국민은 사랑"),
    ])
    private static let user = [SnippetSearcherTests.entry(["내사랑"], "내것", "본문"), SnippetSearcherTests.entry([], "둘째", "나의 사랑 노래")]

    /// 내 채움글 + 가져온 팩(노래) + 기본 제공 둘
    private static let full = SnippetSearcherTests.catalog(user: user, builtIn: [greetings, anthem])
    /// 기본 제공만 켜 둔 사람
    private static let builtInOnly = SnippetSearcherTests.catalog(order: [], packs: [:], builtIn: [greetings, anthem])
    /// 팩은 없고 내 채움글만
    private static let userOnly = SnippetSearcherTests.catalog(order: [.userSnippets], user: user, packs: [:], builtIn: [greetings])

    private static func tap(
        catalog: SnippetSearchCatalog? = full, tail: String, truncated: Bool = false, selected: Bool = false, held: Bool = false,
        enabled: Bool = true, secure: Bool = false
    ) -> SnippetSearchToolAction {
        SnippetSearchGate.toolTap(panel: nil, isSecureTextEntry: secure, isSnippetsEnabled: enabled, catalog: catalog, tail: tail,
                                  tailIsTruncated: truncated, hasSelectedText: selected, isHeldAfterInsertion: held)
    }

    private static func content(_ action: SnippetSearchToolAction) -> SnippetSearchPanel.Content? {
        guard case .open(let panel) = action else { return nil }
        return panel.content
    }

    private static func badge(
        catalog: SnippetSearchCatalog? = full, tail: String, truncated: Bool = false, selected: Bool = false, held: Bool = false,
        enabled: Bool = true, secure: Bool = false, inRow: Bool = true
    ) -> Int? {
        SnippetSearchToolBadge.count(isToolInRow: inRow, isSecureTextEntry: secure, isSnippetsEnabled: enabled, hasSelectedText: selected,
                                     isHeldAfterInsertion: held, catalog: catalog, tail: SnippetSearchTail(text: tail, isTruncated: truncated))
    }

    private static func builtInSections(_ catalog: SnippetSearchCatalog) -> Set<Int> {
        Set(catalog.sections.indices.filter { if case .builtIn = catalog.sections[$0].origin { true } else { false } })
    }

    // MARK: 찾는 범위

    @Test("기본 제공 문구는 헌법만 빼고 내용까지 걸린다 — 헌법은 단축어와 제목만, 목록과 마지막 낱말 모두(2026-12-31)")
    func builtInsByBodyExceptConstitution() throws {
        let catalog = Self.full
        #expect(catalog.sections.map(\.origin) == [.user, .pack(name: "노래"), .builtIn(id: SnippetPack.greetings), .builtIn(id: SnippetPack.anthem)])
        let builtIns = Self.builtInSections(catalog)
        #expect(builtIns == [2, 3])
        for tail in ["사랑", "사랑.", "나의 사랑", "감사", "애국가", "동해 물과 사랑", "감사합니다", "1", "모든 국민", "헌법"] {
            guard case .results(let result) = Self.content(Self.tap(tail: tail)) else {
                #expect(Self.content(Self.tap(tail: tail)) == .notFound(query: SnippetSearchQuery.windows(inTail: tail, isTruncated: false).last?.text ?? ""))
                continue
            }
            for hits in [result.hits] + (result.lastWord.map { [$0] } ?? []) {
                let scanner = SnippetTextScanner(query: hits.query.text)
                for id in hits.bodies where builtIns.contains(id.section) {
                    let item = try #require(catalog.item(id))
                    #expect(!item.triggers.contains { $0.hasPrefix("헌법") }, "\(tail) — 헌법은 내용으로 안 걸린다")
                    #expect(scanner.firstWordStart(in: item.body, rule: hits.bodyRule) != nil, "\(tail)")
                }
                for id in hits.titles where builtIns.contains(id.section) {
                    let item = try #require(catalog.item(id))
                    #expect(item.triggers.contains { scanner.compactMatch(in: $0) != nil } || scanner.compactMatch(in: item.ownTitle) != nil, "\(tail)")
                }
            }
        }
        guard case .results(let love) = Self.content(Self.tap(tail: "사랑")) else { throw Unexpected() }
        #expect(love.hits.count == 7, "내 채움글 둘 + 노래 셋 + 제목 '사랑 인사' + 애국가 내용 — 헌법 내용의 '사랑'은 세지 않는다")
        // 첫머리 층: 노래 '사랑의 빛' → 인사 '사랑인사'(기본 제공이 층 안 마지막), 가운데 층: '내사랑' → '큰 사랑 노래'
        #expect(love.hits.titles == [SnippetSearchItemID(section: 1, item: 2), SnippetSearchItemID(section: 2, item: 0),
                                     SnippetSearchItemID(section: 0, item: 0), SnippetSearchItemID(section: 1, item: 0)])
        guard case .results(let thanks) = Self.content(Self.tap(tail: "감사")) else { throw Unexpected() }
        #expect(thanks.hits.titles == [SnippetSearchItemID(section: 2, item: 1)])
        #expect(love.hits.bodies.last == SnippetSearchItemID(section: 3, item: 0), "애국가 내용은 내용 층 끝(기본 제공이 층 안 마지막)")
        guard case .results(let thanksBody) = Self.content(Self.tap(tail: "감사합니다")) else { throw Unexpected() }
        #expect(thanksBody.hits.bodies == [SnippetSearchItemID(section: 2, item: 1)], "인사 내용에만 있는 말")
        guard case .results(let east) = Self.content(Self.tap(tail: "동해")) else { throw Unexpected() }
        #expect(east.hits.bodies == [SnippetSearchItemID(section: 3, item: 0)], "애국가 내용에만 있는 말")
        #expect(Self.content(Self.tap(tail: "모든 국민")) == .notFound(query: "국민"), "헌법 내용에만 있는 말")
        guard case .results(let one) = Self.content(Self.tap(tail: "1")) else { throw Unexpected() }
        #expect(one.hits.titles == [SnippetSearchItemID(section: 3, item: 0), SnippetSearchItemID(section: 3, item: 1)],
                "'애국가 1절', '헌법 1조' — 통째로 같은 번호")
    }

    @Test("훑어보기는 그대로 — 기본 제공 묶음도 칩으로 나온다")
    func browseKeepsBuiltIns() throws {
        for action in [Self.tap(tail: ""), Self.tap(tail: "사랑", selected: true), Self.tap(tail: "사랑", held: true)] {
            guard case .open(let panel) = action, panel.content == .browse else { throw Unexpected() }
            #expect(panel.filters.map(\.chipLabel) == ["내 채움글(2)", "노래(3)", "인사와 상용구(2)", "국가 상징문(2)"])
            #expect(panel.selecting(.section(2)).rows.count == 2)
        }
    }

    @Test("기본 제공만 켜 둬도 찾는다(헌법만 빼고 내용까지) — 안 걸리면 훑어보기, 가져온 팩이나 내 채움글이 있는데 안 걸리면 '찾은 채움글이 없어요'")
    func builtInOnlySearchesThenBrowses() throws {
        #expect(!Self.builtInOnly.hasImportedOrOwnSnippets && !Self.builtInOnly.isEmpty)
        guard case .results(let love) = Self.content(Self.tap(catalog: Self.builtInOnly, tail: "사랑")) else { throw Unexpected() }
        #expect(love.hits.titles == [SnippetSearchItemID(section: 0, item: 0)], "제목 '사랑 인사'")
        #expect(love.hits.bodies == [SnippetSearchItemID(section: 1, item: 0)], "애국가 내용 — 헌법 내용은 아니다")
        guard case .results = Self.content(Self.tap(catalog: Self.builtInOnly, tail: "동해")) else { throw Unexpected() }
        #expect(Self.content(Self.tap(catalog: Self.builtInOnly, tail: "모든 국민")) == .browse, "헌법 내용에만 있는 말")
        #expect(Self.content(Self.tap(catalog: Self.builtInOnly, tail: "컴퓨터")) == .browse)
        #expect(Self.content(Self.tap(catalog: Self.full, tail: "컴퓨터")) == .notFound(query: "컴퓨터"))
        // '넣을 글 없음'은 기본 제공까지 센 재료 — 그대로
        #expect(Self.content(Self.tap(catalog: SnippetSearchCatalog(), tail: "사랑")) == .empty)
        #expect(Self.content(Self.tap(catalog: Self.builtInOnly, tail: "사랑", enabled: false)) == .featureOff)
    }

    @Test("팩 없이 내 채움글만 있어도 내 채움글에서 찾는다")
    func userOnlySearches() throws {
        #expect(Self.userOnly.hasImportedOrOwnSnippets)
        guard case .results(let result) = Self.content(Self.tap(catalog: Self.userOnly, tail: "사랑")) else { throw Unexpected() }
        // 첫머리 '사랑인사'(기본 제공)가 가운데 '내사랑'(내 채움글)보다 앞 — 층이 먼저, 층 안에서 묶음 차례
        #expect(result.hits.titles == [SnippetSearchItemID(section: 1, item: 0), SnippetSearchItemID(section: 0, item: 0)])
        #expect(result.hits.bodies == [SnippetSearchItemID(section: 0, item: 1)])
        #expect(Self.content(Self.tap(catalog: Self.userOnly, tail: "컴퓨터")) == .notFound(query: "컴퓨터"))
    }

    @Test("옛 조립 경로(id 없는 기본 제공)도 기본 제공과 같다 — 제목과 내용으로 걸리고, 헌법은 내용을 안 본다")
    func legacyBuiltInLikeBuiltIn() throws {
        let legacy = SnippetSourceComposer.compose(order: [], userEntries: [], packs: [:], builtIn: [
            SnippetSearcherTests.entry(["가"], "사랑", "은혜"), SnippetSearcherTests.entry(["헌법 1조"], "헌법 제1조", "은혜 조문"),
        ]).searchCatalog
        #expect(!legacy.hasImportedOrOwnSnippets)
        guard case .results(let result) = Self.content(Self.tap(catalog: legacy, tail: "사랑")) else { throw Unexpected() }
        #expect(result.hits.titles == [SnippetSearchItemID(section: 0, item: 0)])
        guard case .results(let grace) = Self.content(Self.tap(catalog: legacy, tail: "은혜")) else { throw Unexpected() }
        #expect(grace.hits.bodies == [SnippetSearchItemID(section: 0, item: 0)], "헌법의 '은혜 조문'은 안 걸린다")
        #expect(Self.content(Self.tap(catalog: legacy, tail: "조문")) == .browse)
    }

    @Test("실제 기본 제공 팩만 켜 두면 '사랑'은 내용으로 셋(헌법 없음), '새해인사'는 목록, 헌법 내용에만 있는 말은 훑어보기")
    func bundledOnly() throws {
        let catalog = try SnippetSearcherTests.bundledCatalog()
        guard case .results(let love) = Self.content(Self.tap(catalog: catalog, tail: "사랑")) else { throw Unexpected() }
        #expect(love.hits.titles.isEmpty && love.hits.bodies.count == 3)
        #expect(Self.badge(catalog: catalog, tail: "사랑") == 3)
        #expect(Self.content(Self.tap(catalog: catalog, tail: "민주공화국")) == .browse)
        #expect(Self.badge(catalog: catalog, tail: "민주공화국") == nil)
        guard case .results(let result) = Self.content(Self.tap(catalog: catalog, tail: "새해인사")) else { throw Unexpected() }
        #expect(Self.badge(catalog: catalog, tail: "새해인사") == result.hits.count && result.hits.count == 1)
    }

    // MARK: 도구 개수

    @Test("개수 = 지금 누르면 목록 판 '전체' 칩의 수 — 기본 제공만 켜 둔 재료도", arguments: [
        "사랑", "사랑.", "사랑ㅎ", "나의 사랑", "나 같은 사랑", "노래", "405", "40", "빛", "첫", "내사랑ㅎ", "(사랑",
        "감사", "애국가", "1", "동해", "감사 인사", "사랑인사", "감사합니다", "동해 물과", "모든 국민", "헌법", "헌법 1",
    ])
    func badgeEqualsListCount(tail: String) throws {
        for catalog in [Self.full, Self.userOnly, Self.builtInOnly] {
            for truncated in [false, true] {
                let badge = Self.badge(catalog: catalog, tail: tail, truncated: truncated)
                let action = Self.tap(catalog: catalog, tail: tail, truncated: truncated)
                guard case .open(let panel) = action, case .results = panel.content else {
                    #expect(badge == nil, "\(tail)")
                    continue
                }
                let all = try #require(panel.filters.first { $0.scope == .all })
                #expect(badge == all.count, "\(tail)")
                #expect(badge == panel.rows.count)
            }
        }
    }

    // MARK: 띄어쓰기 뒤 (2026-12-22 사장님 결정)

    /// 「'사람 ' 이렇게 띄어쓰기가 들어가 있는경우 채움글 찾기가 되는데 성경 단어 찾기 처럼 안되게 하자」 —
    /// 찾을 말 끝과 커서 사이에 띄어쓰기가 있으면 낱말이 없는 것: 개수 없음, 누르면 훑어보기(지우는 글 없이 넣는다)
    @Test("★ 띄어쓰기 뒤에는 개수가 없고 누르면 훑어보기 — 다음 낱말의 첫 자음·점을 친 순간도",
          arguments: ["사랑 ", "사랑   ", "사랑. ", "사랑 ㅇ", "사랑 ㆍ", "사랑 .", "나 같은 사랑 ", "나의 사랑 ㅇ"])
    func noSearchAfterSpace(tail: String) throws {
        for catalog in [Self.full, Self.userOnly] {
            for truncated in [false, true] {
                #expect(Self.badge(catalog: catalog, tail: tail, truncated: truncated) == nil, "\(tail)")
                let panel = try #require({ if case .open(let panel) = Self.tap(catalog: catalog, tail: tail, truncated: truncated) { panel } else { nil } }())
                #expect(panel.content == .browse, "\(tail)")
                guard case .insert = SnippetSearchGate.rowTap(try #require(panel.rows.first), panel: panel, tail: tail,
                                                              hasSelectedText: false, isHeldAfterInsertion: false) else { throw Unexpected() }
            }
        }
    }

    @Test("띄어쓰기 없이 붙은 글자·띄어쓰기 뒤 새 낱말은 그대로 찾는다 — 개수 = 판 '전체' 수, 지울 글에 띄어쓰기 없음",
          arguments: ["사랑", "사랑ㅎ", "사랑.", "(사랑", "나의 사랑", "노래 사랑"])
    func searchWithoutTrailingSpace(tail: String) throws {
        guard case .results(let result) = Self.content(Self.tap(tail: tail)) else { throw Unexpected() }
        #expect(Self.badge(tail: tail) == result.hits.count && result.hits.count > 0, "\(tail)")
        #expect(tail.hasSuffix(result.hits.query.deletion))
        #expect(result.hits.query.text.hasSuffix("사랑"))
    }

    @Test("★ 천지인 조합 중 첫 띄어쓰기는 조합만 끝낸다 — 꼬리가 '사랑'이라 찾는다. 둘째 띄어쓰기부터는 찾지 않는다")
    @MainActor
    func cheonjiinFirstSpaceStillSearches() throws {
        final class Clock: @unchecked Sendable { var now: TimeInterval = 0 }
        let clock = Clock()
        let output = RecordingOutput()
        let controller = InputController(output: output, hangulSource: CheonjiinSource(timeout: 0.8), clock: { clock.now })
        for key in ["ㅅ", "ㅣ", "ㆍ", "ㄴ", "ㄴ", "ㅣ", "ㆍ", "ㅇ"] {   // 사랑(랑 조합 중)
            clock.now += 0.1
            controller.handle(.character(key))
        }
        clock.now += 0.1
        controller.handle(.space)   // 조합만 끝내고 공백 없음
        #expect(output.text == "사랑" && controller.textTail == "사랑")
        #expect(Self.badge(Self.full, controller: controller) == 7)   // 2026-12-29부터 제목 '사랑 인사', 2026-12-31부터 애국가 내용도 센다
        guard case .results(let result) = Self.tapContent(Self.full, controller: controller) else { throw Unexpected() }
        #expect(result.hits.query.deletion == "사랑")

        clock.now += 0.1
        controller.handle(.space)
        #expect(output.text == "사랑 ")
        #expect(Self.badge(Self.full, controller: controller) == nil)
        #expect(Self.tapContent(Self.full, controller: controller) == .browse)
    }

    @Test("무작위 꼬리 2,000번 — 개수가 있으면 늘 목록 판이고 그 '전체' 수와 같다(기본 제공만 켜 둔 재료 포함)")
    func badgeEqualsListCountRandom() {
        var generator = SystemRandomNumberGenerator()
        let pieces = ["사랑", "나", "의", " ", "노래", "빛", "405", "ㅎ", ".", "감사", "애국가", "내사랑", "본문", "\n", "첫", "1", "인사", "동해",
                      "모든", "국민", "헌법"]
        for _ in 0..<2_000 {
            let tail = (0..<Int.random(in: 0...6, using: &generator)).map { _ in pieces.randomElement(using: &generator)! }.joined()
            let truncated = Bool.random(using: &generator)
            let catalog = [Self.full, Self.userOnly, Self.builtInOnly].randomElement(using: &generator)!
            let badge = Self.badge(catalog: catalog, tail: tail, truncated: truncated)
            if case .open(let panel) = Self.tap(catalog: catalog, tail: tail, truncated: truncated), case .results(let result) = panel.content {
                #expect(badge == result.hits.count)
            } else {
                #expect(badge == nil)
            }
        }
    }

    @Test("개수 없는 때 — 낱말 없음, 0개, 선택 영역, 방금 넣음, 채움글 꺼짐, 비밀번호 칸, 넣을 글 없음, 도구 줄에 없음")
    func noBadge() {
        #expect(Self.badge(tail: "사랑") == 7)
        #expect(Self.badge(tail: "") == nil, "낱말 없음")
        #expect(Self.badge(tail: "ㅋㅋ !!") == nil, "낱말 없음")
        #expect(Self.badge(tail: "컴퓨터") == nil, "0개")
        #expect(Self.badge(tail: "감사합니다") == 1, "기본 제공 내용도 센다(2026-12-31)")
        #expect(Self.badge(tail: "모든 국민") == nil, "헌법 내용에만 있는 말은 0개")
        #expect(Self.badge(tail: "감사") == 1, "기본 제공 단축어는 센다(2026-12-29)")
        #expect(Self.badge(tail: "사랑", selected: true) == nil, "선택 영역")
        #expect(Self.badge(tail: "사랑", held: true) == nil, "방금 채움글을 넣음")
        #expect(Self.badge(catalog: nil, tail: "사랑", enabled: false) == nil, "채움글 꺼짐")
        #expect(Self.badge(tail: "사랑", enabled: false) == nil, "채움글 꺼짐")
        #expect(Self.badge(tail: "사랑", secure: true) == nil, "비밀번호 칸")
        #expect(Self.badge(catalog: Self.builtInOnly, tail: "사랑") == 2, "기본 제공만 켜 둬도 센다 — 제목 '사랑 인사' + 애국가 내용")
        #expect(Self.badge(catalog: Self.builtInOnly, tail: "동해") == 1, "기본 제공만 — 애국가 내용(2026-12-31)")
        #expect(Self.badge(catalog: Self.builtInOnly, tail: "모든 국민") == nil, "기본 제공만 — 헌법 내용에만 있는 말은 0개")
        #expect(Self.badge(catalog: SnippetSearchCatalog(), tail: "사랑") == nil, "넣을 글 없음")
        #expect(Self.badge(tail: "사랑", inRow: false) == nil, "도구가 툴바에 없거나 도구 줄이 안 보임")
    }

    @Test("셀 수 있나 — 조건 하나라도 거짓이면 세지 않는다")
    func allowsCount() {
        #expect(SnippetSearchToolBadge.allowsCount(isToolInRow: true, isSecureTextEntry: false, isSnippetsEnabled: true,
                                                   hasSelectedText: false, isHeldAfterInsertion: false))
        for flip in 0..<5 {
            #expect(!SnippetSearchToolBadge.allowsCount(
                isToolInRow: flip != 0, isSecureTextEntry: flip == 1, isSnippetsEnabled: flip != 2,
                hasSelectedText: flip == 3, isHeldAfterInsertion: flip == 4))
        }
    }

    @Test("99 초과는 99+, 낭독은 '99개 이상' — 이모지 도구 배지와 같은 규칙")
    func labels() {
        #expect(SnippetSearchToolBadge.label(count: 1) == "1")
        #expect(SnippetSearchToolBadge.label(count: 99) == "99")
        #expect(SnippetSearchToolBadge.label(count: 100) == "99+")
        #expect(SnippetSearchToolBadge.label(count: 811) == "99+")
        #expect(SnippetSearchToolBadge.label(count: 100) == EmojiToolBadge.label(count: 100))
        #expect(SnippetSearchToolBadge.accessibilityLabel(count: 12) == "채움글 찾기, 12개, 목록 열기")
        #expect(SnippetSearchToolBadge.accessibilityLabel(count: 357) == "채움글 찾기, 99개 이상, 목록 열기")
        #expect(SnippetSearchToolBadge.accessibilityLabel(count: 12, isPanelOpen: true) == "채움글 찾기, 12개, 목록 닫기")
        #expect(EmojiToolBadge.accessibilityLabel(count: 115) == "이모지, 추천 99개 이상, 추천 탭 열기")
    }

    @Test("낭독 문구에 금지 문자가 없다")
    func noForbiddenCharacters() {
        let forbidden: Set<Character> = ["「", "」", "『", "』", "“", "”", "‘", "’", "·", "・", "—", "–", "…", "•", "※", "×", "▶", "◀", "〜", "～"]
        for text in [SnippetSearchToolBadge.accessibilityLabel(count: 1), SnippetSearchToolBadge.accessibilityLabel(count: 500, isPanelOpen: true)] {
            #expect(!text.contains { forbidden.contains($0) }, "\(text)")
        }
    }

    // MARK: 예약

    @Test("개수는 예약으로 센다 — 예약만으로는 찾지 않고, 꼬리 잘림이 바뀌면 다시 센다")
    @MainActor
    func scheduledCount() async {
        let catalog = Self.full
        let calls = Counter()
        var changes = 0
        let scheduler = TailSearchScheduler<SnippetSearchTail, Int>(
            sleep: { _ in try? await Task.sleep(for: .seconds(3_600)) },
            search: { tail in calls.increment(); return SnippetSearchToolBadge.count(for: tail, in: catalog) },
            isStillValid: { _ in true },
            onResultChanged: { changes += 1 })
        let tail = SnippetSearchTail(text: "나의 사랑", isTruncated: false)
        scheduler.schedule(tail: tail)
        #expect(calls.value == 0 && scheduler.result == nil)
        await scheduler.fire(tail: tail)
        #expect(scheduler.result == Self.badge(tail: "나의 사랑") && calls.value == 1 && changes == 1)
        scheduler.schedule(tail: tail)
        #expect(scheduler.result != nil, "같은 꼬리는 다시 세지 않는다")
        let truncated = SnippetSearchTail(text: "나의 사랑", isTruncated: true)
        scheduler.schedule(tail: truncated)
        #expect(scheduler.result == nil, "잘림만 바뀌어도 옛 값은 버린다")
        await scheduler.fire(tail: truncated)
        #expect(scheduler.result == Self.badge(tail: "나의 사랑", truncated: true) && calls.value == 2)
        scheduler.cancel()
        #expect(scheduler.result == nil && scheduler.searchedTail == nil)
    }

    // MARK: 세는 꼬리 = 누를 때 찾는 꼬리 (검증 뒤 고침, 2026-12-21)

    @MainActor
    private static func tapContent(_ catalog: SnippetSearchCatalog, controller: InputController) -> SnippetSearchPanel.Content? {
        content(tap(catalog: catalog, tail: controller.textTail, truncated: controller.textTailIsTruncated))
    }

    /// 아이콘이 세는 꼬리로 센 수 — 조립 지점이 예약에 넘기는 것과 같은 길(`SnippetSearchToolBadge.tail(of:)`)
    @MainActor
    private static func badge(_ catalog: SnippetSearchCatalog, controller: InputController) -> Int? {
        SnippetSearchToolBadge.count(for: SnippetSearchToolBadge.tail(of: controller), in: catalog)
    }

    @Test("★ 48자 경계에서 조합 중이어도 개수 = 누른 판의 '전체' 수 — 세는 꼬리는 확정했다면 될 꼬리다")
    @MainActor
    func commitBoundaryAgrees() throws {
        // 검증자 시험 `commitBoundaryDivergence`(docs/v1.6.0/release/verify-snippet-search-badge-tests)를 옮겨 기대값을 '같다'로 둔다
        let catalog = SnippetSearcherTests.catalog(
            order: [.userSnippets],
            user: [SnippetSearcherTests.entry([], "가나 사랑", "첫째"), SnippetSearcherTests.entry(["사랑해"], "둘째", "본문")],
            packs: [:])
        let output = RecordingOutput()
        let controller = InputController(output: output)
        controller.insertProvidedText("가나" + String(repeating: " ", count: 45) + "사")   // 꼬리 48자, 잘림 아님
        controller.syncWithDocument(documentTail: output.text)
        for key in "fkd" { controller.handle(.character(String(key))) }                 // '랑' 조합 중 — 꼬리 49자
        #expect(!controller.textTailIsTruncated)
        let tail = SnippetSearchToolBadge.tail(of: controller)
        #expect(tail.isTruncated, "확정하면 앞이 잘린다 — 세는 꼬리도 잘린 꼬리")
        let badge = Self.badge(catalog, controller: controller)

        controller.commitComposition()   // 도구 누름이 하는 것
        #expect(tail == SnippetSearchTail(text: controller.textTail, isTruncated: controller.textTailIsTruncated))
        guard case .results(let result) = Self.tapContent(catalog, controller: controller) else { throw Unexpected() }
        #expect(badge == result.hits.count)
        #expect(badge == 2)
    }

    @Test("평소 입력(조합 중, 48자 안) — 개수 = 누른 판의 '전체' 수")
    @MainActor
    func commitUsuallyAgrees() throws {
        let catalog = SnippetSearcherTests.catalog(order: [.userSnippets], user: [SnippetSearcherTests.entry(["사랑해"], "둘째", "본문")], packs: [:])
        let controller = InputController(output: RecordingOutput())
        for key in "tkfkdgo" { controller.handle(.character(String(key))) }   // 사랑해(해 조합 중)
        let badge = Self.badge(catalog, controller: controller)
        controller.commitComposition()
        guard case .results(let result) = Self.tapContent(catalog, controller: controller) else { throw Unexpected() }
        #expect(badge == result.hits.count)
    }

    @Test("★ 세는 꼬리는 확정한 뒤 꼬리와 늘 같다 — 무작위 키 3,000번(두벌식·천지인, 긴 줄 포함). 세는 것만으로는 상태가 바뀌지 않는다")
    @MainActor
    func tailMatchesCommitRandom() {
        var generator = SystemRandomNumberGenerator()
        let dubeolsik: [KeyEvent] = "rkskdtkfkdgo".map { .character(String($0)) } + [.space, .backspace]
        let cheonjiin: [KeyEvent] = ["ㄱ", "ㄴ", "ㅇ", "ㆍ", "ㅣ", "ㅡ"].map { .character($0) } + [.space, .backspace]
        for round in 0..<3_000 {
            let output = RecordingOutput()
            let isCheonjiin = round % 2 == 1   // 천지인은 미확정 점(pendingText)도 꼬리에 든다
            let controller = InputController(output: output, hangulSource: isCheonjiin ? CheonjiinSource(timeout: 0.8) : DubeolsikSource())
            let keys = isCheonjiin ? cheonjiin : dubeolsik
            if Bool.random(using: &generator) {
                controller.insertProvidedText(String(repeating: "가 ", count: Int.random(in: 20...26, using: &generator)))
                controller.syncWithDocument(documentTail: output.text)
            }
            for _ in 0..<Int.random(in: 0...12, using: &generator) { controller.handle(keys.randomElement(using: &generator)!) }
            let before = (controller.textTail, controller.textTailIsTruncated, controller.isComposing)
            let tail = SnippetSearchToolBadge.tail(of: controller)
            #expect(before == (controller.textTail, controller.textTailIsTruncated, controller.isComposing), "세기만으로 바뀌면 안 된다")
            controller.commitComposition()
            #expect(tail == SnippetSearchTail(text: controller.textTail, isTruncated: controller.textTailIsTruncated))
        }
    }

    @Test("★ 커서 도구 직후(꼬리 모름)는 개수 없음 — 누르면 훑어보기다. 꼬리가 다시 서면 개수 = 판 '전체' 수")
    @MainActor
    func cursorMoveDropsCount() throws {
        let output = RecordingOutput()
        let controller = InputController(output: output)
        for key in "tkfkd" { controller.handle(.character(String(key))) }   // 사랑
        #expect(Self.badge(Self.full, controller: controller) == 7)   // 2026-12-29부터 제목 '사랑 인사', 2026-12-31부터 애국가 내용도 센다
        controller.syncWithDocument()   // 커서 도구가 하는 것 — 조합·꼬리를 버리고 호스트의 다음 알림을 기다린다
        #expect(Self.badge(Self.full, controller: controller) == nil)
        #expect(Self.tapContent(Self.full, controller: controller) == .browse)
        controller.syncWithDocument(documentTail: "나의 사랑")   // 호스트가 새 커서 앞 글을 알려 줌
        let badge = Self.badge(Self.full, controller: controller)
        controller.commitComposition()
        guard case .results(let result) = Self.tapContent(Self.full, controller: controller) else { throw Unexpected() }
        #expect(badge == result.hits.count && badge != nil)
    }

    private struct Unexpected: Error {}

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var value: Int { lock.withLock { count } }
        func increment() { lock.withLock { count += 1 } }
    }
}
