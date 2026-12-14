import CryptoKit
import Foundation
import HangulEngine
import Testing
@testable import KeyboardCore

/// **나랏글 삼성 기준표 444행**을 컨트롤러 경로로 돌린다(설계 `docs/v1.5.0/design-reviews/naratgeul.md` 4절 2단계).
///
/// 기준표 `Resources/naratgeul/naratgeul-table.tsv`는 안드로이드 글쇠 저장소 `2b87707`의
/// `core/input/src/test/resources/naratgeul/naratgeul-table.tsv`를 **바이트 그대로** 옮긴 것이다(SHA-256 고정 — 고치지 않는다).
/// 삼성 키보드 나랏글 실측(삼성 키보드 5.6.10.40 · One UI 5.1)과 손추적을 태그로 나눠 적은 표다.
///
/// 행마다 키 사이 간격 5가지(0·0.05·0.3·1·12.5초)로 돌려 모두 기대 문서와 같은지 본다 — 나랏글은 시간 제한이 없다.
/// 메모에 `간격고정=초`가 있는 행은 그 간격 하나로만 돈다(더블스페이스처럼 컨트롤러가 시각을 쓰는 행).
/// 조합 밑줄 범위는 iOS에 없다(조합을 지우고 다시 넣는 방식 — 밑줄 자체가 없다).
///
/// 특수 토큰은 iOS 조립 지점(`KeyboardViewController`)이 실제로 하는 일로 옮긴다:
/// `[커서:N]` = 사용자가 커서를 옮김 → `textDidChange` → 문맥 다시 읽기(sync) · `[붙임:글]` = 키보드가 글을 넣음(`insertProvidedText`) ·
/// `[호스트붙임:글]` = 앱이 문서를 바꿈 → sync · `[나갔다옴]` = 키보드 내림(`viewWillDisappear` — 조합은 건드리지 않는다) + 등장(`viewWillAppear` — sync).
/// **대응하지 못하는 토큰이 있는 행은 건너뛰지 않고 실패로 센다.**
///
/// **iOS 차이 두 행(사장님 결정 2026-11-26 — 「iOS 차이로 기록」).** iOS 글쇠는 키보드를 내렸다 다시 올려도 조합을 이어 간다 — 내림이
/// 조합을 건드리지 않고, 등장 sync의 메아리 규칙(「문서가 우리 조합 글자로 끝나면 조합 유지」)이 조합을 살린다. 두벌식·천지인·단모음도 같다.
/// 삼성·안드로이드 글쇠는 내릴 때 조합을 끝낸다. 그래서 `[나갔다옴]`이 조합 중에 끼는 두 행만 기대 문서가 다르다(`iosDifferences`).
/// 표는 바이트 그대로 두고 iOS 기대값을 여기 적는다. iOS가 내릴 때 조합을 끝내도록 바뀌면 `iosDifferencesStillHold`가 실패한다 — 그때 이 목록을 지운다.
///
/// 무동작 칸 전수 탐색(`reachableIgnoredCells`)은 빈 상태에서 글자 키 12개 + ⌫로 닿는 상태를 전부 훑어 소스가 무동작을 내는 칸
/// (분기 × 키 × 자모)을 찾고, 칸마다 그 칸을 밟는 기준표 행이 있는지 양방향으로 대조한다. 안드로이드 최종 무동작 칸은 78개다.
@MainActor
@Suite("나랏글 삼성 기준표")
struct NaratgeulTableTests {

    /// `shasum -a 256` — 안드로이드 `2b87707`의 기준표와 같은 바이트
    static let tableSHA256 = "662ce9ae35460892af8dac8a37ca4907f1d68782fd6531ed9a1135d3f077cdbc"
    static let intervals: [TimeInterval] = [0, 0.05, 0.3, 1, 12.5]

    static let tagSamsungKeys = "삼성실측-입력열"
    static let tagSamsungResult = "삼성실측-결과"
    static let tagAllowed = "삼성실측-허용차이"
    static let tagAllowedUnmeasured = "허용차이-삼성미측정"
    static let tagHand = "손추적-미대조"
    static let tags = [tagSamsungKeys, tagSamsungResult, tagAllowed, tagAllowedUnmeasured, tagHand]
    /// 설계가 정한 태그별 행 수 — 표를 바이트 그대로 옮겼으므로 이 수가 그대로다
    static let expectedTagCounts = [tagSamsungKeys: 410, tagSamsungResult: 31, tagAllowed: 3]

    /// iOS 차이(사장님 결정 2026-11-26) — 행 id → iOS 기대 문서. 둘 다 조합 중 `[나갔다옴]`이다(위 머리 주석)
    static let iosDifferences: [String: String] = [
        "B17": "앉",   // ㅇ ㅏㅓ ㄴ [나갔다옴] ㅅ 획 — 표 「안ㅈ」(삼성실측-결과)
        "B25": "앉",   // ㅇ ㅏㅓ ㄴ ㅅ [나갔다옴] 획 — 표 「안ㅅ」(삼성실측-입력열, 보류 ㅅ이 획으로 ㅈ이 되어 받침에 붙는다)
    ]

    struct Row: Sendable {
        let id: String
        let keys: [String]
        let expected: String
        let tag: String
        let memo: String

        /// 메모의 `간격고정=0.1` — 이 행은 그 간격 하나로만 돈다
        var fixedInterval: TimeInterval? {
            guard let range = memo.range(of: #"간격고정=[0-9.]+"#, options: .regularExpression) else { return nil }
            return TimeInterval(memo[range].dropFirst("간격고정=".count))
        }
    }

    static func tableData() throws -> Data {
        let url = try #require(Bundle.module.url(forResource: "naratgeul-table", withExtension: "tsv",
                                                 subdirectory: "Resources/naratgeul"), "기준표가 없다")
        return try Data(contentsOf: url)
    }

    static func rows() throws -> [Row] {
        let text = try #require(String(data: try tableData(), encoding: .utf8))
        return text.split(separator: "\n", omittingEmptySubsequences: true)
            .filter { !$0.hasPrefix("#") }
            .map { line in
                let columns = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                return Row(id: columns[0],
                           keys: columns.count > 1 ? columns[1].split(separator: " ").map(String.init) : [],
                           expected: columns.count > 2 ? columns[2].replacingOccurrences(of: "\\n", with: "\n") : "",
                           tag: columns.count > 3 ? columns[3] : "",
                           memo: columns.count > 4 ? columns[4] : "")
            }
    }

    /// 대응하지 못한 토큰 — 행을 실패로 센다
    struct UnmappedToken: Error {
        let token: String
    }

    /// 한 행을 한 간격으로 돌려 최종 문서를 돌려준다. 키마다 꼬리·연산 불변식도 본다
    static func run(_ row: Row, interval: TimeInterval, source: JamoSource = NaratgeulSource()) throws -> String {
        var now: TimeInterval = 0
        let document = CursorDocument()
        let controller = InputController(output: document, hangulSource: source, clock: { now })
        let resync = { controller.syncWithDocument(documentTail: document.textBeforeCursor()) }
        for token in row.keys {
            now += interval
            let mark = document.operations.count
            let overDeletesBefore = document.overDeletes
            switch token {
            case "⌫": controller.handle(.backspace)
            case "␣": controller.handle(.space)
            case "⏎": controller.handle(.return)
            case "[한영]": controller.handle(.toggleLanguage)
            case "[123]": controller.handle(.symbols)
            case "[나갔다옴]":
                // iOS 조립 지점: 내림(`viewWillDisappear`)은 ⌫ 누름만 끝내고 조합은 그대로 둔다 → 등장(`viewWillAppear`)이 문맥으로 sync
                controller.endAllBackspaceHolds()
                resync()
            default:
                if let value = token.argument(of: "커서") {
                    guard let position = Int(value) else { throw UnmappedToken(token: token) }
                    document.moveCursor(to: position)
                    resync()
                } else if let value = token.argument(of: "붙임") {
                    controller.insertProvidedText(value)
                } else if let value = token.argument(of: "호스트붙임") {
                    document.hostReplaceAll(with: value)
                    resync()
                } else if token.hasPrefix("[") {
                    throw UnmappedToken(token: token)
                } else {
                    controller.handle(.character(token))
                }
            }
            let context = "\(row.id) 간격 \(interval) 키 \(token)"
            #expect(document.textBeforeCursor().hasSuffix(controller.textTail), "\(context): 꼬리가 문서 끝과 어긋났다")
            if NaratgeulSource.letterKeys.contains(token) {
                #expect(document.overDeletes == overDeletesBefore, "\(context): 글자 키가 문서 처음 너머를 지웠다")
                let ops = document.operations[mark...]
                let deletes = ops.filter { if case .delete = $0 { true } else { false } }.count
                let inserts = ops.filter { if case .insert = $0 { true } else { false } }.count
                #expect(deletes <= 1 && inserts <= 1, "\(context): 글자 키 하나가 연산 \(ops.count)개를 냈다")
            }
        }
        return document.text
    }

    @Test("기준표가 안드로이드 원본과 같은 바이트다")
    func tableIsByteIdentical() throws {
        let digest = SHA256.hash(data: try Self.tableData()).map { String(format: "%02x", $0) }.joined()
        #expect(digest == Self.tableSHA256)
    }

    @Test("기준표 전 행이 간격 5가지에서 기대 문서와 같다(iOS 차이 두 행은 iOS 기대값) — 태그별 410/410 · 31/31 · 3/3")
    func allRowsMatch() throws {
        let rows = try Self.rows()
        #expect(rows.count == 444)
        #expect(Set(rows.map(\.id)).count == rows.count, "id가 겹친다")
        var total: [String: Int] = [:]
        var passed: [String: Int] = [:]
        var failures: [String] = []
        for row in rows {
            #expect(Self.tags.contains(row.tag), "\(row.id): 모르는 근거 태그")
            total[row.tag, default: 0] += 1
            let intervals = row.fixedInterval.map { [$0] } ?? Self.intervals
            var mismatches: [String] = []
            let expected = Self.iosDifferences[row.id] ?? row.expected
            for interval in intervals {
                do {
                    let actual = try Self.run(row, interval: interval)
                    if actual != expected {
                        mismatches.append("간격 \(interval) 실제 '\(actual.replacingOccurrences(of: "\n", with: "\\n"))'")
                    }
                } catch let error as UnmappedToken {
                    mismatches.append("대응 못 한 토큰 \(error.token)")
                }
            }
            if mismatches.isEmpty {
                passed[row.tag, default: 0] += 1
            } else {
                failures.append("\(row.id)[\(row.tag)] 기대 '\(row.expected.replacingOccurrences(of: "\n", with: "\\n"))' — \(mismatches.prefix(2).joined(separator: ", "))")
            }
        }
        let summary = Self.tags.map { "\($0) \(passed[$0] ?? 0)/\(total[$0] ?? 0)" }.joined(separator: " · ")
        for (tag, count) in Self.expectedTagCounts {
            #expect(total[tag] == count, "\(tag) 행 수 — \(summary)")
            #expect(passed[tag] == count, "\(tag) 통과 — \(summary)")
        }
        #expect(failures.isEmpty, "\(failures.count)행 실패 — \(summary)\n\(failures.joined(separator: "\n"))")
    }

    @Test("iOS 차이 두 행 — 조합 중 [나갔다옴]이 있고, 표 기대값과 다르며, iOS 기대값은 간격 5가지 모두 그대로다")
    func iosDifferencesStillHold() throws {
        let rows = Dictionary(uniqueKeysWithValues: try Self.rows().map { ($0.id, $0) })
        #expect(Set(Self.iosDifferences.keys) == ["B17", "B25"])
        for (id, iosExpected) in Self.iosDifferences {
            let row = try #require(rows[id], "\(id) 행이 없다")
            #expect(row.keys.contains("[나갔다옴]"), "\(id): 키보드 내렸다 올림 행이 아니다")
            #expect(row.expected != iosExpected, "\(id): 표와 같아졌다 — 차이 목록에서 지운다")
            for interval in Self.intervals {
                #expect(try Self.run(row, interval: interval) == iosExpected, "\(id) 간격 \(interval)")
            }
        }
    }

    // MARK: - 무동작 칸 전수

    /// 무동작 칸 — `NaratgeulSource.transform`·`transformFinal`·`acceptVowelKey`의 무동작 분기 기준(안드로이드 `IgnoredCell`과 같은 정의):
    /// 보류(보류 자모의 변환표 없음) · 받침(받침 마지막 성분의 변환표 없음) · 중성(받침 없는 중성 — 쌍은 모음표가 비어 모음과 무관한 한 칸) ·
    /// 초성(초성만인데 자음표 없음) · 조합없음.
    struct IgnoredCell: Hashable, CustomStringConvertible {
        let branch: String
        let key: String
        let jamo: Character?

        var description: String { "\(branch)+\(key)" + (jamo.map { "(\($0))" } ?? "") }

        static let branches = ["보류", "받침", "중성", "초성", "조합없음"]

        static func of(_ context: JamoContext, held: String, key: String) -> IgnoredCell {
            if let first = held.first { return IgnoredCell(branch: "보류", key: key, jamo: first) }
            if let final = context.finalConsonant {
                return IgnoredCell(branch: "받침", key: key, jamo: context.finalComponents?.second ?? final)
            }
            if let jungseong = context.jungseong {
                return IgnoredCell(branch: "중성", key: key, jamo: key == NaratgeulSource.keyDouble ? nil : jungseong)
            }
            if let choseong = context.choseong { return IgnoredCell(branch: "초성", key: key, jamo: choseong) }
            return IgnoredCell(branch: "조합없음", key: key, jamo: nil)
        }
    }

    /// 나랏글 소스를 감싸 무동작이 난 칸을 적는다 — 판단은 소스 그대로(시험 전용)
    final class IgnoredRecorder: JamoSource {
        let inner = NaratgeulSource()
        private(set) var cells: Set<IgnoredCell> = []
        private var context: JamoContext = .empty

        var identifier: String { inner.identifier }
        var pendingText: String { inner.pendingText }
        var pendingBackspaceEndsComposition: Bool { inner.pendingBackspaceEndsComposition }
        var coalescesKeyOutput: Bool { inner.coalescesKeyOutput }
        func reset() { inner.reset() }

        func onContext(_ context: JamoContext) {
            self.context = context
            inner.onContext(context)
        }

        func accept(key: String, at timestamp: TimeInterval) -> [JamoEvent] {
            let held = inner.pendingText
            let current = context
            context = .empty
            let events = inner.accept(key: key, at: timestamp)
            if events == [.ignored] { cells.insert(IgnoredCell.of(current, held: held, key: key)) }
            return events
        }
    }

    /// 소스 + 오토마타만으로 키를 친다(컨트롤러와 같은 이벤트 반영·보류 ⌫). 상태 = (조합 글자, 보류 글자)
    struct Walker {
        private var automaton = HangulAutomaton()
        private let source = NaratgeulSource()

        var state: String { automaton.composingText + "\u{1}" + source.pendingText }

        /// 무동작이면 그 칸을 돌려준다
        mutating func press(_ key: String) -> IgnoredCell? {
            if key == "⌫" {
                if !source.pendingText.isEmpty {
                    source.reset()
                    _ = automaton.commit()
                } else if automaton.isComposing {
                    _ = automaton.backspace()
                    source.reset()
                }
                return nil
            }
            let context = JamoContext.of(automaton.composingText)
            let held = source.pendingText
            source.onContext(context)
            let events = source.accept(key: key, at: 0)
            if events == [.ignored] { return IgnoredCell.of(context, held: held, key: key) }
            for event in events {
                switch event {
                case .emit(let jamo): _ = automaton.input(jamo)
                case .replaceLast(let jamo): _ = automaton.replaceLast(jamo)
                case .revertLastJamo: if automaton.isComposing { _ = automaton.backspace() }
                case .pendingChanged, .holdChanged, .ignored: break
                }
            }
            return nil
        }
    }

    /// 빈 상태에서 글자 키 12개 + ⌫로 닿는 모든 상태를 넓이 우선으로 훑어, 무동작 칸마다 가장 짧은 키 순서를 돌려준다
    static func reachableIgnoredCells() -> (cells: [IgnoredCell: [String]], states: Int) {
        let keys = NaratgeulSource.letterKeys + ["⌫"]
        var seen: Set<String> = [Walker().state]
        var queue: [[String]] = [[]]
        var head = 0
        var cells: [IgnoredCell: [String]] = [:]
        while head < queue.count {
            let path = queue[head]
            head += 1
            for key in keys {
                var walker = Walker()
                for previous in path { _ = walker.press(previous) }
                if let cell = walker.press(key), cells[cell] == nil { cells[cell] = path + [key] }
                if seen.insert(walker.state).inserted { queue.append(path + [key]) }
            }
        }
        return (cells, seen.count)
    }

    @Test("무동작 칸을 코드 분기 기준으로 빠짐없이 열거했고 칸마다 기준표 행이 있다 — 안드로이드와 같은 78칸")
    func ignoredCellsAreCoveredByTable() throws {
        let (reachable, states) = Self.reachableIgnoredCells()
        #expect(states > 1_000, "도달 상태가 너무 적다 — \(states)")
        // 행마다 새 소스(보류가 다음 행으로 새지 않게) — 표가 밟은 무동작 칸을 모은다
        var covered: Set<IgnoredCell> = []
        for row in try Self.rows() {
            let recorder = IgnoredRecorder()
            _ = try? Self.run(row, interval: 0.3, source: recorder)
            covered.formUnion(recorder.cells)
        }
        // 분기 다섯이 모두 도달 가능하다(분기가 죽었거나 새로 생기면 여기서 드러난다)
        #expect(Set(reachable.keys.map(\.branch)) == Set(IgnoredCell.branches), "무동작 분기")
        let missing = reachable.filter { !covered.contains($0.key) }
        let missingList = missing.map { "\($0.key) ← \($0.value.joined(separator: " "))" }.sorted().joined(separator: ", ")
        #expect(missing.isEmpty, "기준표에 없는 무동작 칸 \(missing.count)개: \(missingList)")
        // 표가 밟는 칸은 모두 도달 가능한 칸이다(탐색이 칸을 놓치지 않았다는 반대쪽 확인)
        let unreachable = covered.subtracting(reachable.keys)
        #expect(unreachable.isEmpty, "탐색이 못 찾은 무동작 칸: \(unreachable.map(\.description).sorted())")
        let byBranch = IgnoredCell.branches.map { branch in reachable.keys.filter { $0.branch == branch }.count }
        #expect(reachable.count == 78, "무동작 칸 \(reachable.count)개 — 분기별 \(byBranch)")
        #expect(byBranch == [11, 12, 38, 15, 2], "분기별 무동작 칸(보류·받침·중성·초성·조합없음)")
    }
}

private extension String {
    /// `[이름:값]` 토큰의 값 — 다른 꼴이면 nil
    func argument(of name: String) -> String? {
        let prefix = "[\(name):"
        guard hasPrefix(prefix), hasSuffix("]") else { return nil }
        return String(dropFirst(prefix.count).dropLast())
    }
}
