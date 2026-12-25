/// 칸을 옮기는 사이 **무엇을 보일지** 정한다(v1.6.0, PDR `docs/v1.0.0/design-reviews/auto-capitalization.md` 마지막 개정).
///
/// 사파리에서 칸을 옮기면 새 칸에 이어지기 전 약 10ms 동안 프록시가 **어느 칸의 것도 아닌 값**을 준다 — 종류는 앞 칸 그대로이고 리턴 키와
/// 대문자 규칙은 기본값, 커서 앞 글은 없다. 그대로 걸면 이메일 칸으로 들어가는 도중에 일반 칸의 대문자 자판이 한 장 스친다(SE2 실기).
/// 진짜 빈 일반 칸과 다른 것은 하나뿐이다 — **문서 번호(`documentIdentifier`)가 비어 있다.**
///
/// - 번호가 비면 「아직 모름」이다. 앞 칸의 것을 보이고, 번호가 오면 한 번에 바꾼다.
/// - 이번에 뜬 뒤로 번호를 준 적이 없으면 기다리지 않는다 — 새로 뜰 때는 보여 줄 앞 칸이 없고, 번호를 안 주는 앱은 온 값 그대로 동작한다.
/// - `FieldTraitsWait.limit`이 지나도 안 오면 그만 기다린다(`stopWaiting`). 번호가 다시 올 때까지 그대로다.
public struct FieldTraitsTracker<Traits> {

    /// 화면에 보일 칸의 정보
    public private(set) var shown: Traits
    /// 새 칸을 기다리는 중인가 — 이 동안에는 자동 대문자도 멈춘다(`InputController.holdsAutoCapitalization`)
    public private(set) var isWaiting = false
    /// 번호가 비었을 때 곧 올 것으로 볼 것인가
    private var expectsDocument = false

    public init(_ traits: Traits) { shown = traits }

    /// 앱 값을 읽을 때마다 부른다.
    /// - Parameters:
    ///   - hasDocument: 문서 번호가 있나
    ///   - isAppearing: 키보드가 새로 뜬 것인가
    public mutating func update(_ reported: Traits, hasDocument: Bool, isAppearing: Bool) {
        if hasDocument || isAppearing { expectsDocument = hasDocument }
        isWaiting = !hasDocument && expectsDocument
        if !isWaiting { shown = reported }
    }

    /// 그만 기다린다 — 다음 `update`부터 번호가 비어 있어도 온 값을 보인다
    public mutating func stopWaiting() {
        expectsDocument = false
        isWaiting = false
    }
}

/// 새 칸을 기다리는 시간
public enum FieldTraitsWait {
    /// 실측은 7.5~19ms(SE2, iOS 17.0.3 사파리, 58번). 다섯 배를 둔다 — 끝내 안 오는 앱에서 앞 칸의 숫자 패드가 남아 보일 만큼 길지 않다
    public static let limit: Duration = .milliseconds(100)
}
