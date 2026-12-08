import HangulEngine
import Testing
import TadakDomain
@testable import KeyboardCore

/// 나랏글 배열 고정(설계 `docs/v1.5.0/design-reviews/naratgeul.md` 1-4절 · 3-1절 · 4절 3단계 — 진입점 없음).
///
/// `ㄱ ㄴ ㅏㅓ ⌫` / `ㄹ ㅁ ㅗㅜ ␣` / `ㅅ ㅇ ㅣ [,½ ⏎½]` / `[획추가] ㅡ [쌍자음] [123½ 🌐¼ ABC¼]` — 행 폭 합 4.0, 글자 키 12.
/// 기본 배열은 지구본 ¼ 자리를 갖지만 화면에는 언제나 빠진다(지구본 제거·한영 합치기 둘 다 `[획추가][ㅡ][쌍자음][123½][한영½]`).
/// 진입점(`HangulLayout.naratgeul`·`layout(for:)`)은 5단계라 여기서는 상수를 직접 본다.
@MainActor
@Suite("나랏글 배열")
struct NaratgeulLayoutTests {

    private let layout = LayoutDefinition.naratgeul
    private var keys: [LayoutDefinition.Key] { layout.rows.flatMap { $0 } }

    private func key(_ id: String) throws -> LayoutDefinition.Key {
        try #require(keys.first { $0.id == id }, "키 \(id)가 없다")
    }

    private func widthSum(_ row: [LayoutDefinition.Key]) -> Double {
        row.reduce(0) { $0 + $1.width }
    }

    /// 행 안에서 키가 시작하는 단위 자리(왼쪽부터 누적 폭)
    private func starts(_ row: [LayoutDefinition.Key]) -> [Double] {
        var offset = 0.0
        return row.map { key in
            defer { offset += key.width }
            return offset
        }
    }

    @Test("4행 4열 — 행마다 키 id·라벨·폭이 설계 배열과 같고 행 폭 합은 모두 4.0")
    func structure() {
        let rows = layout.rows
        #expect(rows.count == 4)
        #expect(rows.map { $0.map(\.id) } == [
            ["ng-ㄱ", "ng-ㄴ", "ng-ㅏㅓ", "backspace"],
            ["ng-ㄹ", "ng-ㅁ", "ng-ㅗㅜ", "space"],
            ["ng-ㅅ", "ng-ㅇ", "ng-ㅣ", "ng-comma", "return"],
            ["ng-획", "ng-ㅡ", "ng-쌍", "symbols", "globe", "language"],
        ])
        #expect(rows.map { $0.map(\.label) } == [
            ["ㄱ", "ㄴ", "ㅏㅓ", "⌫"],
            ["ㄹ", "ㅁ", "ㅗㅜ", " "],
            ["ㅅ", "ㅇ", "ㅣ", ",", "⏎"],
            ["획추가", "ㅡ", "쌍자음", "123", "🌐", "ABC"],
        ])
        #expect(rows.map { $0.map(\.width) } == [
            [1, 1, 1, 1],
            [1, 1, 1, 1],
            [1, 1, 1, 0.5, 0.5],
            [1, 1, 1, 0.5, 0.25, 0.25],
        ])
        for row in rows {
            #expect(widthSum(row) == 4.0, "행 폭 합 4.0 — \(row.map(\.id))")
        }
        #expect(layout.referenceUnits == 4)
        #expect(Set(keys.map(\.id)).count == keys.count, "키 id가 겹치지 않는다(뷰의 ForEach 식별자)")
    }

    @Test("열 정렬을 켠다 — 반폭 키가 있는 행도 1~4열 시작 자리가 위 행과 같다")
    func columnsAlign() {
        #expect(layout.alignsColumns)
        for row in layout.rows {
            #expect(Set([0.0, 1, 2, 3]).isSubset(of: Set(starts(row))), "\(row.map(\.id)) 열 시작 \(starts(row))")
        }
        // 반폭 경계(3.5)도 3행 쉼표·⏎와 4행 123·지구본이 같은 자리
        #expect(starts(layout.rows[2])[4] == 3.5 && starts(layout.rows[3])[4] == 3.5)
    }

    @Test("면 — 자모·두 글자 모음·쉼표·스페이스는 문자 면, ⌫·⏎·기호·지구본·한영·획추가·쌍자음은 기능 면")
    func faces() {
        let functionIDs = Set(keys.filter(\.isFunctionKey).map(\.id))
        #expect(functionIDs == ["backspace", "return", "symbols", "globe", "language", "ng-획", "ng-쌍"])
        // 획추가·쌍자음은 기능 면이면서 글자 이벤트를 내는 첫 키다(미리보기 규칙이 이것을 본다)
        let functionCharacters = keys.filter { key in
            guard key.isFunctionKey, case .character = key.event else { return false }
            return true
        }
        #expect(functionCharacters.map(\.id) == ["ng-획", "ng-쌍"])
    }

    @Test("라벨 크기 — 자모·두 글자 모음·쉼표 28pt, 획추가·쌍자음·123 15pt, 한영 12pt, 나머지는 UI 기본")
    func labelSizes() throws {
        for key in keys {
            let expected: Double? = switch key.id {
            case "ng-획", "ng-쌍", "symbols": 15
            case "language": 12
            case "backspace", "return", "space", "globe": nil
            default: 28
            }
            #expect(key.labelSize == expected, "\(key.id) 라벨 \(String(describing: key.labelSize))")
        }
        #expect(try key("space").symbol == "space", "1폭 스페이스는 아이콘")
        #expect(try key("backspace").symbol == "delete.left")
        #expect(try key("return").symbol == "return")
    }

    @Test("글자 키 12개 — id 꼬리가 그대로 소스 키 이름이고 소스의 글자 키 목록과 같다")
    func letterKeysMatchSource() throws {
        let letters = keys.filter { $0.id.hasPrefix("ng-") && $0.id != LayoutDefinition.naratgeulCommaID }
        #expect(letters.count == 12)
        for key in letters {
            #expect(key.event == .character(String(key.id.dropFirst("ng-".count))), "\(key.id)")
        }
        #expect(Set(letters.map { String($0.id.dropFirst("ng-".count)) }) == Set(NaratgeulSource.letterKeys))
        #expect(LayoutDefinition.naratgeulAEOID == "ng-" + NaratgeulSource.keyAEO)
        #expect(LayoutDefinition.naratgeulOUID == "ng-" + NaratgeulSource.keyOU)
        #expect(try key("ng-획").event == .character(NaratgeulSource.keyStroke))
        #expect(try key("ng-쌍").event == .character(NaratgeulSource.keyDouble))
    }

    @Test("쉼표 키는 punct가 아니다 — 쉼표 한 글자만 내고, 입력란 종류·길게 누르기·힌트가 없다")
    func commaKeyIsFixed() throws {
        let comma = try key(LayoutDefinition.naratgeulCommaID)
        #expect(comma.event == .character(","))
        #expect(comma.alternate == nil && comma.alternateHint == nil)
        #expect(!keys.contains { $0.id == "punct" })
        #expect(!keys.contains { $0.alternate != nil }, "나랏글에는 길게 누르기 대체 입력이 없다")
        for spec in [PunctuationKeySpec.email, .url, .twitter] {
            #expect(layout.replacingPunctuation(spec) == layout, "입력란 종류 \(spec)로 바뀌지 않는다")
        }
        #expect(!keys.contains { $0.opensInputModeList }, "기본 배열에서는 어느 키도 키보드 목록을 열지 않는다")
    }

    /// 배열 키 → 소스 → 문서. 키의 이벤트를 그대로 컨트롤러에 넣는다(조립 지점이 하는 일)
    private func typed(_ ids: [String]) throws -> String {
        let document = CursorDocument()
        let controller = InputController(output: document, hangulSource: NaratgeulSource(), clock: { 0 })
        for id in ids { controller.handle(try key(id).event) }
        return document.text
    }

    @Test("배열 키를 누르면 소스 결과가 문서에 들어간다 — 앉 · 쉼표 · 빈 상태 획은 무동작")
    func keysDriveSource() throws {
        #expect(try typed(["ng-ㅇ", "ng-ㅏㅓ", "ng-ㄴ", "ng-ㅅ", "ng-획"]) == "앉")
        #expect(try typed(["ng-ㄱ", "ng-ㅏㅓ", "ng-ㅏㅓ"]) == "거")
        #expect(try typed(["ng-ㅇ", "ng-ㅗㅜ", "ng-ㅣ"]) == "외")
        #expect(try typed(["ng-ㄱ", "ng-쌍", "ng-ㅡ"]) == "끄")
        #expect(try typed(["ng-ㅇ", "ng-ㅣ", "ng-comma"]) == "이,")
        #expect(try typed(["ng-획", "ng-쌍"]) == "", "조합이 없을 때 획·쌍은 글자를 넣지 않는다")
        #expect(try typed(["ng-ㅇ", "ng-ㅣ", "space", "ng-ㄴ", "ng-ㅏㅓ", "backspace"]) == "이 ㄴ")
    }

    @Test("지구본 제거 — 한영이 지구본 자리를 통째로 가져 [획추가][ㅡ][쌍자음][123½][한영½], 위 세 행·열 정렬 그대로")
    func removingGlobe() {
        let globeless = layout.removingGlobe()
        #expect(globeless.rows.last?.map(\.id) == ["ng-획", "ng-ㅡ", "ng-쌍", "symbols", "language"])
        #expect(globeless.rows.last?.map(\.width) == [1, 1, 1, 0.5, 0.5])
        #expect(globeless.rows.allSatisfy { widthSum($0) == 4.0 })
        #expect(globeless.rows.dropLast() == layout.rows.dropLast(), "4행만 바뀐다")
        #expect(globeless.alignsColumns, "변환을 거쳐도 열 정렬이 산다")
        #expect(!globeless.rows.flatMap { $0 }.contains { $0.id == "globe" })
        #expect(!globeless.rows.flatMap { $0 }.contains { $0.opensInputModeList })
    }

    @Test("한영에 합치기 — 지구본 제거와 같은 배열이고 한영 키 하나만 키보드 목록을 연다", arguments: [InputMode.hangul, .english])
    func mergingGlobe(letterMode: InputMode) throws {
        let merged = layout.mergingGlobeIntoLanguageKey(letterMode: letterMode)
        let globeless = layout.removingGlobe()
        #expect(merged.rows.map { $0.map(\.id) } == globeless.rows.map { $0.map(\.id) })
        #expect(merged.rows.map { $0.map(\.width) } == globeless.rows.map { $0.map(\.width) })
        #expect(merged.alignsColumns)
        let opening = merged.rows.flatMap { $0 }.filter(\.opensInputModeList)
        #expect(opening.map(\.id) == ["language"])
        let language = try #require(opening.first)
        #expect(language.event == .toggleLanguage && language.label == "ABC" && language.labelSize == 12)
    }

    @Test("격자 자판 술어 — 천지인과 나랏글, 숫자 줄·길게 누르기 기호 예외가 술어 하나를 따른다")
    func bareGridPredicate() {
        #expect(LayoutDefinition.bareGridLayouts == [.cheonjiin, .naratgeul])
        for hangul in HangulLayout.allCases {
            let base = LayoutDefinition.layout(for: .hangul, hangulLayout: hangul)
            let numbered = LayoutDefinition.layout(for: .hangul, hangulLayout: hangul, numberRow: true)
            let symbols = LayoutDefinition.layout(for: .hangul, hangulLayout: hangul, longPressSymbols: true)
            let isBareGrid = LayoutDefinition.bareGridLayouts.contains(hangul)
            // 문장부호 키는 원래 길게 누르기(`,`)를 갖는다 — 기호가 붙었는지는 대체 입력 수가 늘었는지로 본다
            let alternates = { (layout: LayoutDefinition) in layout.rows.flatMap { $0 }.filter { $0.alternate != nil }.count }
            #expect((numbered.rows.count == base.rows.count + 1) == !isBareGrid, "\(hangul) 숫자 줄")
            #expect((alternates(symbols) > alternates(base)) == !isBareGrid, "\(hangul) 길게 누르기 기호")
        }
    }

    // MARK: 진입점(설계 5단계)

    @Test("진입점 — 자판 고르기가 나랏글 배열을 내고, 화면에 나가는 두 경로(지구본 제거·한영 합치기) 모두 4행이 [획추가][ㅡ][쌍자음][123½][한영½]")
    func entryPointLayout() {
        #expect(LayoutDefinition.layout(for: .hangul, hangulLayout: .naratgeul) == layout)
        for (globe, merge) in [(false, false), (true, true)] {
            let shown = LayoutDefinition.layout(
                for: .hangul, hangulLayout: .naratgeul, numberRow: true, inputModeSwitchKey: globe,
                longPressSymbols: true, mergesGlobeIntoLanguageKey: merge)
            #expect(shown.rows.count == 4, "숫자 줄 없음 — globe \(globe)")
            #expect(shown.rows.last?.map(\.id) == ["ng-획", "ng-ㅡ", "ng-쌍", "symbols", "language"], "globe \(globe)")
            #expect(shown.alignsColumns, "globe \(globe)")
            #expect(shown.rows.flatMap { $0 }.filter { $0.alternate != nil }.isEmpty, "길게 누르기 기호 없음 — globe \(globe)")
        }
    }

    @Test("진입점 — 영어·기호 자판은 다른 한글 자판일 때와 같다")
    func entryPointOtherModesUnchanged() {
        for mode in [InputMode.english, .symbols, .symbolsAlternate, .keypadPad(page: 0), .numberPad(.plain)] {
            #expect(LayoutDefinition.layout(for: mode, hangulLayout: .naratgeul, letterMode: .hangul)
                    == LayoutDefinition.layout(for: mode, hangulLayout: .dubeolsik, letterMode: .hangul), "\(mode)")
        }
    }
}
