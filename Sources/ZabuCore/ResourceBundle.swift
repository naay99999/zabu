import Foundation

public enum ResourceBundle {
    /// `Bundle.module` looks beside the app and in the build folder of the Mac that built it, but a signed app keeps its
    /// resources inside. Without this the app only starts on the Mac it was built on.
    /// Nil when an app has lost them, because `Bundle.module` would end it.
    public static func named(_ name: String, in main: Bundle = .main, else module: @autoclosure () -> Bundle) -> Bundle? {
        if let url = main.url(forResource: name, withExtension: "bundle"), let bundle = Bundle(url: url) { return bundle }
        return main.bundleURL.pathExtension == "app" ? nil : module()
    }

    static let core = named("Zabu_ZabuCore", else: .module)
}
