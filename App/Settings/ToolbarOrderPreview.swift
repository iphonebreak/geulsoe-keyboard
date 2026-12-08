import Observation
import SwiftUI
import TadakDomain

/// 툴바 도구 편집 — **네이버 스마트키보드식**(v1.5.0, 2026-12-07 사장님 결정, PDR `docs/design-reviews/toolbar-pages.md` 「설정 앱 편집 — 네이버식」).
///
/// - 위: 키보드 툴바와 같은 줄 하나에 **지금 페이지의 6칸**(네이버식 고정 칸, 2026-12-07 — 빈칸은 점선 동그라미). 옆으로 밀어 1·2페이지를 넘기고,
///   아래 **페이지 점**이 지금 페이지를 보인다.
/// - 아래: **모든 도구 목록**(늘 같은 순서) — 툴바에 있는 도구는 흐리게.
/// - **편집 모드가 없다**(같은 날 실기 뒤 결정): 아이콘이든 목록 칸이든 **꾹 눌러(0.3초) 집어** 끈다.
///   줄 위에 놓으면 가장 가까운 칸에 넣거나 옮기고(빈칸이면 그 칸, 차 있으면 뒤로 밀기, 밀 빈칸이 없으면 못 놓음 + 토스트),
///   툴바 아이콘을 줄 밖(아래 목록 쪽)에 놓으면 빠진다. 목록 도구를 줄 밖에 놓으면 아무 일 없다.
///   끄는 도구를 줄 왼쪽·오른쪽 끝에 잠깐 대고 있으면 페이지가 넘어간다(아이폰 홈 화면처럼). 짧게 누르기는 아무 일도 하지 않는다(페이지 점만 넘김).
/// - 터치는 UIKit 인식기(`ToolbarEditorTouchSurface`)가 받는다 — 설정 화면 스크롤과 순서를 정식으로 정해 넘김이 뻑뻑하지 않게.
///
/// 이름은 옛 「순서 편집 미리보기」 그대로 둔다(파일 이름을 바꾸면 xcodegen 재생성이 필요하다).
///
/// **KeyboardUI를 import하지 않는다.** 조립 지점(설정 앱)에서 스타일 상수를 미러링한다 — `MockKeyboardView.swift`와 같은 규율.
/// mirror: 아이콘 20pt medium (`KeyboardUI.KeyboardRootView.toolButton`). 나머지 치수는 이 화면 전용 설계다.
///
/// **판정과 저장은 TadakDomain 함수만 거친다** — 놓으면 일어날 일·놓을 칸·끝 넘김·목록 칸 찾기는 `ToolbarPageEditorLayout`,
/// 넣기·밀기·빼기·자리 바꾸기는 칸 배치 `ToolbarSlots`, 넘김 판정은 키보드와 같은 `ToolbarPageTurn`,
/// 저장은 `withToolbarEditorSlots(_:)`(켜고 끄기, 꺼져 접힌 구절 찾기의 칸을 지킨다)와 조립 지점의 `withDefaultToolOrder()`.
/// 식을 여기 두면 `swift test`가 닿지 않는다.
struct ToolbarOrderPreview: View {

    @Binding var settings: KeyboardSettings
    /// ★ **여기서 못 빼는 도구를 끌어냈다** — 조립 지점(`ToolbarTab`)이 토스트로 알린다(지금은 구절 찾기 하나).
    var onBlockedToggle: (ToolbarTool) -> Void = { _ in }
    /// ★ **빈칸이 없어 못 놓았다**(차 있는 칸 뒤로 페이지 끝까지 빈칸 없음) — 조립 지점이 토스트로 알린다(사장님 결정 2026-12-07)
    var onNoRoom: () -> Void = {}

    /// 구절 찾기만 여기서 못 빼는 이유 — 화면(토스트)과 낭독(접근성 값)이 같은 말을 쓰게 한 곳에 둔다.
    /// 차이는 **구두점뿐**이다. VoiceOver는 `>`를 「보다 큼」으로 읽거나 건너뛰므로 낭독용은 쉼표로 끊는다.
    static let bibleSwitchHint = "채움글 > 성경에서 켜고 꺼요"
    static let bibleSwitchHintSpoken = "채움글, 성경에서 켜고 꺼요"
    /// 빈칸이 없어 못 놓았을 때 — 화면과 낭독이 같은 말(구두점 차이 없음)
    static let noRoomHint = "이 페이지에 빈칸이 없어요"

    private typealias Position = ToolbarSlotPosition
    private typealias Slots = ToolbarSlots
    private typealias Layout = ToolbarPageEditorLayout

    /// 페이지 수 — 키보드 툴바와 같이 둘 고정(사장님 결정 2026-12-04). 빈 페이지도 넣을 자리로 보인다
    private static let pageCount = ToolbarSlots.pageCount
    /// 손을 뗀 뒤 페이지가 자리 잡는 움직임 — 키보드 툴바(`ToolPageSwipe.settle`)와 같은 값
    private static let settle = Animation.spring(response: 0.3, dampingFraction: 0.9)
    /// 칸이 비켜 주는 움직임
    private static let shift = Animation.spring(response: 0.22, dampingFraction: 0.85)

    /// 집은 도구 — 무엇을, 어디서 집었나, 손가락과 칸 가운데의 차이(끄는 칸이 손가락 밑에서 튀지 않게)
    private struct Lift {
        let tool: ToolbarTool
        let source: ToolbarEditorDragSource
        let grabOffset: CGSize
    }

    /// 지금 보이는 페이지(0 = 1페이지). 화면에 들어올 때마다 1페이지
    @State private var page = 0
    /// 미는 중인 가로 거리 — 손을 떼면 페이지와 함께 0으로 자리 잡는다. **도구 줄(`StripPagesOffset`)만 읽는다** — 아래 `ToolbarStripSwipe` 참고
    @State private var swipe = ToolbarStripSwipe()
    /// 집은 도구(없으면 nil), 끄는 칸의 가운데(편집 영역 좌표), 지금 놓으면 일어날 일
    @State private var lift: Lift?
    @State private var dragCenter: CGPoint = .zero
    @State private var drop: ToolbarEditorDrop = .none
    /// 끝에 대고 있어 넘어가려는 페이지와 그 기다림 — 끝에서 떨어지거나 손을 떼면 취소
    @State private var edgeFlipTarget: Int?
    @State private var edgeFlipTask: Task<Void, Never>?

    // MARK: 치수

    private enum Metrics {
        static let stripHeight: CGFloat = 56
        static let stripCorner: CGFloat = 14
        static let cellHeight: CGFloat = 44
        /// mirror: KeyboardRootView.toolButton — 실물 툴바와 같은 값
        static let iconSize: CGFloat = 20
        /// 아이콘 상자 — 칸 크기와 무관하게 아이콘이 차지하는 자리
        static let iconBox: CGFloat = 30
        static let dotsHeight: CGFloat = 26
        static let dotSize: CGFloat = 7
        static let dotHitSize: CGFloat = 26
        static let paletteGap: CGFloat = 6
        static let paletteColumns = 4
        static let paletteLabelGap: CGFloat = 4
        static let paletteRowSpacing: CGFloat = 10
        /// 툴바에 이미 있는 도구의 목록 칸 진하기
        static let dimmedOpacity: Double = 0.3
        static let ghostSize = CGSize(width: 52, height: 44)
        static let ghostCorner: CGFloat = 12
        /// 끄는 칸을 줄 밖으로 내면(놓으면 빠짐) 오른쪽 위에 다는 빼기 표시
        static let ghostRemoveDiameter: CGFloat = 18
        static let ghostRemoveOffset = CGSize(width: 22, height: -18)
        /// 빈칸 표시(점선 동그라미) — 네이버 녹화의 빈 자리 표시. 아이콘 상자보다 조금 크게
        static let blankDiameter: CGFloat = 32
        static let blankDash: [CGFloat] = [3, 3]
    }

    /// 목록 이름표 두 줄이 들어갈 높이 — Dynamic Type을 따라 늘어난다
    @ScaledMetric(relativeTo: .caption2) private var labelBoxHeight: CGFloat = 30
    /// 목록 이름표 글자 크기 — `.caption2`(기본 11pt)
    @ScaledMetric(relativeTo: .caption2) private var labelFontSize: CGFloat = 11

    private var dotsTop: CGFloat { Metrics.stripHeight }
    private var paletteTop: CGFloat { Metrics.stripHeight + Metrics.dotsHeight + Metrics.paletteGap }
    private var paletteRowHeight: CGFloat {
        Metrics.iconBox + Metrics.paletteLabelGap + labelBoxHeight + Metrics.paletteRowSpacing
    }
    private var palette: [ToolbarTool] { settings.toolbarEditorPalette() }
    private var paletteRows: Int { max(1, (palette.count + Metrics.paletteColumns - 1) / Metrics.paletteColumns) }
    private var totalHeight: CGFloat { paletteTop + CGFloat(paletteRows) * paletteRowHeight }
    // MARK: 배치

    /// 저장된 칸 배치 — 꺼진 구절 찾기만 접은 것(`toolbarEditorSlots`)
    private var savedSlots: Slots { settings.toolbarEditorSlots() }

    /// 지금 그릴 칸 배치 — 끄는 중이면 지금 놓았을 때의 가상 배치(손을 뗄 때 저장하는 배치와 같은 함수 `applying`)
    private var shownSlots: Slots {
        guard let lift else { return savedSlots }
        return savedSlots.applying(drop, to: lift.tool)
    }

    private var dropsOnStrip: Bool {
        if case .slot = drop { true } else { false }
    }

    private func paletteCenter(index: Int, width: CGFloat) -> CGPoint {
        let columnWidth = width / CGFloat(Metrics.paletteColumns)
        let column = index % Metrics.paletteColumns
        let row = index / Metrics.paletteColumns
        return CGPoint(x: columnWidth * (CGFloat(column) + 0.5),
                       y: paletteTop + paletteRowHeight * CGFloat(row) + (paletteRowHeight - Metrics.paletteRowSpacing) / 2)
    }

    // MARK: 본문

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let saved = savedSlots
            let shown = shownSlots
            let cellWidth = CGFloat(Layout.cellWidth(stripWidth: Double(width)))
            ZStack(alignment: .topLeading) {
                strip(width: width, saved: saved, shown: shown, cellWidth: cellWidth)
                pageDots
                    .frame(width: width, height: Metrics.dotsHeight)
                    .offset(y: dotsTop)
                // ★ 목록 순서는 끌기 중에 바뀌지 않는다(늘 같은 순서)
                ForEach(Array(palette.enumerated()), id: \.element) { index, tool in
                    let center = paletteCenter(index: index, width: width)
                    paletteItem(tool, saved: saved, shown: shown, width: width)
                        .position(center)
                }
                // 터치는 전부 이 층이 받는다 — 아래 칸들은 그리기·VoiceOver만
                ToolbarEditorTouchSurface(handlers: touchHandlers(width: width))
                    .frame(width: width, height: totalHeight)
                    .accessibilityHidden(true)
                ghost
            }
            .frame(width: width, height: totalHeight, alignment: .topLeading)
        }
        .frame(height: totalHeight)
        // 탭을 옮기는 등으로 화면이 사라지면 끄던 것은 저장 없이 버린다
        .onDisappear { finishLift(commit: false) }
    }

    // MARK: 툴바 미리보기

    /// 미리보기 줄 — 두 페이지를 가로로 잇고 지금 페이지 번호대로 `offset`(키보드 `ToolPagesRow`와 같은 방식). 바탕은 움직이지 않는다
    private func strip(width: CGFloat, saved: Slots, shown: Slots, cellWidth: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: Metrics.stripCorner, style: .continuous)
                .fill(Color(.secondarySystemFill))
            StripPagesOffset(swipe: swipe, page: page, pageCount: Self.pageCount, width: width) {
                HStack(spacing: 0) {
                    ForEach(0..<Self.pageCount, id: \.self) { index in
                        pageView(index, width: width, saved: saved, shown: shown, cellWidth: cellWidth)
                            // 보이지 않는 페이지는 VoiceOver가 읽지 않는다
                            .accessibilityHidden(index != page)
                    }
                }
            }
            .frame(width: width, height: Metrics.stripHeight, alignment: .leading)
        }
        .frame(width: width, height: Metrics.stripHeight)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.stripCorner, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityScrollAction { edge in
            switch edge {
            case .trailing: turn(to: page + 1)
            case .leading: turn(to: page - 1)
            default: break
            }
        }
    }

    /// 한 페이지 — 6칸 고정. 도구 아이콘은 제 칸에, 빈칸에는 점선 동그라미. 통째로 빈 페이지는(끄는 중이 아니면) 안내 문구만
    private func pageView(_ pageIndex: Int, width: CGFloat, saved: Slots, shown: Slots, cellWidth: CGFloat) -> some View {
        let showsHint = shown.tools(onPage: pageIndex).allSatisfy { $0 == nil } && lift == nil
        return ZStack(alignment: .topLeading) {
            Text("아래 도구를 꾹 눌러 끌어 오세요")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(width: width, height: Metrics.stripHeight)
                .opacity(showsHint ? 1 : 0)
                .accessibilityHidden(!showsHint)
            // 빈칸 표시 — 칸마다 늘 그려 두고 투명도로만 켠다(구조 불변)
            ForEach(0..<ToolbarSlots.slotsPerPage, id: \.self) { index in
                blankMarker(isBlank: !showsHint && shown[Position(page: pageIndex, index: index)] == nil)
                    .position(x: CGFloat(Layout.cellCenterX(index: index, cellWidth: Double(cellWidth), stripWidth: Double(width))),
                              y: Metrics.stripHeight / 2)
            }
            // ★ 끌기 중에 이 `ForEach`의 순서를 바꾸지 않는다 — 저장된 칸 순서 그대로이고 자리는 `.position`으로만 옮긴다
            ForEach(saved.tools(onPage: pageIndex).compactMap { $0 }, id: \.self) { tool in
                stripCell(tool, saved: saved, shown: shown, cellWidth: cellWidth, width: width)
            }
        }
        .frame(width: width, height: Metrics.stripHeight, alignment: .topLeading)
    }

    /// 빈칸 표시 — 점선 동그라미(넣을 수 있는 자리). 아이콘처럼 누르지는 않는다
    private func blankMarker(isBlank: Bool) -> some View {
        Circle()
            .strokeBorder(Color(.tertiaryLabel), style: StrokeStyle(lineWidth: 1.2, dash: Metrics.blankDash))
            .frame(width: Metrics.blankDiameter, height: Metrics.blankDiameter)
            .opacity(isBlank ? 1 : 0)
            .animation(Self.shift, value: isBlank)
            .accessibilityHidden(true)
    }

    /// 툴바 아이콘 하나. 집혀 있으면 자리만 비워 둔다(떠 있는 칸이 그 도구다) — 구조는 그대로, 투명도로만
    private func stripCell(
        _ tool: ToolbarTool, saved: Slots, shown: Slots, cellWidth: CGFloat, width: CGFloat
    ) -> some View {
        let savedSlot = saved.position(of: tool) ?? Position(page: 0, index: 0)
        let slot = shown.position(of: tool) ?? savedSlot
        let x = CGFloat(Layout.cellCenterX(index: slot.index, cellWidth: Double(cellWidth), stripWidth: Double(width)))
        // 툴바에서 집었으면 끄는 내내, 목록에서 집은 (이미 툴바에 있는) 도구면 줄 위에 대고 있을 때만 비운다
        let lifted = lift?.tool == tool && (lift?.source == .toolbar || dropsOnStrip)
        return toolIcon(tool)
            .foregroundStyle(Color(.label))
            .frame(width: cellWidth, height: Metrics.cellHeight)
            .opacity(lifted ? 0 : 1)
            .position(x: x, y: Metrics.stripHeight / 2)
            .animation(Self.shift, value: x)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tool.displayName)
            .accessibilityValue(stripAccessibilityValue(tool, slot: savedSlot))
            // VoiceOver는 끌기를 할 수 없으므로 이 동작들이 **필수**다
            .accessibilityActions {
                if tool.isToggleableInSettings {
                    Button("툴바에서 빼기") { remove(tool) }
                }
                Button("왼쪽으로 이동") { move(tool, by: -1) }
                Button("오른쪽으로 이동") { move(tool, by: 1) }
                Button(savedSlot.page == 1 ? "1페이지로 옮기기" : "2페이지로 옮기기") {
                    place(tool, onPage: savedSlot.page == 1 ? 0 : 1)
                }
            }
    }

    // MARK: 페이지 점

    /// 페이지 점 — 지금 페이지가 진하다. 점을 눌러도 넘어간다(누름은 터치 층 → `pageDotIndex`). VoiceOver에는 「툴바 페이지」 조절 요소 하나
    private var pageDots: some View {
        HStack(spacing: 0) {
            ForEach(0..<Self.pageCount, id: \.self) { index in
                Circle()
                    .fill(index == page ? Color(.label) : Color(.tertiaryLabel))
                    .frame(width: Metrics.dotSize, height: Metrics.dotSize)
                    .frame(width: Metrics.dotHitSize, height: Metrics.dotHitSize)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("툴바 페이지")
        .accessibilityValue(spokenPage(page))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: turn(to: page + 1)
            case .decrement: turn(to: page - 1)
            @unknown default: break
            }
        }
    }

    /// 누른 자리가 몇 번째 페이지 점인가 — 점들은 가운데로 모여 있고 하나가 `dotHitSize` 폭
    private func pageDotIndex(at point: CGPoint, width: CGFloat) -> Int? {
        guard point.y >= dotsTop, point.y < dotsTop + Metrics.dotsHeight else { return nil }
        let start = (width - CGFloat(Self.pageCount) * Metrics.dotHitSize) / 2
        let offset = point.x - start
        guard offset >= 0 else { return nil }
        let index = Int(offset / Metrics.dotHitSize)
        return index < Self.pageCount ? index : nil
    }

    private func spokenPage(_ index: Int) -> String {
        "\(Self.pageCount)페이지 중 \(index + 1)페이지"
    }

    // MARK: 도구 목록

    /// 목록 칸 — 아이콘 + 이름. 툴바에 있으면 흐리다(끄는 중이면 놓았을 때 기준 — 끌어내면 미리 진해진다)
    private func paletteItem(_ tool: ToolbarTool, saved: Slots, shown: Slots, width: CGFloat) -> some View {
        let columnWidth = width / CGFloat(Metrics.paletteColumns)
        let onToolbar = shown.position(of: tool) != nil
        let scale = CGFloat(ToolbarStripLabel.scale(cellWidth: Double(columnWidth)))
        let slot = saved.position(of: tool)
        return VStack(spacing: Metrics.paletteLabelGap) {
            toolIcon(tool)
            Text(tool.displayName)
                .font(.system(size: labelFontSize * scale))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(width: max(columnWidth - 6, 1), height: labelBoxHeight, alignment: .top)
        }
        .foregroundStyle(Color(.label))
        .opacity(onToolbar ? Metrics.dimmedOpacity : 1)
        .animation(Self.shift, value: onToolbar)
        .frame(width: columnWidth, height: paletteRowHeight - Metrics.paletteRowSpacing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tool.displayName)
        .accessibilityValue(paletteAccessibilityValue(tool, saved: saved))
        .accessibilityActions {
            if slot == nil || slot?.page == 1 {
                Button("1페이지에 넣기") { place(tool, onPage: 0) }
            }
            if slot == nil || slot?.page == 0 {
                Button("2페이지에 넣기") { place(tool, onPage: 1) }
            }
        }
    }

    /// 끌고 있는 칸 — 손가락을 따른다. 구조를 바꾸지 않으려고 늘 그려 두고 투명도로만 켠다.
    /// 줄 밖으로 내서 놓으면 빠지는 때는 오른쪽 위에 빼기 표시가 뜬다
    private var ghost: some View {
        toolIcon(lift?.tool ?? .emoji)
            .foregroundStyle(Color(.label))
            .frame(width: Metrics.ghostSize.width, height: Metrics.ghostSize.height)
            .background(
                RoundedRectangle(cornerRadius: Metrics.ghostCorner, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .overlay {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: Metrics.ghostRemoveDiameter, height: Metrics.ghostRemoveDiameter)
                    .background(Circle().fill(Color.red))
                    .offset(Metrics.ghostRemoveOffset)
                    .opacity(drop == .remove ? 1 : 0)
            }
            .scaleEffect(1.1)
            .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
            .position(dragCenter)
            .opacity(lift == nil ? 0 : 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: 공용 모양

    /// 아이콘 상자. 클립보드의 전체 접근 자물쇠 배지는 없다(2026-12-08 사장님 결정 — 전체 접근 안내는 툴바 탭의 글(도구 절 푸터·클립보드 절)이 한다)
    private func toolIcon(_ tool: ToolbarTool) -> some View {
        Image(systemName: tool.symbolName)
            .font(.system(size: Metrics.iconSize, weight: .medium))
            .frame(width: Metrics.iconBox, height: Metrics.iconBox)
    }

    // MARK: 터치

    private func touchHandlers(width: CGFloat) -> ToolbarEditorTouchHandlers {
        ToolbarEditorTouchHandlers(
            canLift: { liftTarget(at: $0, width: width) != nil },
            lifted: { beginLift(at: $0, width: width) },
            dragged: { dragLift(to: $0, width: width) },
            dropped: { location in
                if let location { dragLift(to: location, width: width) }
                finishLift(commit: location != nil)
            },
            canSwipe: { $0.y >= 0 && $0.y <= Metrics.stripHeight },
            swiped: { swipe.x = $0 },
            swipeEnded: { endSwipe(translation: $0, velocity: $1, width: width) },
            canTap: { pageDotIndex(at: $0, width: width) != nil },
            tapped: { location in
                if let index = pageDotIndex(at: location, width: width) { turn(to: index) }
            })
    }

    /// 누른 자리의 도구 — 지금 페이지의 툴바 아이콘이거나 목록 칸. 그 칸의 가운데도 함께
    private func liftTarget(at point: CGPoint, width: CGFloat) -> (tool: ToolbarTool, source: ToolbarEditorDragSource, center: CGPoint)? {
        if point.y >= 0, point.y <= Metrics.stripHeight {
            guard let index = Layout.cellIndex(atX: Double(point.x), stripWidth: Double(width)),
                  let tool = savedSlots[Position(page: page, index: index)] else { return nil }
            let x = Layout.cellCenterX(index: index, cellWidth: Layout.cellWidth(stripWidth: Double(width)),
                                       stripWidth: Double(width))
            return (tool, .toolbar, CGPoint(x: x, y: Metrics.stripHeight / 2))
        }
        guard let index = Layout.paletteIndex(
            x: Double(point.x), y: Double(point.y), top: Double(paletteTop), rowHeight: Double(paletteRowHeight),
            columns: Metrics.paletteColumns, width: Double(width), count: palette.count) else { return nil }
        return (palette[index], .palette, paletteCenter(index: index, width: width))
    }

    /// 꾹 눌러 집었다 — 끄는 칸을 그 칸 자리에 띄우고 진동
    private func beginLift(at point: CGPoint, width: CGFloat) {
        guard let target = liftTarget(at: point, width: width) else { return }
        swipe.x = 0
        lift = Lift(tool: target.tool, source: target.source,
                    grabOffset: CGSize(width: point.x - target.center.x, height: point.y - target.center.y))
        drop = .none
        dragLift(to: point, width: width)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    /// 끄는 중 — 칸이 손가락을 따르고(편집 영역 안으로 자름), 놓을 자리·끝 넘김을 다시 판정한다
    private func dragLift(to point: CGPoint, width: CGFloat) {
        guard let lift else { return }
        dragCenter = CGPoint(x: min(max(point.x - lift.grabOffset.width, 0), width),
                             y: min(max(point.y - lift.grabOffset.height, 0), totalHeight))
        refreshDrop(width: width)
    }

    /// 지금 끄는 칸 자리에서 놓으면 일어날 일 — 바뀌면 칸이 비켜 준다. 줄 끝이면 넘김을 예약한다
    private func refreshDrop(width: CGFloat) {
        guard let lift else { return }
        let next = Layout.drop(source: lift.source, tool: lift.tool, x: Double(dragCenter.x), y: Double(dragCenter.y),
                               page: page, in: savedSlots,
                               stripWidth: Double(width), stripHeight: Double(Metrics.stripHeight))
        if next != drop {
            withAnimation(Self.shift) { drop = next }
        }
        scheduleEdgeFlip(width: width)
    }

    /// 끄는 칸이 줄 끝에 `edgeFlipDelay`초 머물면 그쪽 페이지로 넘긴다. 끝에서 벗어나면 취소
    private func scheduleEdgeFlip(width: CGFloat) {
        let target = Layout.edgeFlipPage(x: Double(dragCenter.x), y: Double(dragCenter.y), stripWidth: Double(width),
                                         stripHeight: Double(Metrics.stripHeight), page: page, pageCount: Self.pageCount)
        guard target != edgeFlipTarget else { return }
        edgeFlipTask?.cancel()
        edgeFlipTarget = target
        guard let target else {
            edgeFlipTask = nil
            return
        }
        edgeFlipTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(Layout.edgeFlipDelay))
            guard !Task.isCancelled, lift != nil else { return }
            edgeFlipTarget = nil
            withAnimation(Self.settle) { page = target }
            UISelectionFeedbackGenerator().selectionChanged()
            refreshDrop(width: width)   // 손가락은 그대로 — 새 페이지에서 놓을 자리를 다시
        }
    }

    /// 손 뗌(`commit`) 또는 취소 — **단 하나의 정리 지점**, 멱등하다.
    /// 놓을 칸은 **지금 저장 배치에 다시 적용**한다 — 끄는 도중 「기본 순서로 되돌리기」·VoiceOver 동작이 배치를 바꿨어도 같은 칸에 놓인다
    /// (그 사이 칸이 차서 못 놓게 됐으면 그대로)
    private func finishLift(commit: Bool) {
        edgeFlipTask?.cancel()
        edgeFlipTask = nil
        edgeFlipTarget = nil
        guard let lift else { return }
        let final = commit ? drop : .none
        var changed = false
        withAnimation(Self.shift) {
            if commit { changed = persist(savedSlots.applying(final, to: lift.tool)) }
            self.lift = nil
            drop = .none
        }
        if final == .blocked { onBlockedToggle(lift.tool) }
        if final == .noRoom { onNoRoom() }
        if changed { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    }

    /// 밀기 끝 — 키보드와 같은 넘김 판정. 손 뗀 뒤 더 갈 거리는 시스템 스크롤 뷰의 기본 감속률로 낸다(가볍게 튕겨도 넘어가게). 취소면 제자리
    private func endSwipe(translation: CGFloat, velocity: CGFloat?, width: CGFloat) {
        var target = page
        if let velocity {
            let predicted = ToolbarPageTurn.predictedTranslation(
                translation: Double(translation), velocity: Double(velocity),
                decelerationRate: Double(UIScrollView.DecelerationRate.normal.rawValue))
            target = ToolbarPageTurn.targetPage(current: page, pageCount: Self.pageCount, translation: Double(translation),
                                                predicted: predicted, width: Double(width))
        }
        withAnimation(Self.settle) {
            page = target
            swipe.x = 0
        }
    }

    // MARK: 조작 (VoiceOver·점)

    private func turn(to index: Int) {
        let target = ToolbarPageTurn.clamped(index, pageCount: Self.pageCount)
        guard target != page else { return }
        withAnimation(Self.settle) { page = target }
        AccessibilityNotification.PageScrolled(spokenPage(target)).post()
    }

    /// 빼기(VoiceOver) — 툴바에서 빠지고(`disabledTools`) 목록에서 진해진다
    private func remove(_ tool: ToolbarTool) {
        guard tool.isToggleableInSettings else {
            onBlockedToggle(tool)
            return
        }
        applyWithFeedback(savedSlots.removing(tool))
    }

    /// 넣기(VoiceOver) — 그 페이지의 **첫 빈칸**에. 이미 다른 페이지에 있으면 옮긴다. 빈칸이 없으면 알린다
    private func place(_ tool: ToolbarTool, onPage target: Int) {
        guard let placed = savedSlots.placingAtFirstBlank(tool, onPage: target) else {
            onNoRoom()
            return
        }
        applyWithFeedback(placed)
    }

    /// VoiceOver 동작 — 같은 페이지에서 옆 칸과 자리를 바꾼다(빈칸이면 그 칸으로). 페이지 끝이면 아무 일 없음
    private func move(_ tool: ToolbarTool, by delta: Int) {
        guard let swapped = savedSlots.swapping(tool, by: delta) else { return }
        applyWithFeedback(swapped)
    }

    private func applyWithFeedback(_ slots: Slots) {
        let changed = withAnimation(Self.shift) { persist(slots) }
        if changed { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    }

    /// ★★ 저장은 **반드시 여기를 거친다** — 보이는 칸 배치를 TadakDomain이 저장분으로 바꾼다
    /// (넣고 뺀 도구의 켜고 끄기, 꺼져 접힌 구절 찾기의 칸). **배치가 그대로면 아예 쓰지 않는다**(App Group 쓰기·키보드 재로드 없음).
    /// - Returns: 저장했는가
    @discardableResult
    private func persist(_ slots: Slots) -> Bool {
        guard slots != savedSlots else { return false }
        let next = settings.withToolbarEditorSlots(slots)
        guard next != settings else { return false }
        settings = next
        return true
    }

    // MARK: VoiceOver 문구

    private func stripAccessibilityValue(_ tool: ToolbarTool, slot: Position) -> String {
        // 클립보드의 「전체 접근 권한 필요」는 자물쇠 배지를 소리로 옮긴 것이라 배지와 함께 뺐다(2026-12-08 사장님 결정)
        var parts = ["\(slot.page + 1)페이지, \(slot.index + 1)번째 칸"]
        // 이 칸만 뺄 수 없다 — 왜인지 들리지 않으면 고장으로 읽힌다(토스트와 같은 말)
        if !tool.isToggleableInSettings { parts.append(Self.bibleSwitchHintSpoken) }
        return parts.joined(separator: ", ")
    }

    private func paletteAccessibilityValue(_ tool: ToolbarTool, saved: Slots) -> String {
        guard let slot = saved.position(of: tool) else { return "툴바에 없음" }
        return "툴바 \(slot.page + 1)페이지에 있음"
    }
}

/// 도구 줄을 미는 중인 가로 거리(pt).
///
/// **왜 `@State` 값이 아니라 관찰 객체인가** (2026-12-07 사장님 실기 「뚝뚝 끊긴다」): 손가락이 움직일 때마다 바뀌는 값을
/// 편집 화면(`ToolbarOrderPreview`)의 상태로 두면 화면 전체 — 배치 계산·목록 칸·페이지 점·터치 층 — 가 매번 다시 그려진다.
/// 이 객체의 `x`는 `StripPagesOffset`의 본문만 읽으므로(Observation은 읽은 곳만 다시 그린다) 미는 동안 줄의 위치만 바뀐다.
/// 편집 화면 본문에서 `x`를 읽지 않는다 — 읽는 순간 다시 화면 전체가 따라 그려진다.
@Observable
@MainActor
final class ToolbarStripSwipe {
    var x: CGFloat = 0
}

/// 두 페이지를 이은 줄을 지금 페이지 + 미는 거리만큼 옮긴다 — `ToolbarStripSwipe.x`를 읽는 **유일한** 본문
private struct StripPagesOffset<Content: View>: View {
    let swipe: ToolbarStripSwipe
    let page: Int
    let pageCount: Int
    let width: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        let drag = ToolbarPageTurn.visibleOffset(translation: Double(swipe.x), current: page, pageCount: pageCount)
        content.offset(x: -CGFloat(page) * width + CGFloat(drag))
    }
}
