import Foundation

extension Bundle {
    /// Cabinet's resources. A packaged app carries them in Contents/Resources, where SwiftPM's generated
    /// `Bundle.module` never looks: it would fall back to the absolute build directory, which an installed
    /// app must not depend on. `swift test` and `swift run` have no such bundle and use `Bundle.module`.
    static let cabinetResources: Bundle = Bundle.main.url(forResource: "Cabinet_Cabinet", withExtension: "bundle")
        .flatMap(Bundle.init(url:)) ?? .module
}
