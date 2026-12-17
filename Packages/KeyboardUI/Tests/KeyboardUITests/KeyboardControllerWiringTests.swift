import Foundation
import Testing

/// 펼친 듀오의 배경·높이·배치가 **조립 지점**(`KeyboardViewController.swift`)에서 이어져 있는지 지킨다 — v1.6.0, PDR `duo-unfolded.md`.
///
/// 판정과 그림은 패키지 시험이 보지만, 그 값을 거는 줄은 UIKit이라 macOS 시험이 컴파일하지 않는다. 한 줄이 빠져도 나머지 시험은
/// 모두 통과하므로 **소스**를 읽는다(`ScrollToTopOptOutTests`와 같은 방식). 줄을 일부러 고쳤다면 여기도 함께 고친다.
struct KeyboardControllerWiringTests {

    /// 줄 주석을 떼고 빈칸을 하나로 줄인 소스 — 줄바꿈과 들여쓰기가 달라져도 같은 코드로 본다
    private static func controller() throws -> String {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../Keyboard/KeyboardViewController.swift").standardizedFileURL
        return try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n")
            .map { line in line.range(of: "//").map { line[..<$0.lowerBound] } ?? line }
            .joined(separator: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// `opening`(여는 중괄호로 끝나는 글)이 여는 묶음의 속. 그런 글이 하나뿐이어야 한다
    private static func block(_ opening: String) throws -> String {
        let code = try controller()
        try #require(code.components(separatedBy: opening).count == 2, "\(opening)")
        let start = try #require(code.range(of: opening)).upperBound
        var depth = 1
        return String(code[start...].prefix { character in
            if character == "{" { depth += 1 }
            if character == "}" { depth -= 1 }
            return depth > 0
        })
    }

    @Test("★ 배경을 다시 칠하는 열쇠에 펼침 여부와 '키만 테마 색'이 있다 — 없으면 띄운 채 접고 펴거나 켜고 꺼도 배경이 안 바뀐다")
    func backdropKeyHasUnfoldedAndKeysOnly() throws {
        let body = try Self.block("private func applyBackdropColor() {")
        #expect(body.contains("let unfolded = isUnfoldedPhone "))
        #expect(body.contains(#"let key = "\(settings.selectedThemeID)/\(settings.appearance)/\(style.rawValue)/\(unfolded)/\(settings.themeColorsKeysOnly)""#))
        #expect(try Self.block("override func viewWillLayoutSubviews() {").contains("applyBackdropColor()"))
    }

    @Test("★ 떠 있는 채 설정을 다시 읽으면 배경도 다시 칠한다 — 빠지면 테마, 모드, '키만 테마 색'을 바꿔도 입력 뷰의 색이 옛 값으로 남는다")
    func settingsReloadRepaintsBackdrop() throws {
        // 새 값을 모두 넣은 뒤, 조건문 밖의 마지막 줄이어야 한다
        #expect(try Self.block("private func reloadSettingsIfChanged() {").hasSuffix(" } applyBackdropColor() "))
        #expect(try Self.block("private func applySettingsLive() {").contains("reloadSettingsIfChanged()"))
    }

    @Test("★ SwiftUI 루트가 '키만 테마 색'을 받는다 — 처음 만들 때 빠지면 켜 둔 채 띄울 때 배경이 칠해지고, 다시 읽을 때 빠지면 켜도 안 바뀐다")
    func viewStateGetsKeysOnly() throws {
        let code = try Self.controller()
        #expect(code.contains("appearance: settings.appearance, themeColorsKeysOnly: settings.themeColorsKeysOnly, keyboardHeight: keyboardAreaHeight,"))
        #expect(try Self.block("private func reloadSettingsIfChanged() {")
            .contains("viewState.appearance = latest.appearance viewState.themeColorsKeysOnly = latest.themeColorsKeysOnly "))
    }

    @Test("★ SwiftUI 루트가 펼침 여부를 받는다 — 없으면 펼친 화면이 늘 네모다")
    func viewStateGetsUnfolded() throws {
        let body = try Self.block("private func applyBackdropColor() {")
        #expect(body.contains("if let viewState, viewState.isUnfoldedPhone != unfolded { viewState.isUnfoldedPhone = unfolded }"))
    }

    @Test("★ 입력 뷰의 색·모서리·불투명 여부를 모두 배경 모양에서 낸다 — 하나라도 빠지면 네모가 남거나 누름이 사라진다")
    func inputViewFollowsBackdrop() throws {
        let body = try Self.block("private func applyBackdropColor() {")
        #expect(body.contains("let backdrop = KeyboardBackdrop.style(isUnfoldedPhone: unfolded, themeID: spec.id, appearance: settings.appearance, keysOnly: settings.themeColorsKeysOnly)"))
        #expect(body.contains("let inputView = view as? ClickableInputView "))
        #expect(body.contains("inputView?.themeBackground = UIColor(backdrop.inputViewColor(theme: theme.keyboardBackground))"))
        #expect(body.contains("inputView?.backgroundCornerRadius = backdrop.cornerRadius "))
        #expect(body.contains("inputView?.isBackdropOpaque = backdrop.isOpaque "))
        #expect(body.contains("inputView?.backdrop = backdrop "))
        #expect(try Self.block("var backgroundCornerRadius: CGFloat = 0 {").contains("layer.cornerRadius = backgroundCornerRadius "))
    }

    @Test("★ 입력 뷰는 크기가 맞을 때만 칠하고(안 보이는 색은 작게 잡혀도), 네모로 빈틈없이 덮을 때만 불투명이라고 알린다")
    func opaqueOnlyWhenFilled() throws {
        let body = try Self.block("override func layoutSubviews() {")
        #expect(body.contains("let filled = sized || backdrop.fillsUndersizedInputView(height: bounds.height, preferredHeight: preferredHeight) "))
        #expect(body.contains("let wanted: UIColor = filled ? (themeBackground ?? .clear) : .clear if backgroundColor != wanted { backgroundColor = wanted } "))
        #expect(body.contains("let opaque = sized && isBackdropOpaque if isOpaque != opaque { isOpaque = opaque }"))
        // 시스템이 뷰를 크게 잡는 동안 — 안 보이는 색도 깔지 않는다
        #expect(body.contains("if KeyboardViewController.transparentAboveContent { paint = nil } else {"))
        #expect(try Self.controller().contains("static let transparentAboveContent = true "))
    }

    @Test("★ 등장 시작 표시 — viewWillAppear에서 화면을 보기 전에 켜고, viewDidAppear에서 한 번 더 켜고, viewDidDisappear에서 끈다")
    func appearanceFlag() throws {
        #expect(try Self.block("override func viewWillAppear(_ animated: Bool) {")
            .hasPrefix(" super.viewWillAppear(animated) hasBegunAppearing = true "))
        #expect(try Self.block("override func viewDidAppear(_ animated: Bool) {")
            .hasPrefix(" super.viewDidAppear(animated) hasBegunAppearing = true "))
        #expect(try Self.block("override func viewDidDisappear(_ animated: Bool) {").contains("hasBegunAppearing = false "))
        #expect(try Self.controller().components(separatedBy: "hasBegunAppearing = ").count == 5, "값을 정하는 줄은 처음 값까지 넷뿐이다")
    }

    @Test("★ 펼침과 펼친 화면을 기억한다 — 없으면 펼쳐서 뜰 때마다 높이와 한 손 키보드 배치가 흔들린다")
    func unfoldedIsRemembered() throws {
        let sync = try Self.block("private func syncUnfoldedPhone() {")
        #expect(sync.contains("if hasBegunAppearing, screenShortSide != nil { Self.lastKnownUnfoldedPhone = unfolded }"))
        #expect(sync.contains("Self.lastUnfoldedScreen = KeypadPlacementRule.rememberedUnfoldedScreen( current: keypadScreen, isUnfolded: unfolded, last: Self.lastUnfoldedScreen)"))
        #expect(try Self.block("override func viewWillLayoutSubviews() {").contains("syncUnfoldedPhone()"))
        #expect(try Self.block("private var isUnfoldedPhone: Bool {")
            .contains("hasBegunAppearing: hasBegunAppearing, lastKnown: Self.lastKnownUnfoldedPhone)"))

        let placement = try Self.block("private var keypadPlacement: KeypadPlacement {")
        #expect(placement.contains("placementScreen(current: keypadScreen, isUnfolded: isUnfoldedPhone, lastUnfolded: Self.lastUnfoldedScreen)"))
        #expect(placement.contains("screenShortSide: screen.shortSide, viewWidth: screen.viewWidth)"))
    }

    @Test("★ 펼친 화면의 자판 높이 — 펼침 여부를 넘기지 않으면 194가 소리 없이 216으로 돌아간다")
    func unfoldedHeight() throws {
        #expect(try Self.block("private var fullBaseHeight: CGFloat {")
            .contains("return CGFloat(KeypadPlacementRule.phoneBaseHeight(isUnfolded: isUnfoldedPhone))"))
    }

    @Test("★ 펼친 화면의 안전 여백 — 무시하지 않으면 내용이 9pt 위로 밀린다. 화면을 붙일 때도 첫 레이아웃 전에 맞춘다")
    func unfoldedSafeArea() throws {
        #expect(try Self.block("private func syncUnfoldedPhone() {").contains(
            "let regions: SafeAreaRegions = unfolded ? [] : .all if host.safeAreaRegions != regions { host.safeAreaRegions = regions }"))
        // 호스트를 정한 뒤, 강제 레이아웃 전이어야 한다
        #expect(try Self.block("private func installKeyboardView(state: KeyboardViewState) {")
            .contains("hostingController = host syncUnfoldedPhone() "))
    }

    @Test("★ 펼침 판정이 진짜 기기 이름을 읽는다 — 아이패드에서 쓰는 아이폰 전용 앱을 거른다")
    func readsDeviceModel() throws {
        #expect(try Self.block("private var isUnfoldedPhone: Bool {").contains(
            "isPhoneHardware(isPhoneIdiom: traitCollection.userInterfaceIdiom == .phone, deviceModel: UIDevice.current.model)"))
    }

    @Test("★ 그리는 폭만 지금 뷰에 맞춰 자른다 — 안 자르면 '넓게'의 양 끝 키가 화면 밖으로 나가고, 높이까지 자르면 뜰 때 흔들린다")
    func drawnWidthIsClamped() throws {
        let sync = try Self.block("private func syncKeypadPlacement() {")
        #expect(sync.contains("let placement = KeypadPlacementRule.drawnPlacement(keypadPlacement, isUnfolded: isUnfoldedPhone, viewWidth: Double(view.bounds.width)) "))
        #expect(sync.contains("viewState.keypadPlacement = placement "))
        #expect(try Self.block("private var keyboardBaseHeight: CGFloat {")
            .contains("KeypadPlacementRule.compactBaseHeight(for: keypadPlacement, fullHeight: Double(full))"))
    }

    @Test("★ 문서 번호는 안전한 읽기 한 곳으로만 읽는다 — 프록시에서 바로 읽으면 칸에 이어지지 않은 동안 키보드가 죽는다")
    func documentIdentifierIsReadSafely() throws {
        let code = try Self.controller()
        #expect(try Self.block("private var documentIdentifier: UUID? {")
            == " DocumentIdentifier.read(from: textDocumentProxy, getter: #selector(getter: UITextDocumentProxy.documentIdentifier)) ")
        // 점으로 읽는 자리는 위의 이름 확인(`#selector`) 하나뿐이다 — 어떤 이름의 프록시로 읽든 센다
        #expect(code.components(separatedBy: ".documentIdentifier").count == 2)
        #expect(code.contains("inputController.beginBackspaceHold(hold, documentIdentifier: documentIdentifier)"))
        #expect(code.contains("inputController.handleBackspaceRepeat(hold, phase: phase, documentIdentifier: documentIdentifier)"))
    }

    @Test("★ 숫자 패드 지구본 — 받은 키 글자색을 그림에 넣는다. 시스템 글자색이면 어두운 테마를 밝은 화면에 쓸 때 검게 묻힌다")
    func globeUsesGivenColor() throws {
        #expect(try Self.block("private func installKeyboardView(state: KeyboardViewState) {")
            .contains("inputModeSwitchButton: { [weak self] color in AnyView(InputModeSwitchButton(controller: self, color: color)) }"))
        #expect(try Self.block("func updateUIView(_ uiView: UIButton, context: Context) {").contains("uiView.tintColor = UIColor(color) "))
        let button = try Self.block("private struct InputModeSwitchButton: UIViewRepresentable {")
        #expect(!button.contains(".label"))
        // 시스템 키보드 목록을 여는 연결은 그대로다
        #expect(button.contains("button.addTarget(controller, action: #selector(UIInputViewController.handleInputModeList(from:with:)), for: .allTouchEvents)"))
    }
}
