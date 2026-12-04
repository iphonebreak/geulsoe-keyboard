import SwiftUI
import TadakDomain

/// 페이지 점 치수 — 툴바 46pt의 아이콘 아래 여백(약 10pt) 안에 들어간다
enum ToolPageDots {
    static let diameter: CGFloat = 5
    static let spacing: CGFloat = 6
    static let bottomInset: CGFloat = 3
    static let currentOpacity: Double = 0.6
    static let otherOpacity: Double = 0.22
}

/// 툴바 페이지 넘김 판정 — 그리는 쪽(`ToolPagesRow`)과 떼어 시험한다(`ToolPageSwipeTests`).
enum ToolPageSwipe {
    /// 버튼 누르기와 가르는 최소 이동(pt) — 이보다 덜 움직이면 버튼 탭이다
    static let minimumDistance: CGFloat = 12
    /// 이만큼(행 폭 대비) 넘게 밀고 떼면 넘긴다
    static let distanceRatio: CGFloat = 0.25
    /// 짧게 밀어도 빠르게 튕겨 예상 끝 위치가 이만큼(행 폭 대비) 넘으면 넘긴다
    static let predictedRatio: CGFloat = 0.5
    /// 첫 페이지 앞·끝 페이지 뒤로 밀 때 손가락을 따라오는 비율
    static let edgeResistance: CGFloat = 0.3
    /// 손을 뗀 뒤 제자리·다음 페이지로 가는 움직임
    static let settle = Animation.spring(response: 0.3, dampingFraction: 0.9)

    /// 페이지 번호를 범위 안으로 — 페이지 수가 줄었으면 마지막 페이지
    static func clamped(_ page: Int, pageCount: Int) -> Int {
        min(max(page, 0), max(pageCount - 1, 0))
    }

    /// 손을 뗄 때 멈출 페이지. 두 방향 조건이 함께 서면(멀리 밀었다가 반대로 튕김) 움직이지 않는다.
    static func targetPage(current: Int, pageCount: Int, translation: CGFloat,
                           predicted: CGFloat, width: CGFloat) -> Int {
        guard pageCount > 1 else { return 0 }
        let start = clamped(current, pageCount: pageCount)
        guard width > 0 else { return start }
        let forward = translation < -width * distanceRatio || predicted < -width * predictedRatio
        let backward = translation > width * distanceRatio || predicted > width * predictedRatio
        if forward, !backward { return min(start + 1, pageCount - 1) }
        if backward, !forward { return max(start - 1, 0) }
        return start
    }

    /// 미는 동안 행이 움직일 거리 — 넘어갈 페이지가 없는 쪽으로는 덜 따라온다
    static func visibleOffset(translation: CGFloat, current: Int, pageCount: Int) -> CGFloat {
        let pastStart = current <= 0 && translation > 0
        let pastEnd = current >= pageCount - 1 && translation < 0
        return pastStart || pastEnd ? translation * edgeResistance : translation
    }

    /// VoiceOver가 읽는 지금 페이지
    static func spokenPosition(page: Int, pageCount: Int) -> String {
        "\(pageCount)페이지 중 \(page + 1)페이지"
    }
}

/// 툴바 도구 행 **두 페이지 넘김** (v1.5.0, PDR `docs/design-reviews/toolbar-pages.md`).
///
/// 페이지마다 한 페이지 도구 행과 같은 배치다(`toolRowMaxWidth`로 묶어 가운데). 옆으로 밀면 한 페이지씩 넘어가고,
/// 아래쪽 가운데에 페이지 점이 지금 페이지를 보인다. 조립 지점은 페이지가 **둘일 때만** 이 뷰를 쓴다 — 하나면 지금 그대로의 한 줄.
///
/// **지금 페이지는 바깥(`KeyboardViewState.toolPage`)이 쥐고, 이 뷰는 그 번호대로만 그린다**(`offset`). 시스템 스크롤 뷰를 쓰지 않는다 —
/// 스크롤 위치라는 숨은 상태가 없어야 「키보드가 뜰 때 1페이지」(조립 지점이 0을 넣음)와 「후보가 가렸다 비켜도 보던 페이지」
/// (행이 새로 만들어져도 같은 번호)가 레이아웃·뷰 재사용과 무관하게 지켜진다. 렌더 시험이 번호대로 그려지는지 본다.
///
/// **VoiceOver:** 지금 페이지의 도구만 읽고, 페이지 점이 「도구 페이지, 2페이지 중 1페이지」 조절 요소다(위아래로 쓸어 넘김).
/// 세 손가락 쓸기도 넘긴다(`accessibilityScrollAction`).
struct ToolPagesRow<Content: View>: View {

    let pages: [[ToolbarTool]]
    @Binding var currentPage: Int
    let dotColor: Color
    @ViewBuilder let content: ([ToolbarTool]) -> Content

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
            .gesture(swipe(width: width))
        }
        .clipped()
        .overlay(alignment: .bottom) { dots }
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

    /// 페이지 점 — 손으로는 누르지 않는다. VoiceOver에는 페이지를 넘기는 조절 요소다
    private var dots: some View {
        HStack(spacing: ToolPageDots.spacing) {
            ForEach(pages.indices, id: \.self) { index in
                Circle()
                    .fill(dotColor.opacity(index == shown ? ToolPageDots.currentOpacity : ToolPageDots.otherOpacity))
                    .frame(width: ToolPageDots.diameter, height: ToolPageDots.diameter)
            }
        }
        .padding(.bottom, ToolPageDots.bottomInset)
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
    }
}
