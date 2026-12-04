import SwiftUI
import TadakDomain

/// 툴바 도구 미리보기 — **실물 툴바와 같은 가로 줄 두 개**(1페이지·2페이지)에서 on/off·순서·페이지를 함께 다룬다.
///
/// 사용자 요청(2026-09-14): 세로 `Toggle` 리스트 + `.onMove` 대신 가로 줄 하나. v1.5.0(2026-12-04, 사장님 결정)부터
/// 키보드 도구 행이 두 페이지라 줄도 둘이다 — 「순서 편집」 모드에서 같은 줄 안 자리 바꾸기와 **다른 줄로 옮기기**를 끌기로 한다.
///
/// 설계: `docs/design-reviews/toolbar-pages.md`(두 페이지) · `toolbar-order-ui.md`(★ 최종 결정 절) ·
/// `toolbar-order-ui-design.md`(치수·색·상태·접근성)
///
/// **KeyboardUI를 import하지 않는다.** 조립 지점(설정 앱)에서 스타일 상수를 미러링한다 — `MockKeyboardView.swift`와 같은 규율.
/// mirror: 아이콘 20pt medium (`KeyboardUI.KeyboardRootView.toolButton`). 나머지 치수는 이 화면 전용 설계다.
///
/// **저장은 TadakDomain 함수만 거친다** — `withEditedToolPages(first:second:)`(꺼져 숨은 구절 찾기의 자리·페이지를 지킨다)와
/// `withDefaultToolOrder()`. 식을 여기 두면 `swift test`가 닿지 않는다.
struct ToolbarOrderPreview: View {

    @Binding var settings: KeyboardSettings
    /// 오른쪽 위 "순서 편집" 버튼이 켜는 모드. 끌기는 **이 모드에서만** 붙는다.
    let isEditing: Bool
    /// ★ **여기서 못 끄는 도구를 눌렀다** — 조립 지점(`ToolbarTab`)이 토스트로 알린다(지금은 구절 찾기 하나).
    /// 토스트는 화면 전체에 얹히는 것이라 조립 지점의 몫이다.
    var onBlockedToggle: (ToolbarTool) -> Void = { _ in }

    /// 구절 찾기만 여기서 못 끄는 이유 — 화면(토스트)과 낭독(접근성 값)이 같은 말을 쓰게 한 곳에 둔다.
    /// 차이는 **구두점뿐**이다. VoiceOver는 `>`를 「보다 큼」으로 읽거나 건너뛰므로 낭독용은 쉼표로 끊는다.
    static let bibleSwitchHint = "채움글 > 성경에서 켜고 꺼요"
    static let bibleSwitchHintSpoken = "채움글, 성경에서 켜고 꺼요"

    /// 끌어 놓을 자리·두 줄 배치·칸 폭·놓을 자리 판정은 TadakDomain에 있다(`ToolbarPageEditorLayout.swift`) —
    /// 화면과 시험(`ToolbarPageEditorLayoutTests`)이 같은 함수를 부른다. 앱 타깃은 `swift test`가 닿지 않는다.
    private typealias Slot = ToolbarPageSlot
    private typealias Arrangement = ToolbarPageArrangement
    private typealias Layout = ToolbarPageEditorLayout

    /// 끌고 있는 도구, 그 칸의 가운데(컨테이너 좌표), 잡은 점과 칸 가운데의 차이, 놓을 자리.
    @State private var draggingTool: ToolbarTool?
    @State private var dragCenter: CGPoint = .zero
    @State private var grabOffset: CGSize = .zero
    @State private var dropSlot: Slot?

    /// **제스처가 살아 있는 동안에만 참. 취소돼도 반드시 거짓으로 돌아온다.**
    ///
    /// `onEnded`는 성공했을 때만 온다(애플 원문: *"To track state that must reset regardless of whether the gesture
    /// succeeds or is cancelled, use a @GestureState property."*). 전화·알림·잠금·회전, 또는 「완료」를 눌러
    /// 제스처가 떨어지면 `onEnded` 없이 끝난다 — 이것 없이는 끌던 칸이 확대된 채 굳는다.
    /// `onDisappear`·`isEditing` 감시로 때우지 않는다 — 이 신호 하나가 모든 취소 경로를 덮는다.
    @GestureState private var isDragActive = false

    /// 두 줄을 함께 담는 좌표계. **칸이 아니라 이 컨테이너를 기준으로 끌기를 잰다** — 컨테이너는 칸이 옮겨 가도 움직이지 않는다.
    /// (칸 자신의 좌표계로 재면 칸이 비킬 때 같은 손가락 위치가 다른 값으로 읽혀 자리가 왕복 떨렸다 — 2026-09-14 실기 보고)
    private static let containerSpace = "toolbar-order-pages"

    // MARK: 치수

    private enum Metrics {
        static let stripHeight: CGFloat = 56
        static let stripCorner: CGFloat = 14
        static let stripInset = CGFloat(Layout.stripInset)
        static let cellHeight: CGFloat = 44
        static let cellMaxWidth = CGFloat(Layout.cellMaxWidth)
        static let cellCorner: CGFloat = 12
        static let cellSpacing = CGFloat(Layout.cellSpacing)
        /// mirror: KeyboardRootView.toolButton — 실물 툴바와 같은 값
        static let iconSize: CGFloat = 20
        static let badgeDiameter: CGFloat = 16
        static let lockDiameter: CGFloat = 17
        static let labelTopSpacing: CGFloat = 6
        /// 1페이지 이름표 칸과 2페이지 줄 제목 사이
        static let sectionGap: CGFloat = 10
    }

    /// 이름표 두 줄이 들어갈 높이 — Dynamic Type을 따라 늘어난다(상수면 큰 글자에서 「왼… 오…」로 잘려 구분이 안 됐다)
    @ScaledMetric(relativeTo: .caption2) private var labelBoxHeight: CGFloat = 30
    /// 이름표 글자 크기 — `.caption2`(기본 11pt). 좁은 칸에서는 `labelScale`을 곱한다
    @ScaledMetric(relativeTo: .caption2) private var labelFontSize: CGFloat = 11
    /// 줄 제목(「1페이지」) 칸 높이
    @ScaledMetric(relativeTo: .footnote) private var titleHeight: CGFloat = 22

    // MARK: 배치

    /// 저장된 배치 — 줄마다 **보이는** 도구(꺼진 구절 찾기는 빠진다. 저장은 `withEditedToolPages`가 되살린다)
    private var savedArrangement: Arrangement {
        Arrangement(first: settings.toolsShownInOrderEditor(onSecondPage: false),
                    second: settings.toolsShownInOrderEditor(onSecondPage: true))
    }

    /// 지금 그릴 배치 — 끌기 중이면 놓을 자리에 넣은 가상 배치
    private var shownArrangement: Arrangement {
        guard let draggingTool, let dropSlot else { return savedArrangement }
        return savedArrangement.moving(draggingTool, to: dropSlot)
    }

    private var sectionHeight: CGFloat {
        titleHeight + Metrics.stripHeight + Metrics.labelTopSpacing + labelBoxHeight
    }
    private var totalHeight: CGFloat { sectionHeight * 2 + Metrics.sectionGap }
    private func sectionTop(onSecondPage: Bool) -> CGFloat { onSecondPage ? sectionHeight + Metrics.sectionGap : 0 }
    private func stripTop(onSecondPage: Bool) -> CGFloat { sectionTop(onSecondPage: onSecondPage) + titleHeight }
    private func cellCenterY(onSecondPage: Bool) -> CGFloat {
        stripTop(onSecondPage: onSecondPage) + Metrics.stripHeight / 2
    }
    /// 칸 가운데에서 이름표 가운데까지 — 두 줄이 같다
    private var labelDropFromCell: CGFloat {
        Metrics.stripHeight / 2 + Metrics.labelTopSpacing + labelBoxHeight / 2
    }
    /// 대상 줄을 가르는 높이 — 두 줄 가운데의 중간
    private var pageBoundaryY: CGFloat { (cellCenterY(onSecondPage: false) + cellCenterY(onSecondPage: true)) / 2 }

    /// 칸 폭 — 식은 TadakDomain `ToolbarPageEditorLayout.cellWidth`(두 줄 중 긴 쪽 칸 수, 84pt 상한)
    private func cellWidth(stripWidth: CGFloat, count: Int) -> CGFloat {
        CGFloat(Layout.cellWidth(stripWidth: Double(stripWidth), count: count))
    }

    /// 한 줄에 `count`칸을 가운데로 모았을 때 `index`번 칸의 가운데 x — 식은 TadakDomain
    private func cellCenterX(index: Int, count: Int, cellWidth: CGFloat, stripWidth: CGFloat) -> CGFloat {
        CGFloat(Layout.cellCenterX(index: index, count: count, cellWidth: Double(cellWidth), stripWidth: Double(stripWidth)))
    }

    private func slotCenter(_ slot: Slot, in arrangement: Arrangement, stripWidth: CGFloat) -> CGPoint {
        let width = cellWidth(stripWidth: stripWidth, count: arrangement.cellCount)
        let count = arrangement.tools(onSecondPage: slot.onSecondPage).count
        return CGPoint(x: cellCenterX(index: slot.index, count: count, cellWidth: width, stripWidth: stripWidth),
                       y: cellCenterY(onSecondPage: slot.onSecondPage))
    }

    // MARK: 본문

    var body: some View {
        GeometryReader { proxy in
            let stripWidth = proxy.size.width
            let shown = shownArrangement
            let width = cellWidth(stripWidth: stripWidth, count: shown.cellCount)
            let saved = savedArrangement
            ZStack(alignment: .topLeading) {
                pageBackground(onSecondPage: false, stripWidth: stripWidth, isEmpty: shown.first.isEmpty)
                pageBackground(onSecondPage: true, stripWidth: stripWidth, isEmpty: shown.second.isEmpty)
                // ★ 끌기 중에 이 `ForEach`의 순서를 바꾸지 않는다 — 저장된 배치 순서 그대로이고(저장은 손을 뗄 때 한 번),
                //   자리는 `.position`으로만 옮긴다. 순서를 바꾸면 칸 뷰가 다시 만들어져 진행 중인 제스처가 끊긴다.
                //   1페이지 다음 2페이지 순이라 VoiceOver도 그 순서로 읽는다.
                ForEach(saved.first + saved.second, id: \.self) { tool in
                    item(tool, in: shown, saved: saved, cellWidth: width, stripWidth: stripWidth)
                }
            }
            .frame(width: stripWidth, height: totalHeight, alignment: .topLeading)
            .coordinateSpace(name: Self.containerSpace)
        }
        .frame(height: totalHeight)
        .animation(.easeInOut(duration: 0.25), value: isEditing)
        // **취소 경로의 리셋 지점.** `@GestureState`는 성공·취소 모두 초기값으로 돌아오므로 false로 떨어질 때 함께 지운다.
        // 성공했을 때는 `onEnded`가 먼저 확정·정리하고, `resetDragState`는 멱등하다.
        .onChange(of: isDragActive) { _, active in
            if !active { resetDragState() }
        }
    }

    /// 줄 제목 + 줄 바탕. 빈 줄에는 안내 문구(끌어 넣을 자리가 보여야 한다)
    private func pageBackground(onSecondPage: Bool, stripWidth: CGFloat, isEmpty: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(onSecondPage ? "2페이지" : "1페이지")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.leading, 4)
                .frame(height: titleHeight, alignment: .leading)
                // 페이지는 각 칸의 접근성 값이 말한다 — 제목을 따로 읽히면 칸보다 먼저 두 번 나온다
                .accessibilityHidden(true)
            RoundedRectangle(cornerRadius: Metrics.stripCorner, style: .continuous)
                .fill(Color(.secondarySystemFill))
                .overlay {
                    RoundedRectangle(cornerRadius: Metrics.stripCorner, style: .continuous)
                        .fill(Color.accentColor.opacity(isEditing ? 0.10 : 0))
                }
                .overlay {
                    Text(isEditing ? "아이콘을 여기로 끌어 오세요" : "비어 있어요")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .opacity(isEmpty ? 1 : 0)
                        .accessibilityHidden(true)
                }
                .frame(width: stripWidth, height: Metrics.stripHeight)
        }
        .offset(y: sectionTop(onSecondPage: onSecondPage))
    }

    /// 도구 하나 — 칸과 이름표. 끌리면 손가락을 따르고, 아니면 배치의 자리로 스프링 이동한다.
    @ViewBuilder
    private func item(
        _ tool: ToolbarTool, in shown: Arrangement, saved: Arrangement, cellWidth width: CGFloat, stripWidth: CGFloat
    ) -> some View {
        let dragging = draggingTool == tool
        let slot = shown.slot(of: tool) ?? Slot(onSecondPage: false, index: 0)
        let home = slotCenter(slot, in: shown, stripWidth: stripWidth)
        let center = dragging ? dragCenter : home
        let savedSlot = saved.slot(of: tool) ?? slot
        Group {
            cell(tool, width: width, savedSlot: savedSlot, saved: saved, stripWidth: stripWidth)
                .position(center)
            label(tool, width: width)
                .position(x: center.x, y: center.y + labelDropFromCell)
        }
        .zIndex(dragging ? 1 : 0)
        // 끌리는 칸은 손가락을 그대로 따른다(애니메이션 없음). 나머지는 비켜 준 자리로 스프링
        .animation(dragging ? nil : .spring(response: 0.22, dampingFraction: 0.85), value: home)
    }

    /// 칸 하나.
    ///
    /// ★ 구절 찾기 칸은 **끌 수는 있고 탭해서 끌 수는 없다**(켜고 끄기는 채움글 > 성경). 꺼져 있으면 줄에 아예 안 보인다
    /// (사용자 지시 2026-09-22). 안 보이는 동안에도 저장에는 남는다 — `withEditedToolPages`가 자리·페이지를 지킨다.
    ///
    /// **누르는 도중 서브트리 구조를 바꾸지 않는다** (CLAUDE.md 2026-09-05 트랙패드 버그와 같은 이유) —
    /// 켜짐/꺼짐·집힘·편집 모드를 전부 배경·테두리·transform·투명도로만 표현한다.
    private func cell(
        _ tool: ToolbarTool, width: CGFloat, savedSlot: Slot, saved: Arrangement, stripWidth: CGFloat
    ) -> some View {
        let enabled = isOn(tool)
        let dragging = draggingTool == tool
        let rank = enabledRank(tool, in: saved)
        return Image(systemName: tool.symbolName)
            .font(.system(size: Metrics.iconSize, weight: .medium))
            .foregroundStyle(enabled ? Color(.label) : Color(.label).opacity(0.28))
            .frame(width: width, height: Metrics.cellHeight)
            .background(
                RoundedRectangle(cornerRadius: Metrics.cellCorner, style: .continuous)
                    .fill(enabled ? Color(.secondarySystemGroupedBackground) : .clear)
                    .overlay {
                        RoundedRectangle(cornerRadius: Metrics.cellCorner, style: .continuous)
                            .strokeBorder(Color(.separator), lineWidth: enabled ? 0 : 1)
                    }
            )
            .overlay(alignment: .topLeading) { orderBadge(rank: rank, enabled: enabled) }
            .overlay(alignment: .bottomTrailing) { lockBadge(tool) }
            .scaleEffect(dragging ? 1.12 : 1)
            .shadow(color: .black.opacity(dragging ? 0.25 : 0), radius: dragging ? 10 : 0, y: dragging ? 4 : 0)
            .contentShape(Rectangle())
            .onTapGesture { toggle(tool) }
            .gesture(isEditing ? reorderGesture(tool, stripWidth: stripWidth) : nil)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tool.displayName)
            .accessibilityValue(accessibilityValue(tool, onSecondPage: savedSlot.onSecondPage, rank: rank, enabled: enabled))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggle(tool) }
            // VoiceOver는 끌기를 할 수 없으므로 이 셋이 **필수**다 — 없으면 순서·페이지를 바꿀 방법이 없다.
            // 편집 모드와 무관하게 항상 붙인다(커스텀 액션에는 그 단계가 필요 없다).
            .accessibilityAction(named: Text("왼쪽으로 이동")) { move(tool, by: -1) }
            .accessibilityAction(named: Text("오른쪽으로 이동")) { move(tool, by: 1) }
            .accessibilityAction(named: Text(savedSlot.onSecondPage ? "1페이지로 옮기기" : "2페이지로 옮기기")) {
                moveToOtherPage(tool)
            }
    }

    /// 순번 배지 — **켜진 도구에만**, 페이지마다 1..n. 꺼진 도구는 툴바에 나오지 않으므로 순번이 거짓말이 된다.
    /// 드래그 중에는 숫자가 바뀌지 않는다(저장 배치 기준 — 확정은 손을 뗄 때 한 번).
    private func orderBadge(rank: Int?, enabled: Bool) -> some View {
        Text(rank.map(String.init) ?? "")
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: Metrics.badgeDiameter, height: Metrics.badgeDiameter)
            .background(Circle().fill(Color.accentColor))
            .padding(3)
            .opacity(enabled && rank != nil ? 1 : 0)
            .accessibilityHidden(true)
    }

    /// 클립보드 자물쇠 — 어느 상태에서도 항상 붙는다(컨테이너 앱은 `hasFullAccess`를 읽을 수 없다).
    /// 조건부 렌더가 안전한 이유: 자물쇠 여부는 도구마다 고정이라 터치 중에 바뀌지 않는다.
    /// `opacity(0)`으로 숨기면 보이지 않는 자물쇠가 VoiceOver 트리에 남는다(2026-09-14 실측).
    @ViewBuilder
    private func lockBadge(_ tool: ToolbarTool) -> some View {
        if tool == .clipboard {
            Image(systemName: "lock.fill")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: Metrics.lockDiameter, height: Metrics.lockDiameter)
                .background(Circle().fill(Color(.systemGray)))
                .padding(4)
                .accessibilityHidden(true)
        }
    }

    /// 이름표 — 아이콘만 두면 `doc.on.clipboard`가 무엇인지 모르는 사용자가 생긴다(디자인 0절). 최대 2줄.
    /// 칸과 같은 자리를 따라 움직인다(끌기 중 이름표가 제자리에 남으면 다른 도구 이름을 가리킨다 — 회귀 지적 3).
    private func label(_ tool: ToolbarTool, width: CGFloat) -> some View {
        Text(tool.displayName)
            .font(.system(size: labelFontSize * Self.labelScale(cellWidth: width)))
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .foregroundStyle(isOn(tool) ? Color.primary : Color.secondary)
            .frame(width: width, height: labelBoxHeight, alignment: .top)
            .accessibilityHidden(true)
    }

    // MARK: 조작

    /// 이름표 글자 축소 비율 — 칸이 기준 폭(SE 6칸)보다 좁으면 같은 비율로 줄인다(한 줄에 7칸이 될 수 있다).
    /// 비율은 TadakDomain `ToolbarStripLabel` 한 곳이 낸다 — 시험(`KeyboardSettingsTests`의 7칸 시험)이 같은 함수를 부른다.
    static func labelScale(cellWidth: CGFloat) -> CGFloat {
        CGFloat(ToolbarStripLabel.scale(cellWidth: Double(cellWidth)))
    }

    /// 이 도구가 지금 **툴바에 나오는 상태**인가. 구절 찾기만 `disabledTools`를 보지 않는다(채움글 > 성경이 정한다).
    private func isOn(_ tool: ToolbarTool) -> Bool {
        tool.isToggleableInSettings
            ? !settings.disabledTools.contains(tool)
            : settings.bibleSearchEnabled
    }

    /// 탭으로 켜고 끄기. ★ 구절 찾기는 아무 일도 하지 않고 조립 지점이 이유를 토스트로 알린다(2026-09-22) —
    /// 이 가드가 없으면 탭이 `disabledTools`에 값을 써 넣어 **화면만 꺼지고 실제로는 안 꺼지는** 스위치가 된다.
    private func toggle(_ tool: ToolbarTool) {
        guard tool.isToggleableInSettings else {
            onBlockedToggle(tool)
            return
        }
        if settings.disabledTools.contains(tool) {
            settings.disabledTools.removeAll { $0 == tool }
        } else {
            settings.disabledTools.append(tool)
        }
    }

    /// 끌기 — 같은 줄 안 자리 바꾸기와 다른 줄로 옮기기를 한 제스처로.
    ///
    /// **롱프레스를 앞에 두지 않는다.** 편집 모드는 오른쪽 위 버튼으로 이미 들어와 있다(홈 화면 흔들림 모드처럼 바로 끌린다).
    /// **끌기 중에는 저장도 `ForEach` 순서도 바꾸지 않는다** — 놓을 자리(`dropSlot`)만 바꾸고 칸은 `.position`으로 옮긴다.
    /// 확정은 손을 뗄 때 한 번이라 App Group 쓰기·Darwin 알림도 끌기당 1회다.
    private func reorderGesture(_ tool: ToolbarTool, stripWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.containerSpace))
            .updating($isDragActive) { _, active, _ in active = true }
            .onChanged { value in
                // 소유권 검사 — 한 번에 한 도구만 끈다(두 번째 손가락이 다른 칸을 잡으면 무시)
                if let owner = draggingTool, owner != tool { return }
                if draggingTool != tool {
                    let saved = savedArrangement
                    guard let start = saved.slot(of: tool) else { return }
                    let startCenter = slotCenter(start, in: saved, stripWidth: stripWidth)
                    grabOffset = CGSize(width: value.startLocation.x - startCenter.x,
                                        height: value.startLocation.y - startCenter.y)
                    draggingTool = tool
                    dropSlot = start
                }
                // 칸은 편집 영역(두 줄) 밖으로 따라가지 않는다 — 내비게이션 바·아래 행 위로 나가 잘려 보이지 않게
                dragCenter = CGPoint(x: min(max(value.location.x - grabOffset.width, 0), stripWidth),
                                     y: min(max(value.location.y - grabOffset.height, 0), totalHeight))
                let next = targetSlot(for: dragCenter, current: dropSlot, tool: tool, stripWidth: stripWidth)
                if next != dropSlot {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) { dropSlot = next }
                }
            }
            .onEnded { _ in
                guard draggingTool == tool else { return }   // 소유권 검사
                // 놓을 자리는 **지금 저장 배치에 다시 넣어** 낸다 — 끌기 도중 「기본 순서로 되돌리기」·VoiceOver 이동이
                // 순서를 바꿨어도 손가락이 가리키는 그 자리에 놓인다.
                withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                    if let dropSlot { persist(savedArrangement.moving(tool, to: dropSlot)) }
                    draggingTool = nil
                    dropSlot = nil
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
    }

    /// 손가락 아래 칸 가운데로 놓을 자리를 고른다 — 판정(줄 경계 이력 8pt, 칸 경계 이력 0.6칸)은 TadakDomain
    /// `ToolbarPageEditorLayout.targetSlot` 하나다. 칸을 그리는 `slotCenter`와 같은 칸 폭 식을 쓴다.
    private func targetSlot(for center: CGPoint, current: Slot?, tool: ToolbarTool, stripWidth: CGFloat) -> Slot {
        Layout.targetSlot(x: Double(center.x), y: Double(center.y), current: current, tool: tool,
                          in: savedArrangement, stripWidth: Double(stripWidth), pageBoundaryY: Double(pageBoundaryY))
    }

    /// **취소·성공을 가리지 않는 단 하나의 리셋 지점** — 멱등하다.
    private func resetDragState() {
        guard draggingTool != nil || dropSlot != nil else { return }
        withAnimation(.spring(response: 0.18, dampingFraction: 0.9)) {
            draggingTool = nil
            dropSlot = nil
        }
    }

    /// VoiceOver 커스텀 액션 — 같은 줄에서 한 칸씩 옮긴다.
    private func move(_ tool: ToolbarTool, by delta: Int) {
        let saved = savedArrangement
        guard let slot = saved.slot(of: tool) else { return }
        let count = saved.tools(onSecondPage: slot.onSecondPage).count
        let target = min(max(slot.index + delta, 0), count - 1)
        guard target != slot.index else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            persist(saved.moving(tool, to: Slot(onSecondPage: slot.onSecondPage, index: target)))
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// VoiceOver 커스텀 액션 — 다른 페이지 줄의 **맨 끝**으로 옮긴다.
    private func moveToOtherPage(_ tool: ToolbarTool) {
        let saved = savedArrangement
        guard let slot = saved.slot(of: tool) else { return }
        let otherCount = saved.tools(onSecondPage: !slot.onSecondPage).count
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            persist(saved.moving(tool, to: Slot(onSecondPage: !slot.onSecondPage, index: otherCount)))
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// ★★ 저장은 **반드시 여기를 거친다** — 보이는 배치를 TadakDomain이 저장분으로 바꾼다
    /// (꺼져 숨은 구절 찾기를 원래 자리 번호·페이지에 되꽂는다). 값이 같으면 쓰지 않는다.
    ///
    /// **보이는 배치가 그대로면 아예 부르지 않는다** — 새 설치·「기본 순서로 되돌리기」 직후의 한 줄 순서(`allCases`)는 한 손 키보드가
    /// 1페이지 도구 사이에 끼어 있어, 제자리에 놓기만 해도 정규화로 값이 바뀌어 App Group 쓰기·키보드 재로드가 한 번 일어났다(리뷰 지적).
    private func persist(_ arrangement: Arrangement) {
        guard arrangement != savedArrangement else { return }
        let next = settings.withEditedToolPages(first: arrangement.first, second: arrangement.second)
        if next != settings { settings = next }
    }

    /// 켜진 도구 중 몇 번째인가 — 그 도구가 있는 페이지 안에서
    private func enabledRank(_ tool: ToolbarTool, in saved: Arrangement) -> Int? {
        guard let slot = saved.slot(of: tool) else { return nil }
        let enabled = saved.tools(onSecondPage: slot.onSecondPage).filter(isOn)
        return enabled.firstIndex(of: tool).map { $0 + 1 }
    }

    private func accessibilityValue(_ tool: ToolbarTool, onSecondPage: Bool, rank: Int?, enabled: Bool) -> String {
        var parts = [onSecondPage ? "2페이지" : "1페이지"]
        if enabled, let rank {
            parts.append("켜짐, \(rank)번째")
        } else {
            parts.append("꺼짐")
        }
        // 토글 라벨과 **같은 문구**(사용자 지시 2026-09-15: "전체 접근 권한 필요")
        if tool == .clipboard { parts.append("전체 접근 권한 필요") }
        // 이 칸만 이중 탭으로 안 꺼진다 — 왜인지 들리지 않으면 고장으로 읽힌다(토스트와 같은 말)
        if !tool.isToggleableInSettings { parts.append(Self.bibleSwitchHintSpoken) }
        return parts.joined(separator: ", ")
    }
}
