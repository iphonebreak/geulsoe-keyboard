import Testing
import TadakDomain
@testable import KeyboardUI

/// 클립보드 판 종류(2026-12-09) — 안내 판만 가운데 줄과 열 때 알림이 있다
@Suite("클립보드 판 종류")
struct ClipboardPanelKindTests {

    @Test("기록 판은 안내 줄·알림이 없다, 안내 판은 도메인 문구 두 줄과 이은 알림")
    func messageAndAnnouncement() {
        #expect(ClipboardPanelKind.history.messageLines == nil)
        #expect(ClipboardPanelKind.history.announcement == nil)
        #expect(ClipboardPanelKind.fullAccessRequired.messageLines == ClipboardToolText.fullAccessRequiredLines)
        #expect(ClipboardPanelKind.fullAccessRequired.messageLines?.count == 2)
        #expect(ClipboardPanelKind.fullAccessRequired.announcement == ClipboardToolText.fullAccessRequiredNotice)
    }

}
