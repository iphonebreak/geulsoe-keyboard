import SwiftUI

extension View {

    /// 이 내용을 담은 스크롤 뷰의 '화면 위쪽을 누르면 맨 위로' 장치를 끈다 — 키보드의 **모든** `ScrollView` 내용 맨 끝에 건다.
    ///
    /// **왜 (실측 2026-12-17, iOS 27.1):** '맨 위로'가 켜진 스크롤 뷰가 하나라도 화면에 있으면 시스템이 키보드 창 위 64pt에 탭 인식기를 붙인다.
    /// 그 상태에서 맨 위 16pt(툴바 위 끝)를 한 번 누르면 위 64pt 안의 버튼 — 툴바 아이콘, 이모지 분류 탭 — 이 판을 닫을 때까지 모두 안 눌린다.
    /// 근거 `docs/v1.6.0/release/verify-duo-edge-band.md` '이모지 판 윗부분이 안 눌림'.
    ///
    /// **어느 iOS에서:** 실행해 본 것은 27.1의 증상뿐이고, SE2(iOS 17.0.3)에서는 나지 않았다. UIKit 코드를 읽어 보면 맨 위 16pt에서
    /// 다른 누름을 막는 값이 27.1에만 있고 27.0에는 없다 — 27.1부터로 보이지만 27.0에서 눌러 보지는 않았다(`verify-panel-top-tap.md`).
    ///
    /// - SwiftUI에는 이 장치를 끄는 수식어가 없다. 내용 **안쪽**에 크기 없는 뷰를 넣어 자기를 담은 스크롤 뷰를 찾게 한다
    ///   (바깥에 걸면 스크롤 뷰가 조상이 아니라 찾지 못한다)
    /// - `.id`로 스크롤 뷰를 새로 만들면 내용도, 이 뷰도 새로 만들어져 그때마다 다시 꺼진다
    /// - 배경에 크기 0으로 두어 크기·스크롤 자리·그림·VoiceOver 순서가 바뀌지 않는다. macOS(시험·렌더)에서는 아무 일도 하지 않는다
    /// - 빠뜨린 자리는 `ScrollToTopOptOutTests`가 잡는다
    func optsOutOfScrollToTop() -> some View {
        #if os(iOS)
        background {
            ScrollToTopOptOut()
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        #else
        self
        #endif
    }
}

#if os(iOS)
import UIKit

private struct ScrollToTopOptOut: UIViewRepresentable {

    func makeUIView(context: Context) -> ScrollToTopOptOutView { ScrollToTopOptOutView() }

    func updateUIView(_ view: ScrollToTopOptOutView, context: Context) {}
}

/// 자기를 담은 가장 가까운 `UIScrollView`의 `scrollsToTop`을 끄는 빈 뷰.
///
/// **때:** 부모에 붙을 때와 창에 붙을 때 두 번 본다. 창에 붙기 전에 끄면 시스템은 그 스크롤 뷰를 아예 등록하지 않고,
/// 붙은 뒤에 꺼도 그 자리에서 등록을 푼다 — 어느 쪽이 먼저든 같은 실행 차례 안에서 끝나 그 사이에 누름이 끼지 못한다.
final class ScrollToTopOptOutView: UIView {

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        turnOff()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        turnOff()
    }

    private func turnOff() {
        var ancestor = superview
        while let view = ancestor {
            if let scrollView = view as? UIScrollView {
                scrollView.scrollsToTop = false
                return
            }
            ancestor = view.superview
        }
    }
}
#endif
