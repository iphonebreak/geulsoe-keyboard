import SwiftUI
import TadakDomain

/// 다른 페이지가 있다는 표시 — **그쪽 가장자리의 그림자**(2026-12-07 사장님 결정, 페이지 점 대신 — 네이버 키보드도 점이 없다).
///
/// 색은 검정이 아니라 **테마 글자 색**이다 — 어두운 테마 배경은 순수 검정(`#000000`)까지 있어 검은 그림자는 안 보인다.
/// 밝은 테마에서는 어두운 그림자, 어두운 테마에서는 옅은 밝은 그늘로 보인다.
///
/// 모양은 배경이 정한다. 네모 배경은 위아래가 꽉 찬 띠이고, 칠하지 않거나 둥근 배경은 **위아래와 안쪽이 서서히 사라지는 반달**이다 —
/// 기댈 네모가 없으면 띠가 판 위에 뜬 덩어리로 보인다(듀오 확인 2026-12-18, 시안 `docs/v1.6.0/design/keys-only-theme/review.md`).
enum ToolPageEdgeShadow {
    /// 가장자리 끝의 진하기(글자 색 기준) — 안쪽으로 갈수록 0
    static let edgeOpacity: Double = 0.22

    /// 그리는 폭(pt) — 띠는 끝 도구 아이콘 가장자리에 살짝 걸리는 정도. 반달은 중심이 바깥쪽 변이라 **절반(14pt)만** 보인다
    static func width(on backdrop: KeyboardBackdrop) -> CGFloat { backdrop == .square ? 22 : 28 }

    /// 네모 하나에 칠할 그라데이션 — 배경 모양이 바뀌어도 뷰는 그대로이고 칠만 바뀐다
    static func fill(_ color: Color, outer edge: HorizontalEdge, on backdrop: KeyboardBackdrop) -> AnyShapeStyle {
        let outer: UnitPoint = edge == .leading ? .leading : .trailing
        guard backdrop != .square else {
            return AnyShapeStyle(LinearGradient(colors: [color.opacity(edgeOpacity), color.opacity(0)],
                                                startPoint: outer, endPoint: edge == .leading ? .trailing : .leading))
        }
        // 끝 0.5 = 틀의 절반이 반지름 — 위아래 끝이 정확히 0이라 모서리를 깎을 것이 없다
        return AnyShapeStyle(EllipticalGradient(stops: fadeStops(color), center: outer, startRadiusFraction: 0, endRadiusFraction: 0.5))
    }

    /// 가운데에서 끝까지 옅어지는 자리 아홉. 두 색만 이으면 끝에 테가 남아 양 끝이 완만한 곡선으로 잇는다
    private static func fadeStops(_ color: Color) -> [Gradient.Stop] {
        let steps = 8
        return (0...steps).map { step in
            let t = Double(step) / Double(steps)
            return Gradient.Stop(color: color.opacity(edgeOpacity * (1 - t) * (1 - t) * (1 + 2 * t)), location: CGFloat(t))
        }
    }
}

/// 툴바 페이지 넘김 판정 — 그리는 쪽(`ToolPagesRow`)과 떼어 시험한다(`ToolPageSwipeTests`).
/// 넘길지·끝에서 덜 따라오기·범위 자르기 식은 TadakDomain `ToolbarPageTurn` 하나다 — 설정 앱 도구 편집 미리보기와 같은 손맛(2026-12-07).
enum ToolPageSwipe {
    /// 버튼 누르기와 가르는 최소 이동(pt) — 이보다 덜 움직이면 버튼 탭이다
    static let minimumDistance: CGFloat = 12
    /// 손을 뗀 뒤 제자리·다음 페이지로 가는 움직임
    static let settle = Animation.spring(response: 0.3, dampingFraction: 0.9)

    /// 페이지 번호를 범위 안으로 — 페이지 수가 줄었으면 마지막 페이지
    static func clamped(_ page: Int, pageCount: Int) -> Int {
        ToolbarPageTurn.clamped(page, pageCount: pageCount)
    }

    /// 손을 뗄 때 멈출 페이지. 두 방향 조건이 함께 서면(멀리 밀었다가 반대로 튕김) 움직이지 않는다.
    static func targetPage(current: Int, pageCount: Int, translation: CGFloat,
                           predicted: CGFloat, width: CGFloat) -> Int {
        ToolbarPageTurn.targetPage(current: current, pageCount: pageCount, translation: Double(translation),
                                   predicted: Double(predicted), width: Double(width))
    }

    /// 미는 동안 행이 움직일 거리 — 넘어갈 페이지가 없는 쪽으로는 덜 따라온다
    static func visibleOffset(translation: CGFloat, current: Int, pageCount: Int) -> CGFloat {
        CGFloat(ToolbarPageTurn.visibleOffset(translation: Double(translation), current: current, pageCount: pageCount))
    }

    /// 그 가장자리에 그림자를 그릴지 — 그쪽으로 넘어갈 페이지가 있을 때만(범위 밖 번호는 `clamped`처럼 마지막 페이지)
    static func showsShadow(_ edge: HorizontalEdge, page: Int, pageCount: Int) -> Bool {
        guard pageCount > 1 else { return false }
        let current = clamped(page, pageCount: pageCount)
        switch edge {
        case .leading: return current > 0
        case .trailing: return current < pageCount - 1
        }
    }

    /// VoiceOver가 읽는 지금 페이지
    static func spokenPosition(page: Int, pageCount: Int) -> String {
        "\(pageCount)페이지 중 \(page + 1)페이지"
    }
}

/// 툴바 도구 행 **두 페이지 넘김** (v1.5.0, PDR `docs/v1.5.0/design-reviews/toolbar-pages.md`).
///
/// 페이지마다 한 페이지 도구 행과 같은 배치다(칸 수 — 늘 6칸 — 로 `toolRowMaxWidth`를 묶어 가운데, 빈칸은 투명한 칸). 옆으로 밀면 한 페이지씩 넘어가고,
/// **다른 페이지가 있는 쪽 가장자리에 그림자**가 진다(1페이지는 오른쪽, 2페이지는 왼쪽 — `ToolPageEdgeShadow`, 페이지 점은 없다).
/// 조립 지점은 페이지가 **둘일 때만** 이 뷰를 쓴다 — 하나면 지금 그대로의 한 줄.
///
/// **지금 페이지는 바깥(`KeyboardViewState.toolPage`)이 쥐고, 이 뷰는 그 번호대로만 그린다**(`offset`). 시스템 스크롤 뷰를 쓰지 않는다 —
/// 스크롤 위치라는 숨은 상태가 없어야 「키보드가 뜰 때 1페이지」(조립 지점이 0을 넣음)와 「후보가 가렸다 비켜도 보던 페이지」
/// (행이 새로 만들어져도 같은 번호)가 레이아웃·뷰 재사용과 무관하게 지켜진다. 렌더 시험이 번호대로 그려지는지 본다.
///
/// **VoiceOver:** 지금 페이지의 도구만 읽고, 보이는 가장자리 그림자가 「도구 페이지, 2페이지 중 1페이지」 조절 요소다(위아래로 쓸어 넘김).
/// 세 손가락 쓸기도 넘긴다(`accessibilityScrollAction`).
struct ToolPagesRow<Content: View>: View {

    let pages: [[ToolbarTool?]]
    @Binding var currentPage: Int
    /// 가장자리 그림자 색 — 테마 글자 색(`ToolPageEdgeShadow` 참고)
    let shadowColor: Color
    /// 페이지 안쪽 좌우 여백 — 조립 지점이 이 행을 툴바 여백까지 넓혀 놓고(`padding(-여백)`) 같은 값을 넘긴다.
    /// 도구 배치는 한 페이지 줄과 같고, 그림자와 넘김 잘림은 화면 끝에서 일어난다.
    var pageInset: CGFloat = 0
    /// 배경 모양 — 그림자의 모양을 정한다(`ToolPageEdgeShadow`)
    var backdrop: KeyboardBackdrop = .square
    @ViewBuilder let content: ([ToolbarTool?]) -> Content

    /// 미는 중인 가로 거리 — 손을 떼거나 터치가 취소되면 저절로 0으로 돌아간다
    @GestureState(resetTransaction: Transaction(animation: ToolPageSwipe.settle))
    private var dragX: CGFloat = 0

    private var shown: Int { ToolPageSwipe.clamped(currentPage, pageCount: pages.count) }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            HStack(spacing: 0) {
                ForEach(pages.indices, id: \.self) { index in
                    HStack(spacing: KeyboardMetrics.toolButtonSpacing) {
                        content(pages[index])
                    }
                    .frame(maxWidth: KeyboardMetrics.toolRowMaxWidth(count: pages[index].count))
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, pageInset)
                    .frame(width: width, height: proxy.size.height)
                    // 보이지 않는 페이지는 누를 수도, VoiceOver가 읽을 수도 없다
                    .allowsHitTesting(index == shown)
                    .accessibilityHidden(index != shown)
                }
            }
            .offset(x: -CGFloat(shown) * width
                    + ToolPageSwipe.visibleOffset(translation: dragX, current: shown, pageCount: pages.count))
            .frame(width: width, height: proxy.size.height, alignment: .leading)
            .contentShape(Rectangle())
            // ★ 도구 버튼보다 **먼저** 판정한다(2026-12-07 사장님 실기 「밀면 아이콘이 눌린다」). 보통 `.gesture`면 안쪽 버튼이 우선이라
            // 밀어도 버튼 누름이 취소되지 않고, 손을 뗄 때 아이콘 위면 그 도구가 실행됐다(커서 이동·키보드 내리기 등).
            // 넘김이 `minimumDistance`만큼 움직여 인정되면 버튼 누름은 취소되고, 그만큼 움직이지 않고 떼면 넘김이 실패해 버튼이 눌린다
            .highPriorityGesture(swipe(width: width))
        }
        .clipped()
        .overlay(alignment: .leading) { edgeShadow(.leading) }
        .overlay(alignment: .trailing) { edgeShadow(.trailing) }
        .accessibilityElement(children: .contain)
        .accessibilityScrollAction { edge in
            switch edge {
            case .trailing: turn(by: 1, announces: true)
            case .leading: turn(by: -1, announces: true)
            default: break
            }
        }
    }

    private func swipe(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: ToolPageSwipe.minimumDistance)
            .updating($dragX) { value, state, _ in state = value.translation.width }
            .onEnded { value in
                let target = ToolPageSwipe.targetPage(
                    current: shown, pageCount: pages.count, translation: value.translation.width,
                    predicted: value.predictedEndTranslation.width, width: width)
                withAnimation(ToolPageSwipe.settle) { currentPage = target }
            }
    }

    private func turn(by step: Int, announces: Bool) {
        let target = ToolPageSwipe.clamped(shown + step, pageCount: pages.count)
        guard target != shown else { return }
        withAnimation(ToolPageSwipe.settle) { currentPage = target }
        if announces {
            AccessibilityNotification.PageScrolled(
                ToolPageSwipe.spokenPosition(page: target, pageCount: pages.count)).post()
        }
    }

    /// 가장자리 그림자 — 그쪽에 다른 페이지가 있을 때만 보인다(넘길 때 함께 흐려지고 짙어진다). 손으로는 누르지 않는다(도구 탭을 막지 않음).
    /// VoiceOver에는 보이는 쪽 그림자가 페이지를 넘기는 조절 요소다(안 보이는 쪽은 숨김).
    private func edgeShadow(_ edge: HorizontalEdge) -> some View {
        let visible = ToolPageSwipe.showsShadow(edge, page: shown, pageCount: pages.count)
        // 배경 모양으로 뷰를 가르지 않는다 — 미는 중에 설정이 바뀌거나 화면을 접고 펴도 구조가 그대로여야 손가락이 안 떨어진다
        return Rectangle()
            .fill(ToolPageEdgeShadow.fill(shadowColor, outer: edge, on: backdrop))
            .frame(width: ToolPageEdgeShadow.width(on: backdrop))
            .opacity(visible ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityElement()
        .accessibilityLabel("도구 페이지")
        .accessibilityValue(ToolPageSwipe.spokenPosition(page: shown, pageCount: pages.count))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: turn(by: 1, announces: false)
            case .decrement: turn(by: -1, announces: false)
            @unknown default: break
            }
        }
            .accessibilityHidden(!visible)
    }
}
