import Testing
@testable import TadakDomain

/// 클립보드 도구 늘 보임(v1.5.0, 2026-12-09 사장님 결정) — 칸은 전체 접근과 무관, 누르면 전체 접근이 없을 때 안내 판.
/// 설계: `docs/v1.5.0/design-reviews/clipboard-tool-always-visible.md`
@Suite("클립보드 도구 — 늘 보임과 누름 판정")
struct ClipboardToolTapTests {

    // MARK: 칸

    @Test("★ 클립보드는 툴바에 두면 칸이 있다 — 기본 1페이지 셋째 칸")
    func clipboardSlotByDefault() {
        let fresh = KeyboardSettings()
        let pages = fresh.toolPages(isSecureTextEntry: false, keypadPositionAvailable: true)
        #expect(pages == [[.cursorLeft, .cursorRight, .clipboard, .emoji, .dismiss, nil]])
        #expect(fresh.visibleTools(isSecureTextEntry: false, keypadPositionAvailable: false).contains(.clipboard))
    }

    @Test("★ 클립보드 칸은 비밀번호 칸·한 손 키보드를 못 쓰는 화면에서도 그대로 — 접히는 조건이 없다")
    func clipboardNeverFolds() {
        let fresh = KeyboardSettings()
        for secure in [true, false, nil] as [Bool?] {
            for available in [true, false] {
                #expect(fresh.toolPages(isSecureTextEntry: secure, keypadPositionAvailable: available)[0][2] == .clipboard)
            }
        }
    }

    @Test("★ 툴바에서 빼면(disabledTools) 칸이 없다 — 칸을 정하는 것은 툴바 편집뿐")
    func removedHidesClipboard() {
        var off = KeyboardSettings()
        off.disabledTools.append(.clipboard)
        #expect(!off.visibleTools(isSecureTextEntry: false, keypadPositionAvailable: true).contains(.clipboard))
        // 빠진 칸은 뒤 도구가 당겨 메운다(사용자가 비운 칸이 아니라 꺼진 도구라 칸 배치 자체에 없다)
        #expect(off.toolPages(isSecureTextEntry: false, keypadPositionAvailable: true)
                == [[.cursorLeft, .cursorRight, .emoji, .dismiss, nil, nil]])
    }

    // MARK: 누름

    @Test("★ 누름 — 판이 열려 있으면 닫기(전체 접근과 무관), 전체 접근 없으면 안내 판, 있으면 기록 판")
    func tapActions() {
        #expect(ClipboardToolTap.action(isPanelOpen: true, hasFullAccess: true) == .closePanel)
        #expect(ClipboardToolTap.action(isPanelOpen: true, hasFullAccess: false) == .closePanel)
        #expect(ClipboardToolTap.action(isPanelOpen: false, hasFullAccess: false) == .openFullAccessPanel)
        #expect(ClipboardToolTap.action(isPanelOpen: false, hasFullAccess: true) == .openHistoryPanel)
    }

    // MARK: 문구

    @Test("안내 판 문구 — 사장님이 정한 두 줄, 알림은 두 줄을 마침표로 이은 한 문장")
    func fullAccessText() {
        #expect(ClipboardToolText.fullAccessRequiredLines
                == ["클립보드는 전체 접근을 허용해야 쓸 수 있어요", "글쇠 앱 툴바 탭의 클립보드에서 켜는 방법을 볼 수 있어요"])
        #expect(ClipboardToolText.fullAccessRequiredNotice
                == "클립보드는 전체 접근을 허용해야 쓸 수 있어요. 글쇠 앱 툴바 탭의 클립보드에서 켜는 방법을 볼 수 있어요")
    }

    @Test("안내 판 문구에 화면 문구 금지 문자가 없다")
    func fullAccessTextHasNoBannedCharacters() {
        let banned: Set<Character> = ["「", "」", "『", "』", "\u{201C}", "\u{201D}", "\u{2018}", "\u{2019}",
                                      "·", "・", "—", "–", "…", "•", "※", "×", "▶", "◀", "〜", "～"]
        for line in ClipboardToolText.fullAccessRequiredLines {
            #expect(!line.contains { banned.contains($0) }, "\(line)")
        }
    }
}
