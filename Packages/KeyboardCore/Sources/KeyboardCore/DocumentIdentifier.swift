import Foundation

/// 커서가 있는 문서의 번호를 **비어 있어도 죽지 않게** 읽는다.
///
/// `UITextDocumentProxy.documentIdentifier`는 Swift에서 빈 값이 없는 `UUID`로 보이지만, 칸에 이어지지 않은 동안 실제로는 비어 있다
/// (키보드가 붙기 전, 칸을 옮기는 약 10ms — SE2 실기, iOS 17.0.3). 그때 Swift 이름으로 바로 읽으면 nil을 `UUID`로 바꾸다 프로세스가 죽는다.
/// 그래서 Objective-C로 불러 빈 값을 nil로 받는다. 조립 지점은 이것만 쓴다(`KeyboardControllerWiringTests`가 지킨다).
public enum DocumentIdentifier {
    /// - Parameter getter: 컴파일러가 이름을 확인하는 `#selector(getter:)` — 글자로 적는 `value(forKey:)`는 이름이 바뀌어도 빌드가 된다
    @MainActor
    public static func read(from proxy: AnyObject, getter: Selector) -> UUID? {
        proxy.perform(getter)?.takeUnretainedValue() as? UUID
    }
}
