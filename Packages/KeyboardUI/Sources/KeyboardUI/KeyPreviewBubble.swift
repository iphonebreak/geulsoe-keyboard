import SwiftUI

/// 확대 미리보기 상자의 **자리** — 키보드 뷰 위·옆 경계 밖으로 넘지 않게 한다(2026-12-08 사장님 실기, iPhone 15 Pro).
///
/// 증상: 전화번호 칸(숫자 패드)의 맨 윗줄 '2'를 누르면 상자 윗부분 약 10pt가 키보드 위 경계에서 잘렸다(글자는 상자 아래쪽이라 남았다).
/// 같은 원리로 맨 왼쪽·오른쪽 열 키는 상자가 키보다 넓은 만큼 옆 경계 밖으로 나갔다(숫자 패드 '1'·'3' 약 12pt, 문자 'q'·'p' 약 3pt).
/// 키보드 익스텐션은 자기 뷰 밖을 그릴 수 없다. 상자는 키 윗변에서 `gap`만큼 위에 뜨는데, 맨 윗줄 키 위에는 툴바 46pt뿐이다 —
/// 숫자 패드 키(125 × 48.75)의 상자는 52.2pt라 52.2 + 4 = 56.2pt가 필요해 10pt 남짓 잘렸다.
///
/// **크기는 그대로 두고**(사장님 요구) 모자란 만큼만 내린다 — 상자 윗변이 뷰 위 경계에서 `topMargin` 아래에 온다.
/// 내린 만큼 상자가 누른 키 윗부분을 덮는다(괜찮다고 정했다). 가로도 같은 방식으로 모자란 만큼만 안쪽으로 민다(`offsetX`).
/// 공간이 충분하면 예전 자리 그대로다. 내려온 상자가 옆 키에 가리지 않게 하는 것은 `KeyCapView`의 `zIndex`다.
enum KeyPreviewPlacement {

    /// 키보드 루트의 좌표 공간 이름 — `KeyboardRootView`가 단다. 이 공간에서 키 윗변의 y = 키 위에 남은 공간이다.
    /// 한 손 키보드에서도 루트는 **키보드 뷰 전체**(키패드 폭이 아니다)라 빈자리 쪽으로는 상자가 나가도 된다
    static let rootSpace = "keyboardRoot"
    /// 상자 아래변과 키 윗변 사이 간격(예전 `-(height + 4)`의 4)
    static let gap: CGFloat = 4
    /// 내릴 때 상자 윗변과 키보드 뷰 위 경계 사이 여백
    static let topMargin: CGFloat = 2
    /// 옆으로 밀 때 상자 옆변과 키보드 뷰 옆 경계 사이 여백
    static let sideMargin: CGFloat = 2

    /// 상자의 y 오프셋(키 윗변 기준, 위가 음수).
    ///
    /// - `spaceAbove`: 키보드 루트 좌표에서 키 윗변의 y. nil이면 예전 자리 그대로 — `GeometryProxy.bounds(of:)`는 조상에
    ///   그 이름의 좌표 공간이 없을 때 nil을 준다(루트 뷰 밖에서 키캡을 그린 경우. `frame(in:)`과 달리 전역 좌표로 바꿔 주지 않는다).
    /// - 들어 올릴 양 = min(상자 높이 + 간격, 위 공간 − 여백)이되 0 아래로는 가지 않는다 — 공간이 여백보다도 작으면 상자를
    ///   키 윗변에 맞춰 둔다(키 아래로 내리지 않는다. 키는 뷰 안에 있으므로 상자 윗변도 뷰 안이다).
    static func offsetY(boxHeight: CGFloat, spaceAbove: CGFloat?) -> CGFloat {
        let full = boxHeight + gap
        guard let spaceAbove else { return -full }
        return -min(full, max(0, spaceAbove - topMargin))
    }

    /// 상자의 x 오프셋(키 가운데 기준, 오른쪽이 양수).
    ///
    /// 상자는 키 가운데에 놓여 양옆으로 `(상자 폭 − 키 폭) / 2`씩 넘친다. 한쪽 공간(키 옆변 ~ 뷰 옆 경계)이 넘침 + 여백보다 작으면
    /// **모자란 만큼만** 반대쪽으로 민다 — 상자 옆변이 뷰 경계에서 `sideMargin` 안쪽에 온다.
    /// 식: 모자람 = (상자 폭 − 키 폭) / 2 + 여백 − 공간. 왼쪽이 모자라면 +모자람, 아니고 오른쪽이 모자라면 −모자람, 둘 다 아니면 0.
    /// - `roomLeft`·`roomRight`: 루트 좌표에서 키 왼변의 x, 뷰 오른 경계 − 키 오른변. nil이면(루트 공간 밖) 그대로.
    /// - 뷰가 상자보다 좁아 양쪽이 다 모자라면 왼변을 살린다(오른쪽으로만 민다) — 키보드 뷰는 상자보다 늘 넓어 실제로는 없는 경우다.
    /// - 상자가 키보다 좁으면 넘침이 음수(옆변이 키 안쪽)라, 그 안쪽 거리가 여백 이상이면 끝 열이어도 움직이지 않는다.
    static func offsetX(boxWidth: CGFloat, keyWidth: CGFloat, roomLeft: CGFloat?, roomRight: CGFloat?) -> CGFloat {
        guard let roomLeft, let roomRight else { return 0 }
        let overflow = (boxWidth - keyWidth) / 2
        let shortLeft = overflow + sideMargin - roomLeft
        if shortLeft > 0 { return shortLeft }
        let shortRight = overflow + sideMargin - roomRight
        if shortRight > 0 { return -shortRight }
        return 0
    }
}

extension EnvironmentValues {
    /// [시험 전용] 이 id의 키캡을 눌린 모습(확대 미리보기, 옅어진 바탕)으로 그린다 — 누름 상태는 키캡 안 `@State`라 렌더 시험이 밖에서 켤 수 없다.
    /// 제품 경로(키보드 조립 지점·`KeyboardRootView`)는 이 값을 넣지 않는다 — 기본 nil이면 키캡은 자기 누름 상태만 본다
    @Entry var keyPreviewPinnedKeyIDForTesting: String? = nil
}

/// 눌린 키 위에 뜨는 확대 미리보기 상자 — `KeyCapView`가 누를 때만 `overlay(alignment: .top)`로 단다.
///
/// 크기는 `KeyCapView.previewSize(keySize:)` 그대로(바꾸지 않았다), 자리(세로·가로)만 `KeyPreviewPlacement`가 정한다.
/// 위치는 상자 안의 `GeometryReader`가 그 프레임에서 바로 읽는다 — 상태(`@State`)에 담지 않아 한 번의 배치로 맞는 자리에 그려지고,
/// 키캡 쪽에는 아무 구조도 더하지 않는다.
struct KeyPreviewBubble: View {

    let label: String
    let keySize: CGSize
    let theme: ResolvedTheme

    var body: some View {
        let box = KeyCapView.previewSize(keySize: keySize)
        GeometryReader { proxy in
            // 루트 공간의 경계를 이 키(프록시) 좌표로 받는다 — 원점이 키 왼위 모서리라 -minX·-minY가 키의 루트 좌표다.
            // 루트 공간이 없으면 nil(위 `offsetY` 주석) → 예전 자리
            let root = proxy.bounds(of: .named(KeyPreviewPlacement.rootSpace))
            bubble(box: box)
                .offset(
                    x: KeyPreviewPlacement.offsetX(
                        boxWidth: box.width, keyWidth: proxy.size.width,
                        roomLeft: root.map { -$0.minX }, roomRight: root.map { $0.maxX - proxy.size.width }),
                    y: KeyPreviewPlacement.offsetY(boxHeight: box.height, spaceAbove: root.map { -$0.minY }))
                // 오버레이가 키 크기를 제안한다 — 상자를 키 폭 가운데, 키 윗변에 맞춘다(넘치는 폭은 양옆으로 고르게)
                .frame(width: proxy.size.width, alignment: .top)
        }
        .allowsHitTesting(false)
    }

    private func bubble(box: CGSize) -> some View {
        // 글자도 상자와 같은 비율로 (아이폰 34pt 기준)
        let glyph = (label.count > 1 ? 24.0 : 34.0) * (box.height / 52)
        // 오버레이는 부모(키) 폭을 제안하므로 ".com" 같은 다문자 라벨이 ".c…"로 잘렸다 (실기 피드백
        // 2026-09-04) — fixedSize로 고유 폭을 쓰고, 다문자는 글자를 낮춘다
        return Text(label)
            .font(.system(size: glyph))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(theme.keyText)
            .padding(.horizontal, 8)
            .frame(minWidth: box.width, minHeight: box.height)
            .background(theme.characterKey, in: .rect(cornerRadius: 8))
            .shadow(radius: 2)
    }
}
