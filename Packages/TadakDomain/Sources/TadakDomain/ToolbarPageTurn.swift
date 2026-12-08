// 툴바 페이지 넘김 판정 — 키보드 툴바(KeyboardUI `ToolPageSwipe`)와 설정 앱 도구 편집 미리보기(`ToolbarOrderPreview`)가 같이 쓴다
// (v1.5.0, PDR `docs/v1.5.0/design-reviews/toolbar-pages.md`). 두 화면이 같은 손맛으로 넘어가도록 식을 한 곳에 둔다.
// 단위는 pt. 그리는 쪽(SwiftUI 제스처·애니메이션)은 각 화면에 남는다.

/// 얼마나 밀면 넘기는지, 끝에서 얼마나 덜 따라오는지, 범위 자르기
public enum ToolbarPageTurn {
    /// 이만큼(행 폭 대비) 넘게 밀고 떼면 넘긴다
    public static let distanceRatio = 0.25
    /// 짧게 밀어도 빠르게 튕겨 예상 끝 위치가 이만큼(행 폭 대비) 넘으면 넘긴다
    public static let predictedRatio = 0.5
    /// 첫 페이지 앞·끝 페이지 뒤로 밀 때 손가락을 따라오는 비율
    public static let edgeResistance = 0.3

    /// 손을 뗀 뒤 **스크롤 뷰처럼 감속하며 더 갈 거리**를 더한 예상 끝 거리 — 설정 앱 미리보기(UIKit 끌기)용.
    /// 키보드 툴바는 SwiftUI가 주는 `predictedEndTranslation`을 그대로 쓴다.
    ///
    /// 식은 WWDC 2018 「Designing Fluid Interfaces」의 투영: 빠르기(pt/초) / 1000 × 율 / (1 − 율).
    /// `decelerationRate`는 1밀리초마다 남는 빠르기 비율이고, 조립 지점이 `UIScrollView.DecelerationRate.normal`에서 읽어 넘긴다.
    /// (2026-12-07 사장님 실기 「길게 밀어야 넘어간다」 — 처음엔 빠르기 × 0.2초로 짧게 잡아 가볍게 튕기면 제자리로 돌아왔다.)
    /// 율이 0~1 밖이면 더 가지 않는다(민 거리 그대로).
    public static func predictedTranslation(translation: Double, velocity: Double, decelerationRate: Double) -> Double {
        guard decelerationRate > 0, decelerationRate < 1 else { return translation }
        return translation + velocity / 1000 * decelerationRate / (1 - decelerationRate)
    }

    /// 페이지 번호를 범위 안으로 — 페이지 수가 줄었으면 마지막 페이지
    public static func clamped(_ page: Int, pageCount: Int) -> Int {
        min(max(page, 0), max(pageCount - 1, 0))
    }

    /// 손을 뗄 때 멈출 페이지. 두 방향 조건이 함께 서면(멀리 밀었다가 반대로 튕김) 움직이지 않는다.
    public static func targetPage(current: Int, pageCount: Int, translation: Double,
                                  predicted: Double, width: Double) -> Int {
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
    public static func visibleOffset(translation: Double, current: Int, pageCount: Int) -> Double {
        let pastStart = current <= 0 && translation > 0
        let pastEnd = current >= pageCount - 1 && translation < 0
        return pastStart || pastEnd ? translation * edgeResistance : translation
    }
}
