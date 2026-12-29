import Foundation
import HangulEngine
import Testing
@testable import KeyboardCore

/// **기존 세 자판 불변 증명 — 컨트롤러 수준 고정 기대값**(설계 `docs/v1.5.0/design-reviews/naratgeul.md` 4절 0단계).
///
/// 기대값 파일 `Resources/golden/controller-golden-3layouts.tsv`는 **나랏글 코드를 넣기 전**(브랜치 `v1.5.0`의 `353d06b` — 입력 경로는
/// 설계 기준점 `291526d`와 같다: HangulEngine·`InputController`·`LayoutDefinition`·`TextOutput`·`KeyEvent` 변경 0)의 코드에서
/// 이 시험이 뽑은 값이다. 이후 이 파일은 바뀌면 안 된다 — 바뀌었다면 공유 경로(`handle`·`apply`·`handleHangulKey`·확정·sync)가
/// 두벌식·천지인·단모음의 동작을 바꾼 것이다. **의도한 공유 경로 개정**만 아래 「다시 뜬 기록」처럼 까닭·바뀐 줄·확인한 것을 적고
/// 그 커밋의 코드에서 다시 뜬다. 안드로이드 기대값은 안드로이드 컨트롤러의 값이라 쓰지 않는다.
///
/// **다시 뜬 기록 한 번 — v1.5.0 학습 규칙 개정(2026-11-26).** 영어 학습 리뷰 반영으로 공유 경로의 **학습 규칙만** 바꿨다:
/// ① 공백 바로 뒤 ⌫가 그 공백을 지우면 공백 직전의 학습 막음을 되살린다(공백 ⌫ 공백으로 한 번 친 단어가 두 번 확정되던 것·
/// 붙여넣은 단어의 막음이 풀리던 것) ② 조합 글자 없는 메아리 sync는 학습 막음을 새로 계산하지 않는다. 그래서 900줄 중 22줄의
/// 최종 상태 해시가 바뀌었다(학습으로 보낸 단어 칸만). 확인한 것: 학습 단어를 뺀 최종 상태와 연산열은 900줄 모두 개정 전 코드(`f1ceb01`)와
/// 같고, `f1ceb01`은 원래 기대값을 그대로 통과했다 — 문서에 일어나는 일은 나랏글 전과 여전히 같다. 22줄은 두 규칙을 하나씩 끈
/// 변형으로 나눠 보면 모두 둘 중 하나(또는 둘 다)에서 나온다.
///
/// **다시 뜬 기록 두 번째 — v1.5.0 커서 이동 메아리 판정(2026-11-26, 사장님 결정 「확인하고 고친다」).** 조합 중 손으로 커서를
/// 같은 줄 앞쪽의 같은 글자 바로 뒤로 옮기면 메아리로 보아 다음 자모가 옮긴 자리의 앞 글자와 합쳐지던 것을 끊도록 바꿨다
/// (`InputController.isCursorMove`·`CursorMoveEchoTests`). 그 커밋의 코드(이 시험 파일과 같은 커밋)에서 다시 떴고, 900줄 중
/// **1줄(천지인 시드 11)**의 연산열과 최종 상태가 바뀌었다. 확인한 것: 새 판정이 「옮겼다」고 본 것은 900개 시드 전체에서 그 시드의
/// 한 번뿐이고 **외부 커서 이동** 단계였다(임시 계수기로 쟀다 — 계수기는 커밋하지 않았다). 이 생성기의 문서 모형(`CursorDocument`)은
/// 호스트가 삽입을 거절·변형하거나 선택 영역을 지우거나 메아리를 늦게 보내는 경우를 모른다 — 그런 호스트는 `CursorMoveEchoTests`의
/// 거절·변형 호스트 시험이 따로 본다.
///
/// 줄마다 = 자판 · 시드 · 문서 연산 수 · 연산열 SHA-256 · 최종 상태 SHA-256(문서·커서·꼬리·잘림·조합 여부·모드·시프트·문자 모드·
/// 문서 변경 수·지금 단어·채움글 보류·커서 앞 넘는 삭제 수·학습으로 보낸 단어).
/// 키 분포는 ⌫·공백·리턴·문장부호·한영·기호·시프트·천지인 이동에 **동기화 메아리·외부 커서 이동·sync(nil)·조합 확정·붙여넣기·
/// 추천단어 완성·이모지 칩·채움글 넣기·연타 키**와 시각 변화(0.05초~13초 — 연타·더블스페이스·단모음 승격 시간 안팎)를 더했다.
/// 시드마다 리턴 키 종류·자동 대문자 규칙·더블스페이스 설정을 바꾼다.
///
/// **이 파일의 키 생성 코드는 고치지 않는다** — 고치면 기대값이 무의미해진다.
/// 기대값을 다시 떠야 할 때(위 「의도한 개정」 때만)는 환경 변수 `TADAK_GOLDEN_OUT=<경로>`를 주고 돌리면 실제 값을 그 경로에 쓴다
/// (시험 문자열의 해시뿐 — 사용자 입력이 아니다).
@MainActor
@Suite("세 자판 컨트롤러 고정 기대값")
struct ThreeLayoutControllerGoldenTests {

    enum GoldenLayout: String, CaseIterable {
        case dubeolsik = "DUBEOLSIK"
        case cheonjiin = "CHEONJIIN"
        case danmoeum = "DANMOEUM"

        func makeSource() -> JamoSource {
            switch self {
            case .dubeolsik: DubeolsikSource()
            case .cheonjiin: CheonjiinSource()
            case .danmoeum: DanmoeumSource()
            }
        }

        var hangulKeys: [String] {
            switch self {
            case .dubeolsik: "qwertyuiopasdfghjklzxcvbnmQWERTOP".map(String.init)
            case .cheonjiin: ["ㅣ", "ㆍ", "ㅡ", "ㄱ", "ㄴ", "ㄷ", "ㅂ", "ㅅ", "ㅈ", "ㅇ"]
            case .danmoeum: "ㅂㅈㄷㄱㅅㅁㄴㅇㄹㅎㅋㅌㅊㅍㅗㅐㅔㅓㅏㅣㅜㅡ".map(String.init)
            }
        }
    }

    static let seeds = 300
    static let steps = 120
    static let intervals: [TimeInterval] = [0.05, 0.1, 0.2, 0.32, 0.5, 0.9, 0.9, 3.0, 13.0]
    static let autoCapitalizations: [AutoCapitalization] = [.none, .sentences, .words, .allCharacters]
    static let header = "# 세 자판 컨트롤러 고정 기대값 — ThreeLayoutControllerGoldenTests가 만든다. 열: 자판\t시드\t연산 수\t연산열 SHA-256\t최종 상태 SHA-256"

    /// 한 시드를 돌려 「자판 · 시드 · 연산 수 · 연산열 해시 · 최종 상태 해시」 한 줄을 만든다
    static func run(_ layout: GoldenLayout, seed: Int) -> String {
        var random = SplitMix64(seed: UInt64(seed) &* 7919 &+ UInt64(layout.rawValue.count))
        var now: TimeInterval = 0
        let document = CursorDocument()
        let controller = InputController(output: document, hangulSource: layout.makeSource(), clock: { now })
        var learned: [String] = []
        controller.onWordCommitted = { learned.append($0) }
        controller.returnKeyIsDefault = seed % 2 == 0
        controller.autoCapitalization = autoCapitalizations[seed % autoCapitalizations.count]
        controller.doubleSpacePeriod = seed % 5 != 0

        for _ in 0..<steps {
            now += random.pick(intervals)
            let roll = random.int(below: 100)
            switch roll {
            case ..<10: controller.handle(.backspace)
            case ..<15: controller.handle(.space)
            case ..<17: controller.handle(.return)
            case ..<19: controller.handle(.character(random.pick(["1", ".", ",", "😀"])))
            case ..<21: controller.handle(.toggleLanguage)
            case ..<23: controller.handle(.symbols)
            case ..<25 where layout == .cheonjiin: controller.handle(.advance)
            case ..<27: controller.handle(.shift)
            case ..<30:
                // 메아리 — 문서 = 우리 편집
                controller.syncWithDocument(documentTail: document.textBeforeCursor())
            case ..<31:
                // 외부 커서 이동 → 조립 지점이 문맥을 다시 읽어 sync
                document.moveCursor(to: random.int(below: document.characters.count + 1))
                controller.syncWithDocument(documentTail: document.textBeforeCursor())
            case ..<32: controller.syncWithDocument(documentTail: nil)
            case ..<33: controller.commitComposition()
            case ..<34: controller.insertProvidedText("붙임")
            case ..<35: _ = controller.completeWord("단어", expectingRun: controller.currentWord)
            case ..<36: _ = controller.replaceCurrentWord(controller.currentWord, with: "🚗")
            case ..<37:
                let trigger = String(controller.textTail.suffix(1 + random.int(below: 2)))
                _ = controller.insertSnippet(SnippetSuggestion(trigger: trigger, title: "제목", body: "본문"))
            case ..<38: controller.handle(.multiTap([".", ",", "-"]))
            default: controller.handle(.character(random.pick(layout.hangulKeys)))
            }
        }

        let ops = document.operations.map(\.description).joined(separator: "\u{1E}")
        let state = [
            document.text, String(document.cursor), controller.textTail, String(controller.textTailIsTruncated),
            String(controller.isComposing), String(describing: controller.mode), String(describing: controller.shift),
            String(describing: controller.letterMode), String(controller.documentRevision), controller.currentWord,
            String(controller.holdsSnippetsAfterInsertion), String(document.overDeletes), learned.joined(separator: "\u{1F}"),
        ].joined(separator: "\u{1}")
        return [layout.rawValue, String(seed), String(document.operations.count),
                GoldenHash.sha256(ops), GoldenHash.sha256(state)].joined(separator: "\t")
    }

    static func actualRows() -> [String] {
        GoldenLayout.allCases.flatMap { layout in (1...seeds).map { run(layout, seed: $0) } }
    }

    @Test("두벌식·천지인·단모음 컨트롤러 연산열과 최종 상태가 나랏글 전 코드의 기대값과 같다")
    func matchesGolden() throws {
        let actual = Self.actualRows()
        if let path = ProcessInfo.processInfo.environment["TADAK_GOLDEN_OUT"], !path.isEmpty {
            try (Self.header + "\n" + actual.joined(separator: "\n") + "\n")
                .write(toFile: path, atomically: true, encoding: .utf8)
        }
        let url = try #require(
            Bundle.module.url(forResource: "controller-golden-3layouts", withExtension: "tsv", subdirectory: "Resources/golden"),
            "기대값 파일이 없다 — 나랏글 전 코드에서 TADAK_GOLDEN_OUT으로 뽑아 Resources/golden에 둔다")
        let expected = try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map(String.init)
            .filter { !$0.hasPrefix("#") }
        #expect(expected.count == GoldenLayout.allCases.count * Self.seeds)
        #expect(actual.count == expected.count)
        let mismatches = zip(actual, expected).filter { $0 != $1 }
        #expect(mismatches.isEmpty,
                "세 자판 컨트롤러 출력이 나랏글 전과 다르다 — \(mismatches.count)건, 처음: 기대 \(mismatches.first?.1 ?? "") 실제 \(mismatches.first?.0 ?? "")")
    }

    /// 생성기가 실제로 경계를 밟는가 — 시드 몇 개만 봐도 연산이 충분히 나와야 한다(무의미한 기대값 방지)
    @Test("생성기가 문서 연산을 충분히 만든다")
    func generatorProducesOperations() {
        for layout in GoldenLayout.allCases {
            let counts = (1...5).map { Int(Self.run(layout, seed: $0).split(separator: "\t")[2]) ?? 0 }
            #expect(counts.allSatisfy { $0 > 40 }, "\(layout) 연산 수 \(counts)")
        }
    }
}
