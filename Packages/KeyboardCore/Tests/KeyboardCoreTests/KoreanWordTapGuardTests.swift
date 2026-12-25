import Foundation
import HangulEngine
import Testing
@testable import KeyboardCore

/// 한글 추천단어 탭 — **보여 준 낱말이 아직 그대로일 때만** 바꾼다(v1.6.0, 사장님 결정 2026-12-18).
///
/// 칩과 글자 키를 함께 누르면 둘 다 들어간다(`a011cf6`). 글자가 먼저 들어가면 낱말이 바뀌었는데, 예전에는 꼬리 끝 한글 낱말이
/// 있기만 하면 바꿔 친 글자가 추천단어에 묻혔다('자동' + 'ㅁ' → '자동차'). 영어 추천(`completeLatinWord`)·이모지 칩(`replaceCurrentWord`)과
/// 같은 모양으로, 표시 때의 낱말(`WordSuggestionCandidate.hangulRun`)과 지금 낱말(`currentWord`)이 같아야 넣는다.
@MainActor
struct KoreanWordTapGuardTests {

    private static func typed(_ keys: String) -> (InputController, RecordingOutput) {
        let output = RecordingOutput()
        let controller = InputController(output: output)
        for key in keys { controller.handle(.character(String(key))) }
        return (controller, output)
    }

    @Test("보여 준 낱말 그대로면 넣는다")
    func sameRunReplaces() {
        let (controller, output) = Self.typed("wkehd")   // 자동
        let shown = controller.currentWord
        #expect(shown == "자동")
        #expect(controller.completeWord("자동차", expectingRun: shown))
        #expect(output.text == "자동차")
    }

    @Test("★ 글자 키가 먼저 들어가 낱말이 바뀌면 넣지 않는다 — 친 글자가 남고 조합도 이어진다")
    func keyFirstRefuses() {
        let (controller, output) = Self.typed("wkehd")   // 자동 — 이때 줄에 '자동차'가 떴다
        let shown = controller.currentWord
        controller.handle(.character("a"))                // ㅁ이 먼저 들어갔다
        #expect(output.text == "자동ㅁ")
        #expect(!controller.completeWord("자동차", expectingRun: shown))
        #expect(output.text == "자동ㅁ", "친 글자가 추천단어에 묻히지 않는다")
        #expect(controller.plannedDeletion(for: .word("자동차", typedRun: shown)) == nil, "칩 확인도 거절될 치환으로 본다")
        controller.handle(.character("k"))                // 거절이 조합을 끊지 않았다
        #expect(output.text == "자동마")
    }

    @Test("★ 조합 중 마지막 음절만 바뀌어도 넣지 않는다")
    func lastSyllableChangedRefuses() {
        let (controller, output) = Self.typed("wkehdc")   // 자동ㅊ
        let shown = controller.currentWord
        #expect(shown == "자동ㅊ")
        controller.handle(.character("k"))                 // 자동차 — 앞 두 음절은 같고 끝만 바뀌었다
        #expect(!controller.completeWord("자동차를", expectingRun: shown))
        #expect(output.text == "자동차")
        #expect(controller.plannedDeletion(for: .word("자동차를", typedRun: shown)) == nil)
    }

    @Test("조합 중 낱말을 그대로 누르면 지금처럼 들어간다 — 끝 자음도 지운다")
    func composingSameRunReplaces() {
        let (controller, output) = Self.typed("wkehdc")   // 자동ㅊ
        let shown = controller.currentWord
        #expect(controller.plannedDeletion(for: .word("자동차를", typedRun: shown)) == "ㅊ")
        #expect(controller.completeWord("자동차를", expectingRun: shown))
        #expect(output.text == "자동차를")
    }

    private final class Clock { var now: TimeInterval = 0 }

    /// 나랏글로 친다 — 키마다 시계를 조금씩 민다(나랏글은 시간 제한이 없지만 연타 판정이 시계를 본다)
    private static func naratgeul(after provided: String = "", _ keys: [String]) -> (InputController, RecordingOutput) {
        let output = RecordingOutput()
        let clock = Clock()
        let controller = InputController(output: output, hangulSource: NaratgeulSource(), clock: { clock.now })
        if !provided.isEmpty { controller.insertProvidedText(provided) }
        for key in keys { clock.now += 0.05; controller.handle(.character(key)) }
        return (controller, output)
    }

    @Test("★ 나랏글 보류 자음까지 지운다 — '안ㅅ'에서 누르면 칩 확인의 지울 글도 '안ㅅ'이다")
    func naratgeulPendingPlannedDeletion() {
        // 검증자 재검증 시험(docs/v1.6.0/release/verify-snippet-search-badge-tests/SnippetBadgeReverifyTests.swift)을 옮겼다
        let (controller, output) = Self.naratgeul(["ㅇ", NaratgeulSource.keyAEO, "ㄴ", "ㅅ"])   // 안 + 보류 ㅅ
        let shown = controller.currentWord
        #expect(shown == "안ㅅ")
        #expect(controller.plannedDeletion(for: .word("앉다", typedRun: shown)) == "안ㅅ", "보류 글자를 빼면 'ㅅ'이 남는다")
        #expect(controller.completeWord("앉다", expectingRun: shown))
        #expect(output.text == "앉다", "칩 확인이 본 글과 실제로 지운 글이 같다")
    }

    @Test("★ 48자 경계에서도 칩 확인의 지울 글은 넣을 때 지우는 글과 같다 — 확정하면 잘리는 앞 글자는 빠진다")
    func naratgeulPendingPlannedDeletionAtLimit() {
        let (controller, output) = Self.naratgeul(after: String(repeating: "가", count: 47), ["ㅇ", NaratgeulSource.keyAEO, "ㄴ", "ㅅ"])
        let shown = controller.currentWord
        #expect(shown == String(repeating: "가", count: 47) + "안ㅅ")   // 지금 꼬리는 49자다
        let planned = controller.plannedDeletion(for: .word("앉다", typedRun: shown))
        #expect(planned == String(repeating: "가", count: 46) + "안ㅅ", "확정하면 꼬리가 48자로 잘린다 — 안 자르면 49자를 지운다고 본다")
        #expect(controller.completeWord("앉다", expectingRun: shown))
        #expect(output.text == "가앉다", "칩 확인이 본 글과 실제로 지운 글이 같다")
    }

    @Test("★ 호스트 메아리 sync 뒤에도 같은 낱말이면 넣는다")
    func echoSyncKeepsRun() {
        let (controller, output) = Self.typed("wkehd")   // 자동 — '동'이 조합 중
        let shown = controller.currentWord
        controller.syncWithDocument(documentTail: "앞 글 자동")   // 우리 편집의 메아리(문서가 조합 글자로 끝난다)
        #expect(controller.currentWord == shown)
        #expect(controller.completeWord("자동차", expectingRun: shown))
        #expect(output.text == "자동차")
    }

    @Test("조합 없는 메아리(확정 뒤 같은 꼬리)도 같은 낱말이면 넣는다")
    func echoWithoutCompositionKeepsRun() {
        let (controller, output) = Self.typed("wkehd")
        controller.commitComposition()
        let shown = controller.currentWord
        controller.syncWithDocument(documentTail: "자동")
        #expect(controller.completeWord("자동차", expectingRun: shown))
        #expect(output.text == "자동차")
    }

    @Test("스페이스가 먼저 들어가면 넣지 않는다 — 공백만 남는다")
    func spaceFirstRefuses() {
        let (controller, output) = Self.typed("wkehd")
        let shown = controller.currentWord
        controller.handle(.space)
        #expect(!controller.completeWord("자동차", expectingRun: shown))
        #expect(output.text == "자동 ")
    }

    @Test("지우기가 먼저 들어가면 넣지 않는다 — 지운 것이 되살아나지 않는다")
    func backspaceFirstRefuses() {
        let (controller, output) = Self.typed("wkehd")   // 자동
        let shown = controller.currentWord
        controller.handle(.backspace)
        let afterBackspace = output.text
        #expect(!controller.completeWord("자동차", expectingRun: shown))
        #expect(output.text == afterBackspace)
    }

    @Test("빈 낱말을 들고 오면 넣지 않는다")
    func emptyRunRefuses() {
        let (controller, output) = Self.typed("wkehd")
        #expect(!controller.completeWord("자동차", expectingRun: ""))
        #expect(output.text == "자동")
    }

    @Test("후보 줄의 단어 칩은 표시 때의 낱말을 들고 간다 — 이모지 칩·영어 칩은 아니다")
    func rowCarriesRun() {
        let row = WordSuggestionCandidate.row(words: ["자동차", "자동차를"], emoji: "🚗", sourceWord: "자동")
        #expect(row.map(\.hangulRun) == ["자동", "자동", nil, nil])
        #expect(WordSuggestionCandidate.english("hello", typedRun: "hel").hangulRun == nil)
    }
}
