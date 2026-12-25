import SwiftUI
import ZabuCore
import ZabuSystem

@main struct ZabuApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: delegate.model, windows: delegate.windows)
        } label: {
            Image(nsImage: MenuBarIcon.image(for: delegate.model.controller.status))
                .accessibilityLabel("Zabu: \(delegate.model.controller.status.label)")
        }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private(set) lazy var windows = Windows(model: model)
    private var signals: [any DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--self-test-rewrite") {
            Task {
                let hasResources = await model.selfTestResources()
                let rewrites = await model.selfTestRewriting()
                exit(hasResources && rewrites ? 0 : 1)
            }
            return
        }
        // `kill` and Ctrl-C would otherwise end the app without giving the mic key back.
        signals = [SIGTERM, SIGINT].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
            source.resume()
            return source
        }
        model.showModels = { [weak self] in
            self?.model.settingsTab = .models
            self?.windows.show(.settings)
        }
        Task {
            await model.start()
            if !model.isSetUp { windows.show(.onboarding) }
            if model.speech.status == .ready { await model.loadSpeech() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.shutDown()
    }

    /// Opening the app again is the way back in if the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        windows.show(model.isSetUp ? .settings : .onboarding)
        return false
    }
}

/// Plain windows, because a menu bar app has no scene that is always there to open them from.
@MainActor final class Windows: NSObject, NSWindowDelegate {
    enum Kind: CaseIterable { case onboarding, practice, howTo, settings, correction, example, history, about }

    private let model: AppModel
    private var open: [Kind: NSWindow] = [:]

    init(model: AppModel) {
        self.model = model
    }

    func show(_ kind: Kind) {
        // These always start from the latest text.
        if kind == .correction || kind == .example { close(kind) }
        // Only one of these can listen.
        let listening: [Kind] = [.onboarding, .practice, .howTo]
        if listening.contains(kind) { for other in listening where other != kind { close(other) } }
        let window = open[kind] ?? make(kind)
        open[kind] = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func close(_ kind: Kind) {
        open.removeValue(forKey: kind)?.close()
    }

    /// Only the practice windows report this. The next time starts from the beginning.
    func windowWillClose(_ notification: Notification) {
        open = open.filter { $0.value !== notification.object as? NSWindow }
        model.practice = nil
    }

    private func make(_ kind: Kind) -> NSWindow {
        let window: NSWindow
        switch kind {
        case .onboarding, .practice, .howTo:
            let session = PracticeSession(model: model, kind: kind == .onboarding ? .firstRun : kind == .practice ? .again : .howTo)
            let view = OnboardingView(model: model, session: session) { [weak self] in self?.close(kind) }
            window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = kind == .onboarding ? L("เริ่มใช้ Zabu", "Welcome to Zabu") : kind == .practice ? L("ฝึกกับซาบู", "Practise with Zabu") : L("วิธีใช้ซาบู", "How to Use Zabu")
            session.isFront = { [weak window] in NSApp.isActive && window?.isKeyWindow == true }
            model.practice = session
            window.delegate = self
        case .settings:
            window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(
                model: model, openHistory: { [weak self] in self?.show(.history) }, openPractice: { [weak self] in self?.show(.practice) })))
            window.title = L("ตั้งค่า Zabu", "Zabu Settings")
        case .correction:
            let view = CorrectionView(
                model: model, original: model.lastEntry?.transcript ?? "",
                replacements: model.lastEntry?.replacements ?? []) { [weak self] in self?.close(.correction) }
            window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = L("แก้ข้อความล่าสุด", "Correct the Latest Text")
        case .example:
            let view = ExampleView(model: model, entry: model.lastEntry ?? HistoryEntry(transcript: "")) { [weak self] in self?.close(.example) }
            window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = L("แก้ผลของ AI", "Correct the AI Result")
        case .history:
            window = NSWindow(contentViewController: NSHostingController(rootView: HistoryView(model: model)))
            window.title = L("ประวัติ", "History")
            window.setContentSize(NSSize(width: 560, height: 560))
        case .about:
            window = NSWindow(contentViewController: NSHostingController(rootView: AboutView().frame(width: 460)))
            window.title = L("เกี่ยวกับ Zabu", "About Zabu")
        }
        window.styleMask = kind == .history ? [.titled, .closable, .miniaturizable, .resizable] : [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}

extension DictationController.Status {
    var label: String {
        switch self {
        case .needsSetup: L("ยังตั้งค่าไม่เสร็จ", "Setup is not finished")
        case .loadingModel: L("ซาบูกำลังเตรียมตัว ครั้งแรกอาจใช้ราว 15 วินาที", "Zabu is getting ready. The first time may take 15 seconds.")
        case .loadFailed: L("ซาบูเตรียมตัวไม่สำเร็จ", "Zabu could not get ready")
        case .ready: L("พร้อม", "Ready")
        case .listening: L("กำลังฟัง", "Listening")
        case .transcribing: L("กำลังถอดเสียง", "Transcribing")
        case .rewriting: L("กำลังเรียบเรียง", "Rewriting")
        case .notice(let message): message
        }
    }
}
