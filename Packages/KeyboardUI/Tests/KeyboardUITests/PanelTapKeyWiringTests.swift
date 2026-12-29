import Foundation
import Testing

/// 판을 닫은 누름의 둘째 누름 거르기 배선(v1.6.0, PDR `docs/v1.6.0/design-reviews/key-after-panel-tap.md` 2·4·6절).
///
/// 판정은 KeyboardCore `PanelTapKeyGuard`, 버린 누름의 상태는 `KeyCapPressStateTests`가 본다. 그 둘을 잇는 줄(판 콜백 감싸기, iOS 터치 층의 묻는 차례,
/// 지구본 단추, 입력 뷰 히트 테스트, 나타날 때·사라질 때 비우기)은 UIKit이거나 한 줄만 빠져도 나머지 시험이 모두 통과하므로 **소스**를 읽는다
/// (`KeyboardControllerWiringTests`와 같은 방식). 줄을 일부러 고쳤다면 여기도 함께 고친다.
struct PanelTapKeyWiringTests {

    /// 줄 주석을 떼고 빈칸을 하나로 줄인 소스
    private static func source(_ relativePath: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent(relativePath).standardizedFileURL
        return try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n")
            .map { line in line.range(of: "//").map { line[..<$0.lowerBound] } ?? line }
            .joined(separator: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func controller() throws -> String { try source("../../../../Keyboard/KeyboardViewController.swift") }
    private static func root() throws -> String { try source("../../Sources/KeyboardUI/KeyboardRootView.swift") }
    private static func touchSurface() throws -> String { try source("../../Sources/KeyboardUI/KeyTouchSurface.swift") }
    private static func keyCap() throws -> String { try source("../../Sources/KeyboardUI/KeyCapView.swift") }

    /// `opening`(여는 중괄호로 끝나는 글)이 여는 묶음의 속. 그런 글이 하나뿐이어야 한다
    private static func block(_ opening: String, in code: String) throws -> String {
        try #require(code.components(separatedBy: opening).count == 2, "\(opening)")
        let start = try #require(code.range(of: opening)).upperBound
        var depth = 1
        return String(code[start...].prefix { character in
            if character == "{" { depth += 1 }
            if character == "}" { depth -= 1 }
            return depth > 0
        })
    }

    /// `opening`(여는 괄호로 끝나는 글)이 여는 인자 목록. 그런 글이 하나뿐이어야 한다
    private static func arguments(_ opening: String, in code: String) throws -> String {
        try #require(code.components(separatedBy: opening).count == 2, "\(opening)")
        let start = try #require(code.range(of: opening)).upperBound
        var depth = 1
        return String(code[start...].prefix { character in
            if character == "(" { depth += 1 }
            if character == ")" { depth -= 1 }
            return depth > 0
        })
    }

    private static func count(_ needle: String, in code: String) -> Int {
        code.components(separatedBy: needle).count - 1
    }

    // MARK: - 어느 콜백에 거나 (2절)

    /// 2절 표의 '건다' — 줄·칸·돌아가기·닫기. 돌아가기 셋(구절 판·클립보드 판·이모지 자판)은 툴바와 같은 콜백이라 여기서만 가른다
    static let wrapped = [
        "onRowTap: panelTap(onSnippetCandidateTap), onClose: panelTap(onSnippetCandidatesClose)",
        "onCellTap: panelTap(onEmojiAlternativeTap), onClose: panelTap(onEmojiAlternativesClose)",
        "onRowTap: panelTap(onBibleRowTap),",
        "onClose: panelTap(onBibleBadgeTap)",
        "onRowTap: panelTap(onSnippetSearchRowTap),",
        "onClose: panelTap(onSnippetSearchClose)",
        "onEntryTap: panelTap(onClipboardEntryTap),",
        "onClose: panelTap { onToolTap(.clipboard) }",
        "onClose: panelTap { onToolTap(.emoji) }",
    ]

    @Test("★ 판 안에서 판이 닫힐 수 있는 누름만 판 누름으로 알린다 — 줄·칸·돌아가기 열한 곳", arguments: wrapped)
    func panelCallbacksAreWrapped(snippet: String) throws {
        #expect(try Self.root().contains(snippet))
    }

    @Test("판 누름 표시는 열한 곳뿐 — 판이 남는 누름(낱말·책·종류 칩, 클립보드 지우기, 이모지 칸·⌫)은 감싸지 않는다")
    func onlyClosingCallbacksAreWrapped() throws {
        let code = try Self.root()
        #expect(Self.count("panelTap(on", in: code) + Self.count("panelTap { on", in: code) == 11)
        for kept in ["onSelect: onSnippetSearchSelect,", "onWordAction: onSnippetSearchWordAction,",
                     "onWordAction: onBibleWordAction ?? { _ in },", "onEntryDelete: { onClipboardEntryDelete?($0) },",
                     "onClearAll: { onClipboardClear?() },", "onEmojiTap: onEmojiTap,", "onBackspace: { onEvent(.backspace) },"] {
            #expect(code.contains(kept), "\(kept)")
        }
    }

    @Test("★ 툴바 도구·배지·✕는 판 누름으로 알리지 않는다 — 손가락이 툴바에 있어 둘째 누름이 키에 떨어질 길이 없다")
    func toolbarIsNotWrapped() throws {
        let toolbar = try Self.arguments("SuggestionToolbar(", in: Self.root())
        #expect(!toolbar.contains("panelTap"))
        #expect(toolbar.contains("onToolTap: onToolTap,") && toolbar.contains("onBibleBadgeTap: onBibleBadgeTap,")
                && toolbar.contains("onDismissSuggestions: onDismissSuggestions,"))
        let toolbarView = try Self.block("struct SuggestionToolbar: View {", in: Self.root())
        #expect(!toolbarView.contains("onPanelTap") && !toolbarView.contains("panelTap("))
    }

    @Test("감싼 콜백은 판 누름을 **먼저, 동기로** 알리고 원래 콜백을 부른다")
    func wrapperCallsPanelTapFirst() throws {
        let code = try Self.root()
        #expect(code.contains("private func panelTap(_ action: @escaping () -> Void) -> () -> Void { guard let onPanelTap else { return action } return { onPanelTap() action() } }"))
        #expect(code.contains("return { value in onPanelTap() action(value) } }"))
    }

    // MARK: - 키캡이 묻는 차례 (4절)

    @Test("★ iOS 터치 층은 키캡에 먼저 묻고, 받은 누름만 한영 키 시스템 통로(`claimPress`)로 넘긴다")
    func touchSurfaceAsksBeforeClaim() throws {
        let began = try Self.block("override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {", in: Self.touchSurface())
        let ask = try #require(began.range(of: "let accepted = handlers.began(location)"))
        let claim = try #require(began.range(of: "claimPress()"))
        #expect(ask.upperBound <= claim.lowerBound)
        #expect(began.contains("systemPress = accepted ? handlers.inputModeList.flatMap { $0.claimPress() ? $0 : nil } : nil"))
        #expect(began.contains("let location = touch.location(in: nil)"), "닿은 자리는 창 좌표")
        #expect(try Self.touchSurface().contains("case .began: break"), "닿음을 두 번 알리지 않는다")
    }

    @Test("★ 키캡은 닿을 때 한 번 묻고, 모든 키캡이 같은 판정을 받는다")
    func keyCapAsksOnce() throws {
        #expect(try Self.keyCap().contains("guard press.touchDown(accepted: acceptsPress?(location) ?? true) else { return press.isPressed }"))
        let root = try Self.root()
        #expect(root.contains("inputModeList: inputModeListHandler, acceptsKeyPress: acceptsKeyPress )"))
        #expect(root.contains("inputModeList: key.opensInputModeList ? inputModeList : nil, acceptsPress: acceptsKeyPress )"))
    }

    // MARK: - 조립 지점 (4·6절)

    @Test("★ 조립 지점 — 판 누름은 동기로 적고, 키 누름은 닿을 때 판정에 묻는다")
    func controllerWiresGuard() throws {
        let code = try Self.controller()
        #expect(code.contains("onPanelTap: { [weak self] in self?.recordPanelTap() },"), "미루지 않는다 — 둘째 누름의 히트 테스트가 자리를 덮기 전에")
        #expect(code.contains("acceptsKeyPress: { [weak self] location in self?.acceptsKeyPress(at: location) ?? true },"))
        let record = try Self.block("private func recordPanelTap() {", in: code)
        #expect(record.contains("(view as? ClickableInputView)?.lastTouchLocation"))
        #expect(record.contains("panelTapKeyGuard.recordPanelTap(at: ProcessInfo.processInfo.systemUptime,"))
        // 넘기는 자리 값도 본다 — 자리가 nil이면 판정이 '자리를 모름 = 받음'이 되어 거르기가 통째로 꺼지는데, 다른 시험은 모두 통과한다
        #expect(record.contains("location: touch.map { PanelTapKeyGuard.Location(x: $0.x, y: $0.y) })"), "판 누름 자리")
        let accepts = try Self.block("fileprivate func acceptsKeyPress(at location: CGPoint?) -> Bool {", in: code)
        #expect(accepts.contains("panelTapKeyGuard.acceptsKeyPress( at: ProcessInfo.processInfo.systemUptime,"))
        #expect(accepts.contains("location: location.map { PanelTapKeyGuard.Location(x: $0.x, y: $0.y) },"), "키 누름 자리")
        #expect(accepts.contains("assistiveTechnologyRunning: UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning"))
    }

    @Test("★ 나타날 때·사라질 때 판 누름을 잊는다 — 키보드를 내렸다 올린 직후의 키는 받는다")
    func controllerResetsGuard() throws {
        let code = try Self.controller()
        #expect(try Self.block("override func viewWillAppear(_ animated: Bool) {", in: code).contains("panelTapKeyGuard.reset()"))
        #expect(try Self.block("override func viewDidDisappear(_ animated: Bool) {", in: code).contains("panelTapKeyGuard.reset()"))
    }

    @Test("★ 입력 뷰 히트 테스트는 자리를 적기만 하고 결과는 그대로 돌려준다 — 인식기를 더하지 않는다")
    func inputViewRecordsHitPoint() throws {
        let code = try Self.controller()
        let hitTest = try Self.block("override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {", in: code)
        #expect(hitTest == " if event?.type == .touches { lastTouchLocation = convert(point, to: nil) } return super.hitTest(point, with: event) ")
        let inputView = try Self.block("private final class ClickableInputView: UIInputView, UIInputViewAudioFeedback {", in: code)
        #expect(!inputView.contains("addGestureRecognizer"))
    }

    @Test("★ 숫자 패드 지구본 단추도 막는다 — 버린 터치는 시작·움직임·끝·취소 어느 것도 단추에 넘기지 않는다")
    func globeButtonIsGuarded() throws {
        let code = try Self.controller()
        let make = try Self.block("func makeUIView(context: Context) -> UIButton {", in: code)
        #expect(make.contains("let button = GuardedInputModeButton(type: .system)"))
        // 판정 클로저가 늘 참이 되면 지구본 단추만 조용히 안 걸러진다 — 키캡과 같은 판정에 닿은 자리를 그대로 넘기는지 본다
        #expect(make.contains("button.acceptsPress = { [weak controller] location in (controller as? KeyboardViewController)?.acceptsKeyPress(at: location) ?? true }"),
                "지구본 단추 판정")
        #expect(Self.count("acceptsPress =", in: code) == 1, "판정 클로저를 다른 곳에서 덮지 않는다")
        let button = try Self.block("private final class GuardedInputModeButton: UIButton {", in: code)
        #expect(button.contains("guard acceptsPress?(touch.location(in: nil)) ?? true else { refused.insert(ObjectIdentifier(touch)) return false }"))
        #expect(button.contains("guard !passed.isEmpty else { return } super.touchesBegan(passed, with: event)"))
        #expect(button.contains("let passed = touches.filter { !refused.contains(ObjectIdentifier($0)) } guard !passed.isEmpty else { return } super.touchesMoved(passed, with: event)"))
        #expect(button.contains("let passed = forgetting(touches) guard !passed.isEmpty else { return } super.touchesEnded(passed, with: event)"))
        #expect(button.contains("let passed = forgetting(touches) guard !passed.isEmpty else { return } super.touchesCancelled(passed, with: event)"))
        #expect(Self.count("super.touches", in: button) == 4, "넘기는 곳은 거른 뒤 넷뿐")
    }
}
