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
        // 칩 확인(v1.6.0)도 같은 한 곳을 지난다
        #expect(try Self.block("fileprivate func cursorCheckDocumentIdentifier() -> UUID? {") == " documentIdentifier ")
    }

    @Test("★ 칩 확인을 일찍 끝내는 자리 — 판 열기, 커서 도구, 도구, 구절 배지, 한영과 123. 빠지면 확인 중에 연 판의 칸 누름이 무시되거나 커서가 확인과 엇갈린다")
    func cursorCheckFinishesEarly() throws {
        // 이모지 칩을 길게 눌러 여는 고르는 판 — 판정보다 먼저 끝내야 결론이 바꾼 문서로 다시 본다(4-4절 '판 열기')
        #expect(try Self.block("private func openEmojiAlternativesPanel(pressed: WordSuggestionCandidate) {")
            .hasPrefix(" cursorCheck.finishEarly() guard let viewState"))
        #expect(try Self.block("private func handleCursorMove(_ offset: Int, haptic: Bool = true) {")
            .hasPrefix(" cursorCheck.finishEarly() "))
        #expect(try Self.block("private func handleBibleBadgeTap() {").hasPrefix(" cursorCheck.finishEarly() "))
        #expect(try Self.block("private func handleToolTap(_ tool: ToolbarTool) {")
            .hasPrefix(" if tool != .dismiss { cursorCheck.finishEarly() } "))
        #expect(try Self.block("private func handle(_ event: KeyEvent) {")
            .contains("case .toggleLanguage, .symbols, .symbolsAlternate: cursorCheck.finishEarly()"))
    }

    @Test("★ 칸을 옮길 때의 차례 — 읽고, 문서와 맞추고, 새 칸의 규칙을 건 뒤에 자동 대문자를 푼다. 어긋나면 이메일 칸으로 들어갈 때 대문자 자판이 스친다")
    func fieldTraitsOrder() throws {
        // 칩 확인 중(v1.6.0)의 알림은 확인 장치만 받는다 — 그 밖에는 전과 같이 칸을 따라간다
        #expect(try Self.block("override func textDidChange(_ textInput: UITextInput?) {")
            == " super.textDidChange(textInput) guard cursorCheck.textChanged() != .consumed else { return } followField() ")
        #expect(try Self.block("private func followField() {")
            == " readFieldTraits(isAppearing: false) inputController?.syncWithDocument(documentTail: documentTailForSync)"
            + " applyFieldTraits(force: false) inputController?.holdsAutoCapitalization = fieldTraits.isWaiting refreshLayout() updateSuggestionBar()"
            + " cursorCheck.fieldSettled(isWaitingForField: fieldTraits.isWaiting) ")
        // 새로 뜰 때는 기다리지 않는다 — 문서를 읽기 전에 부른다
        #expect(try Self.block("override func viewWillAppear(_ animated: Bool) {")
            .contains("readFieldTraits(isAppearing: true) inputController?.syncWithDocument(documentTail: documentTailForSync)"))
    }

    @Test("★ 칸 정보 읽기 — 새 칸인지는 문서 번호로 안다. 다 오면 타이머를 거두고, 새로 뜨면 자동 대문자 멈춤을 푼다")
    func readsFieldTraits() throws {
        #expect(try Self.block("private func readFieldTraits(isAppearing: Bool) {")
            == " let proxy = textDocumentProxy"
            + " fieldTraits.update(FieldTraits(kind: proxy.keyboardType, returnKey: proxy.returnKeyType, capitalization: proxy.autocapitalizationType,"
            + " autocorrection: proxy.autocorrectionType, isSecure: proxy.isSecureTextEntry == true),"
            + " hasDocument: documentIdentifier != nil, isAppearing: isAppearing)"
            + " if fieldTraits.isWaiting { inputController?.holdsAutoCapitalization = true scheduleFieldTraitsWaitLimit() }"
            + " else { fieldTraitsWaitTask?.cancel() fieldTraitsWaitTask = nil if isAppearing { inputController?.holdsAutoCapitalization = false } } ")
    }

    @Test("★ 화면에 거는 칸 정보는 앱이 준 값이 아니라 보여 줄 값이다 — 앱 값을 바로 쓰면 칸 사이에 일반 칸 모양이 스친다")
    func appliesShownTraits() throws {
        let body = try Self.block("private func applyFieldTraits(force: Bool) {")
        #expect(body.contains("let shown = fieldTraits.shown let keyboardType = shown.kind ?? .default let returnKeyType = shown.returnKey ?? .default let autocapitalizationType = shown.capitalization ?? .sentences "))
        #expect(body.contains("returnKeyIsDefault = shown.returnKey == .default "))
        #expect(body.contains("autocorrectionDisabled: shown.autocorrection == .no)"))
        #expect(body.contains("Self.startLanguageField(for: shown.kind)"))
        // 칸 모양이 같으면 여기서 돌아간다 — `FieldTraitsTrackerTests`의 흉내도 이것을 따른다
        #expect(body.contains("guard force || signature != appliedFieldSignature else { return } appliedFieldSignature = signature "))
        // 앱 값을 바로 읽는 자리는 학습을 막는 칸 종류 하나다
        #expect(body.components(separatedBy: "textDocumentProxy").count == 2)
        #expect(body.contains("textContentType: textDocumentProxy.textContentType?.rawValue"))
    }

    @Test("★ 기다림의 끝 — 시간이 다 되면 그만두고, 키보드가 내려가면 거두고, 내려간 뒤에는 아무 일도 하지 않는다")
    func fieldTraitsWaitEnds() throws {
        #expect(try Self.block("private func scheduleFieldTraitsWaitLimit() {")
            == " guard fieldTraitsWaitTask == nil else { return } fieldTraitsWaitTask = Task { [weak self] in"
            + " try? await Task.sleep(for: FieldTraitsWait.limit) guard !Task.isCancelled, let self else { return }"
            + " self.fieldTraitsWaitTask = nil guard self.view.window != nil else { return } self.fieldTraits.stopWaiting() self.followField() } ")
        #expect(try Self.block("override func viewWillDisappear(_ animated: Bool) {").contains("fieldTraitsWaitTask?.cancel() fieldTraitsWaitTask = nil "))
    }

    @Test("★ 비밀번호 칸 판정은 한 곳이다 — 앱 값을 바로 읽으면 칸을 옮기는 사이에 확대 미리보기와 문서 읽기가 풀린다")
    func secureFieldHasOneSource() throws {
        let code = try Self.controller()
        #expect(code.contains("fileprivate var isSecureField: Bool { textDocumentProxy.isSecureTextEntry == true || fieldTraits.shown.isSecure }"))
        // 앱 값을 읽는 곳은 위 판정과 `readFieldTraits` 둘뿐이다 — 어떤 이름의 프록시로 읽든 센다
        #expect(code.components(separatedBy: ".isSecureTextEntry").count == 3)
        #expect(code.contains("settings.showsKeyPreview && !isSecureField "))
        #expect(code.contains("guard let self, !self.isSecureField, LearningFieldGate.allowsLearning("))
        #expect(code.contains("private var documentTailForSync: String? { guard !isSecureField else { return nil } return textDocumentProxy.documentContextBeforeInput }"))
        #expect(code.contains("var documentContextBeforeInput: String? { guard let controller, !controller.isSecureField else { return nil } return controller.textDocumentProxy.documentContextBeforeInput }"))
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

    @Test("★ 한글 추천단어 탭은 표시 때의 낱말을 칩 확인과 넣기에 함께 넘긴다 — 빠지면 칩과 글자 키를 함께 눌러 글자가 먼저 들어갈 때 친 글자가 추천단어에 묻힌다")
    func koreanWordTapCarriesShownRun() throws {
        let body = try Self.block("private func handleWordTap(_ candidate: WordSuggestionCandidate) {")
        #expect(body.contains("guard let hangulRun = candidate.hangulRun else { updateSuggestionBar() return }"))
        #expect(body.contains("replaceAfterCursorCheck(.word(candidate.insertionText, typedRun: hangulRun))"))
        #expect(body.contains("completeWord(candidate.insertionText, expectingRun: hangulRun) == true else { self.updateSuggestionBar() return }"))
    }

    @Test("★ 채움글 찾기 개수 — 후보 줄을 다 낸 뒤 도구 줄이 보이는지와 함께 센다. 빠지면 아이콘에 개수가 안 붙거나 추천단어가 떠 있는 동안에도 찾는다")
    func snippetSearchCountIsWired() throws {
        let bar = try Self.block("private func updateSuggestionBar(userEdited: Bool = false, documentContextKnown: Bool = true) {")
        #expect(bar.hasSuffix(" updateVisibleTools() updateSnippetSearchCount(toolRowVisible: snippet == nil && chip == nil && candidates.isEmpty, secure: secure, hasSelection: hasSelection) "))
        let body = try Self.block("private func updateSnippetSearchCount(toolRowVisible: Bool, secure: Bool, hasSelection: Bool) {")
        #expect(body.contains("let toolShown = viewState.toolPages.contains { $0.contains(.snippetSearch) }"))
        #expect(body.contains("isToolInRow: toolShown && toolRowVisible, isSecureTextEntry: secure, isSnippetsEnabled: settings.snippetsEnabled, hasSelectedText: hasSelection, isHeldAfterInsertion: inputController.holdsSnippetsAfterInsertion) { snippetSearchCountScheduler?.cancel() }"))
        #expect(body.contains("} else if viewState.snippetSearchPanel == nil, let catalog = snippetSearchCatalog {"))
        #expect(body.contains("let count = snippetSearchCountScheduler?.result if viewState.snippetSearchCount != count { viewState.snippetSearchCount = count }"))
    }

    @Test("★ 커서 도구 직후 채움글 찾기 개수는 앞 값을 두지 않는다 — 두면 수는 보이는데 누르면 훑어보기다(검증 2026-12-21). 이모지 배지는 그대로 앞 값을 둔다")
    func snippetSearchCountDropsAfterCursorMove() throws {
        let body = try Self.block("private func updateSnippetSearchCount(toolRowVisible: Bool, secure: Bool, hasSelection: Bool) {")
        #expect(!body.contains("nextBadgeCount") && !body.contains("documentContextKnown"))
        let bar = try Self.block("private func updateSuggestionBar(userEdited: Bool = false, documentContextKnown: Bool = true) {")
        #expect(bar.contains("previous: viewState.emojiBadgeCount, isContextKnown: documentContextKnown"))
    }

    @Test("★ 세는 꼬리 = 누를 때 찾는 꼬리 — 예약과 만료 확인 모두 확정했다면 될 꼬리(`SnippetSearchToolBadge.tail(of:)`)로, 누름은 확정한 뒤 꼬리로. 갈리면 48자 경계에서 수가 하나 다르다")
    func snippetSearchCountUsesTapTail() throws {
        let body = try Self.block("private func updateSnippetSearchCount(toolRowVisible: Bool, secure: Bool, hasSelection: Bool) {")
        #expect(body.contains("schedule(tail: SnippetSearchToolBadge.tail(of: inputController))"))
        #expect(!body.contains("textTail"))
        let maker = try Self.block("private func snippetSearchCountSchedulerMakingIfNeeded(catalog: SnippetSearchCatalog) -> TailSearchScheduler<SnippetSearchTail, Int> {")
        #expect(maker.contains("return tail == SnippetSearchToolBadge.tail(of: inputController)"))
        #expect(!maker.contains("textTail"))
        let tap = try Self.block("private func handleSnippetSearchToolTap() {")
        #expect(tap.contains("inputController.commitComposition() let action = SnippetSearchGate.toolTap("))
        #expect(tap.contains("tail: inputController.textTail, tailIsTruncated: inputController.textTailIsTruncated,"))
    }

    @Test("★ 채움글 찾기 개수는 키 입력 경로에서 찾지 않는다 — 예약 안에서만 센다")
    func snippetSearchCountIsScheduled() throws {
        let body = try Self.block("private func updateSnippetSearchCount(toolRowVisible: Bool, secure: Bool, hasSelection: Bool) {")
        #expect(!body.contains("SnippetSearcher") && !body.contains("SnippetSearchToolBadge.count("))
        let code = try Self.controller()
        // 세는 곳은 예약의 찾기 하나뿐이다
        #expect(code.components(separatedBy: "SnippetSearchToolBadge.count(").count == 2)
        #expect(code.contains("search: { tail in SnippetSearchToolBadge.count(for: tail, in: catalog) },"))
        #expect(!code.contains("SnippetSearcher.search("))
    }

    @Test("★ 채움글 찾기 개수 예약을 놓는 자리 — 재료를 다시 만들 때와 키보드가 내려갈 때. 빠지면 옛 재료로 센 수가 남는다")
    func snippetSearchCountSchedulerIsReleased() throws {
        #expect(try Self.block("private func rebuildSnippetMatcher() {")
            .contains("closeSnippetSearchPanel() snippetSearchCatalog = nil snippetSearchCountScheduler?.cancel() snippetSearchCountScheduler = nil guard settings.snippetsEnabled else {"))
        #expect(try Self.block("override func viewWillDisappear(_ animated: Bool) {")
            .contains("bibleSearchScheduler?.cancel() snippetSearchCountScheduler?.cancel()"))
    }

    @Test("★ 한글 학습은 막는 칸을 거른 뒤 학습 판정(WordLearningGate)이 '배움'일 때만 배운다 — 빠지면 추천단어를 꺼도 첫 낱말 뒤 엔진이 되살아난다(2026-12-21)")
    func hangulLearningUsesGate() throws {
        let body = try Self.block("controller.onWordCommitted = { [weak self] word in")
        #expect(body.contains("guard let self, !self.isSecureField, LearningFieldGate.allowsLearning(textContentType: self.textDocumentProxy.textContentType?.rawValue, isEmailOrURLField: self.englishFieldTraits.isEmailOrURL), self.wordLearningStep() == .learn else { return } self.suggestionEngine?.learn(word: word)"))
    }

    @Test("영어 학습도 같은 학습 판정을 지난다 — 앞의 영어 게이트(추천단어 켜짐 포함)와 사전 거름은 그대로 먼저")
    func latinLearningUsesGate() throws {
        let body = try Self.block("controller.onLatinWordCommitted = { [weak self] run in")
        #expect(body.contains("settingEnabled: self.settings.allowsEnglishSuggestions(isSecureTextEntry: secure))"))
        #expect(body.contains("guard engine.isLatinLearningCandidate(run: run), self.wordLearningStep() == .learn else { return } engine.learnLatin(run: run)"))
    }

    @Test("★ 학습 판정에 걸어 둔 설정과 같은 번에 새로 읽은 설정의 '추천단어'를 함께 넘긴다 — 읽기는 한 번, 엔진은 '다시 만듦'일 때만 만든다")
    func wordLearningStepReadsOnce() throws {
        let body = try Self.block("private func wordLearningStep() -> WordLearningGate.Step {")
        #expect(body.components(separatedBy: "settingsRepository.load()").count == 2)
        #expect(body.contains("suggestionsEnabled: settings.suggestionsEnabled, latestSuggestionsEnabled: latest.suggestionsEnabled, appliedResetToken: appliedLearningResetToken, latestResetToken: latest.learningResetToken)"))
        #expect(body.contains("if case .rebuildEngineDroppingWord(let token) = step { rebuildSuggestionEngine(token: token) } return step"))
        #expect(body.components(separatedBy: "rebuildSuggestionEngine(").count == 2)
    }

    // 추천단어 줄은 '엔진이 있느냐'(`suggestionEngine != nil`)로 정해진다 — 엔진을 만드는 곳이 모두 '추천단어 켜짐' 뒤에 있어야
    // 꺼 둔 사용자에게 추천단어가 되살아나지 않는다. 검증자 시험(docs/v1.6.0/release/verify-suggestions-toggle-fix-tests)을 옮겼다

    @Test("★ 한글 추천 엔진을 만드는 곳은 다시 만드는 함수 하나, 버리는 곳은 설정 재반영의 꺼짐 처리 하나 — 다른 곳에서 만들기 시작하면 꺼짐 검사를 건너뛴다")
    func suggestionEngineAssignedOnlyInKnownPlaces() throws {
        let code = try Self.controller()
        #expect(code.components(separatedBy: "suggestionEngine = SuggestionEngine(").count == 2)
        #expect(code.components(separatedBy: " suggestionEngine = nil").count == 2)
    }

    @Test("★ 다시 만드는 함수를 부르는 곳은 설정 재반영('추천단어 켜짐' 검사 뒤)과 학습 판정('다시 만듦'일 때)뿐이다 — 재반영의 켜짐 검사가 빠지면 꺼 둔 채 엔진이 생긴다")
    func suggestionEngineRebuiltOnlyBehindGates() throws {
        let code = try Self.controller()
        // 정의 1 + 재반영 1 + 학습 판정 1
        #expect(code.components(separatedBy: "rebuildSuggestionEngine(token:").count == 4)
        let ifNeeded = try Self.block("private func rebuildSuggestionEngineIfNeeded() {")
        #expect(ifNeeded.contains("guard settings.suggestionsEnabled else { suggestionEngine = nil return }"))
        let guardRange = try #require(ifNeeded.range(of: "guard settings.suggestionsEnabled else"))
        let rebuildRange = try #require(ifNeeded.range(of: "rebuildSuggestionEngine(token:"))
        #expect(guardRange.lowerBound < rebuildRange.lowerBound, "만드는 줄은 켜짐 검사 뒤에 있다")
    }

    // MARK: 구절 찾기 판 낱말 칩 (v1.6.0, PDR `bible-search-word-chips.md`)

    @Test("★ 구절 줄 누름은 판정 하나(BibleSearchRowTap)를 지난다 — 판이 열려 있고 지금 목록의 줄일 때만, 넣기는 insertSearched 한 줄. 빠지면 앞쪽 낱말 줄을 빨리 두 번 눌러 두 번 들어간다")
    func bibleRowTapGoesThroughDecision() throws {
        let body = try Self.block("private func handleBibleRowTap(_ row: BibleSearchRow) {")
        #expect(body.contains("guard !cursorCheck.isBusy, let viewState, let inputController else { return }"))
        #expect(body.contains("let insertion = BibleSearchRowTap.insertion( row: row, isPanelOpen: viewState.showsBibleSearchPanel && viewState.bibleSearchPanelContent == .results,"
            + " rows: viewState.bibleSearchRows, first: bibleSearchResult, choices: viewState.bibleSearchWordChips,"
            + " prefixEnabled: settings.bibleSnippetPrefixEnabled, tail: inputController.textTail,"
            + " hasSelectedText: !isSecureField && inputController.hasSelectedText,"
            + " isHeldAfterInsertion: inputController.holdsSnippetsAfterInsertion)"))
        #expect(body.contains("guard insertion != .none else {"))
        // 판을 닫은 뒤에 넣는다 — 첫 누름이 판을 닫아 둘째 누름이 판정에서 걸린다
        // 글 순서만 보면 닫기를 넣기 함수 안(`defer` 등)으로 옮겨도 통과한다 — 닫기는 한 번뿐이고, 넣기 함수를 만들기 **앞**에서 바로 부른다
        #expect(body.components(separatedBy: "closeBibleSearchPanel()").count == 2, "닫기는 한 곳")
        #expect(body.contains("playToolbarHaptic() closeBibleSearchPanel() let commit: () -> Void = {"))
        let close = try #require(body.range(of: "closeBibleSearchPanel()"))
        let commitStart = try #require(body.range(of: "let commit: () -> Void = {"))
        let insert = try #require(body.range(of: "inputController.insertSearched(insertion)"))
        #expect(close.lowerBound < commitStart.lowerBound && commitStart.lowerBound < insert.lowerBound)
        // 지우는 길만 칩 확인
        #expect(body.contains("if case .replace(let suggestion) = insertion { replaceAfterCursorCheck(.snippet(suggestion), commit: commit) } else { commit() }"))
        #expect(!body.contains("insertSnippet("), "넣기는 insertSearched 한 줄")
    }

    @Test("★ 낱말 수는 판을 열 때 센다 — 결과 판을 연 뒤, 칩은 비운 채로 시작. 도구 아이콘 수의 예약에는 덧붙이지 않는다")
    func bibleWordCountStartsOnOpen() throws {
        let open = try Self.block("private func openBibleSearchPanel() {")
        #expect(open.contains("viewState.bibleSearchWordChips = nil"))
        #expect(open.hasSuffix("viewState.showsBibleSearchPanel = true startBibleWordCount(first: result) "))
        let start = try Self.block("private func startBibleWordCount(first: BibleSearchResult) {")
        #expect(start.contains("tail: inputController.textTail, isTruncated: inputController.textTailIsTruncated, first: first,"))
        #expect(start.contains("(self?.viewState?.showsBibleSearchPanel == true && self?.viewState?.bibleSearchPanelContent == .results, self?.bibleSearchResult?.typedText)"))
        #expect(start.contains("deliver: { [weak self] choices in self?.viewState?.bibleSearchWordChips = choices }"))
        // 세기는 여기서만 시작한다 — 손이 멈출 때마다 세지 않는다
        #expect(try Self.controller().components(separatedBy: "startBibleWordCount(").count == 3, "정의 하나와 부르는 곳 하나")
        #expect(try Self.controller().components(separatedBy: " counter.start( tail:").count == 2, "채움글 찾기 판의 세기(snippetWordCounter)는 따로 센다")
    }

    @Test("★ 판을 닫으면 세기를 멈추고 칩을 비운다 — 닫는 길이 모두 지나는 한 곳에서. 안내 판을 열 때도")
    func bibleWordCountCancelledOnClose() throws {
        let close = try Self.block("private func closeBibleSearchPanel() {")
        #expect(close.contains("bibleWordCounter?.cancel()"))
        #expect(close.contains("viewState.bibleSearchWordChips = nil"))
        let message = try Self.block("private func openBibleMessagePanel(_ content: BibleSearchPanelContent) {")
        #expect(message.contains("bibleWordCounter?.cancel()"))
        #expect(message.contains("viewState.bibleSearchWordChips = nil"))
    }

    @Test("★ 낱말 칩 일은 0.4초 거르기를 지나 접기 판정 한 벌로 — 낱말이 바뀔 때만 목록·형광펜을 바꿔 끼운다, 결과 판이 열려 있을 때만")
    func bibleWordActionGoesThroughFold() throws {
        let body = try Self.block("private func handleBibleWordAction(_ action: SearchWordAction) {")
        #expect(body.hasPrefix(" let now = ProcessInfo.processInfo.systemUptime guard let viewState, viewState.showsBibleSearchPanel,"
            + " viewState.bibleSearchPanelContent == .results, let chips = viewState.bibleSearchWordChips,"
            + " SearchWordFold.accepts(action.input, fold: chips.fold, at: now), let next = chips.applying(action, at: now) else { return }"))
        #expect(body.contains("viewState.bibleSearchWordChips = next guard next.selectedIndex != chips.selectedIndex else { return }"
            + " viewState.bibleSearchQuery = next.selected.word viewState.bibleSearchRows = bibleRows(for: next.selected.matches)"))
        #expect(try Self.controller().contains("onBibleWordAction: { [weak self] action in DispatchQueue.main.async { self?.handleBibleWordAction(action) } },"))
    }

    @Test("★ 펼치고 접은 직후 0.4초는 두 판의 누름을 버린다 — 목록 줄, 책 칩, 종류 칩, 낱말 칩, 접힌 칩. '돌아가기'는 거르지 않는다")
    func foldGateCoversEveryPanelTap() throws {
        let gate = try Self.block("private func acceptsSearchPanelInput(_ input: SearchPanelInput, fold: SearchWordFold?) -> Bool {")
        #expect(gate == " SearchWordFold.accepts(input, fold: fold, at: ProcessInfo.processInfo.systemUptime) ")
        // 목록 줄 — 넣기 판정보다 먼저(판정이 판을 닫거나 후보를 다시 낼 수 있다)
        for (opening, line, decision) in [
            ("private func handleBibleRowTap(_ row: BibleSearchRow) {",
             "guard acceptsSearchPanelInput(.tap, fold: viewState.bibleSearchWordChips?.fold) else { return }", "BibleSearchRowTap.insertion("),
            ("private func handleSnippetSearchRowTap(_ id: SnippetSearchItemID) {",
             "guard acceptsSearchPanelInput(.tap, fold: viewState.snippetSearchPanel?.wordChoices?.fold) else { return }", "SnippetSearchGate.rowTap("),
        ] {
            let body = try Self.block(opening)
            let guardLine = try #require(body.range(of: line), "\(opening)")
            #expect(guardLine.upperBound <= (try #require(body.range(of: decision))).lowerBound, "\(opening)")
        }
        // 종류 칩 — 누름만 거르고 VoiceOver 쓸기는 지나간다(판정이 입력 종류를 본다)
        let select = try Self.block("private func handleSnippetSearchSelect(_ scope: SnippetSearchScope, input: SearchPanelInput) {")
        #expect(select.hasPrefix(" guard let viewState, let panel = viewState.snippetSearchPanel, acceptsSearchPanelInput(input, fold: panel.wordChoices?.fold) else { return }"))
        #expect(try Self.controller().contains("onSnippetSearchSelect: { [weak self] scope, input in DispatchQueue.main.async { self?.handleSnippetSearchSelect(scope, input: input) } },"))
        // 거르는 곳은 셋(정의 하나 + 목록 줄 둘 + 종류 칩) — 닫기('돌아가기')·도구 누름은 지나지 않는다
        #expect(try Self.controller().components(separatedBy: "acceptsSearchPanelInput(").count - 1 == 4)
        for opening in ["private func handleSnippetSearchClose() {", "private func handleBibleBadgeTap() {"] {
            #expect(!(try Self.block(opening)).contains("SearchWordFold"), "\(opening)")
        }
    }

    /// 판 뷰 소스(줄 주석을 떼고 빈칸을 하나로) — 책 칩은 구절 판이 스스로 고르므로 거르기도 판 안에 있다
    private static func source(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/KeyboardUI/\(name)").standardizedFileURL
        return try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n")
            .map { line in line.range(of: "//").map { line[..<$0.lowerBound] } ?? line }
            .joined(separator: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    @Test("★ 구절 판의 책 칩도 같은 시계로 거른다 — 칩 누름은 .tap, VoiceOver 쓸기와 '전체 보기'는 .adjust")
    func bookChipGateInPanel() throws {
        let panel = try Self.source("BibleSearchPanelView.swift")
        #expect(panel.contains("onSelectBook: { book, input in guard SearchWordFold.accepts(input, fold: wordChips?.fold, at: ProcessInfo.processInfo.systemUptime)"
            + " else { return } bookPick = BibleBookPick(book: book, word: wordChips?.selectedIndex) }"))
        // 낱말이 실제로 바뀔 때만 고른 책을 지운다 — 판정은 `BibleBookPick`(시험 `BibleBookWordTests`), 판은 낱말 번호를 따라간다
        #expect(panel.contains(".onChange(of: wordChips?.selectedIndex) { old, new in bookPick = bookPick.following(from: old, to: new) }"))
        #expect(panel.contains("guard let book = bookPick.shown(word: wordChips?.selectedIndex)"))
        let row = try Self.source("BibleSearchChipRow.swift")
        #expect(row.contains("onSelectBook(filter.book, .tap)"))
        #expect(row.contains("onSelectBook(next.book, .adjust)") && row.contains("onSelectBook(nil, .adjust)"))
        let chips = try Self.source("SnippetSearchPanelView.swift")
        #expect(chips.contains("onSelect(filter.scope, .tap)") && chips.contains("onSelect(scope, .adjust)"))
    }

    @Test("★ 펼쳤나는 낱말 칩 값 안에만 있다 — 판을 닫았다 열면 늘 접혀 있다(호스트가 다시 쓰여도 뷰에 남는 것이 없다)")
    func foldLivesInValue() throws {
        #expect(!(try Self.source("SearchWordFoldChips.swift")).contains("@State"))
        #expect(!(try Self.source("SnippetSearchPanelView.swift")).contains("@State"))
        let panel = try Self.source("BibleSearchPanelView.swift")
        #expect(panel.components(separatedBy: "@State").count - 1 == 1, "고른 책과 그때의 낱말 번호(`BibleBookPick`) 하나뿐")
        #expect(!panel.contains("@State private var isExpanded") && !panel.contains("@State private var fold"))
    }

    // MARK: 채움글 찾기 판 낱말 칩 (v1.6.0, PDR `snippet-search-tool.md` '2026-12-22 개정 — 낱말마다 고르는 칩')

    @Test("★ 채움글 찾기 줄 누름은 판정(SnippetSearchGate.rowTap)에 꼬리·선택 영역·보류를 넘긴다 — 빠지면 앞쪽 낱말 줄이 선택 영역을 덮거나 방금 넣은 채움글 뒤에 붙는다")
    func snippetRowTapPassesContext() throws {
        let body = try Self.block("private func handleSnippetSearchRowTap(_ id: SnippetSearchItemID) {")
        #expect(body.contains("guard !cursorCheck.isBusy, let viewState, let inputController else { return }"))
        #expect(body.contains("let insertion = SnippetSearchGate.rowTap( id, panel: viewState.snippetSearchPanel, tail: inputController.textTail,"
            + " hasSelectedText: !isSecureField && inputController.hasSelectedText,"
            + " isHeldAfterInsertion: inputController.holdsSnippetsAfterInsertion)"))
        // 글 순서만 보면 닫기를 넣기 함수 안(`defer` 등)으로 옮겨도 통과한다 — 닫기는 한 번뿐이고, 넣기 함수를 만들기 **앞**에서 바로 부른다
        #expect(body.components(separatedBy: "closeSnippetSearchPanel()").count == 2, "닫기는 한 곳")
        #expect(body.contains("playToolbarHaptic() closeSnippetSearchPanel() let commit: () -> Void = {"))
        let close = try #require(body.range(of: "closeSnippetSearchPanel()"))
        let commitStart = try #require(body.range(of: "let commit: () -> Void = {"))
        let insert = try #require(body.range(of: "inputController.insertSearched(insertion)"))
        #expect(close.lowerBound < commitStart.lowerBound && commitStart.lowerBound < insert.lowerBound)
        // 지우는 줄만 칩 확인 — 앞쪽 낱말 줄(.insert)은 바로 넣는다
        #expect(body.contains("if case .replace(let suggestion) = insertion { replaceAfterCursorCheck(.snippet(suggestion), commit: commit) } else { commit() }"))
    }

    @Test("★ 채움글 낱말 수는 판을 열 때 한 번 센다 — 판을 연 뒤, 처음 목록은 그대로 두고 칩만 끼운다")
    func snippetWordCountStartsOnOpen() throws {
        let open = try Self.block("private func openSnippetSearchPanel(_ panel: SnippetSearchPanel) {")
        #expect(open.hasSuffix("viewState.snippetSearchPanel = panel UIAccessibility.post(notification: .announcement, argument: panel.announcement) startSnippetWordCount(panel) "))
        let start = try Self.block("private func startSnippetWordCount(_ panel: SnippetSearchPanel) {")
        #expect(start.contains("guard let first = panel.firstResult, let inputController else { snippetWordCounter.cancel() return }"))
        #expect(start.contains("tail: inputController.textTail, isTruncated: inputController.textTailIsTruncated, first: first, catalog: panel.catalog,"))
        #expect(start.contains("viewState.snippetSearchPanel = current.withWordChoices(choices)"))
        #expect(try Self.controller().components(separatedBy: "startSnippetWordCount(").count == 3, "정의 하나와 부르는 곳 하나")
        #expect(try Self.controller().components(separatedBy: "snippetWordCounter.start(").count == 2)
    }

    @Test("★ 채움글 찾기 판을 닫으면 세기를 멈춘다 — 판을 비우는 곳은 닫기 한 곳뿐")
    func snippetWordCountCancelledOnClose() throws {
        let close = try Self.block("private func closeSnippetSearchPanel() {")
        #expect(close.hasPrefix(" snippetWordCounter.cancel()"))
        #expect(try Self.controller().components(separatedBy: "snippetSearchPanel = nil").count == 2)
    }

    @Test("★ 채움글 낱말 칩 일도 0.4초 거르기를 지나 같은 판정으로 — 바뀐 판을 끼운다")
    func snippetWordActionGoesThroughFold() throws {
        let body = try Self.block("private func handleSnippetSearchWordAction(_ action: SearchWordAction) {")
        #expect(body.hasPrefix(" let now = ProcessInfo.processInfo.systemUptime guard let viewState, let current = viewState.snippetSearchPanel,"
            + " SearchWordFold.accepts(action.input, fold: current.wordChoices?.fold, at: now),"
            + " let panel = current.applyingWordAction(action, at: now) else { return }"))
        #expect(body.contains("viewState.snippetSearchPanel = panel"))
        #expect(try Self.controller().contains("onSnippetSearchWordAction: { [weak self] action in DispatchQueue.main.async { self?.handleSnippetSearchWordAction(action) } },"))
    }
}
