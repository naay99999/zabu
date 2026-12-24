import Foundation

public enum ResourceBundle {
    /// `Bundle.module` looks beside the app and in the build folder of the Mac that built it, but a signed app keeps its
    /// resources inside. Without this the app only starts on the Mac it was built on.
    public static func named(_ name: String, else module: @autoclosure () -> Bundle) -> Bundle {
        Bundle.main.url(forResource: name, withExtension: "bundle").flatMap(Bundle.init(url:)) ?? module()
    }

    static let core = named("Zabu_ZabuCore", else: .module)
}
