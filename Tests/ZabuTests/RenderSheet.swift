import AppKit
import SwiftUI
import Testing
import ZabuCore
@testable import Zabu

/// Writes pictures for checking by eye. Runs only when ZABU_RENDER names a folder.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["ZABU_RENDER"] != nil)) @MainActor struct RenderSheet {
    private let folder = URL(filePath: ProcessInfo.processInfo.environment["ZABU_RENDER"] ?? "/")

    private func write(_ view: some View, _ name: String) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        try #require(image.representation(using: .png, properties: [:])).write(to: folder.appending(path: name))
    }

    @Test func character() throws {
        try write(VStack(alignment: .leading, spacing: 12) {
            HStack { ForEach(Pose.allCases, id: \.self) { ZabuHead($0).frame(height: 80) } }
            HStack(spacing: 20) {
                ForEach([MenuBarIcon.image(for: .ready), MenuBarIcon.image(for: .listening), MenuBarIcon.image(for: .transcribing), MenuBarIcon.image(for: .loadFailed)], id: \.self) {
                    Image(nsImage: $0)
                }
            }
        }.padding().background(Color(white: 0.7)), "character.png")
    }

    /// Every window in light and dark, with made-up settings in a temporary folder and no network.
    @Test(arguments: Language.allCases) func windows(in language: Language) async throws {
        try await Language.$current.withValue(language) { try await renderWindows() }
    }

    private func renderWindows() async throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "zabu-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        func model(_ name: String, _ change: (inout UserSettings) -> Void = { _ in }) throws -> AppModel {
            let folder = home.appending(path: name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // A file where the models belong makes a download fail before it reaches the network.
            try Data().write(to: folder.appending(path: "Models"))
            let model = AppModel(folder: folder)
            model.update(change)
            return model
        }
        let empty = try model("empty")
        let taught = try model("taught") {
            $0.vocabulary = [.init(term: "branch", aliases: ["บาส", "บรานช์"]), .init(term: "Redux", aliases: ["รีดัก"])]
        }
        let broken = try model("broken")
        broken.speech.start()
        while broken.speech.state == .running(0) { try await Task.sleep(for: .milliseconds(10)) }
        broken.hotkeyProblem = L("มีแอปอื่นเปลี่ยนการทำงานของปุ่มไมค์ไว้แล้ว เลือกปุ่มอื่นแทน", "Another app has changed the mic key. Choose a different key.")

        let one = CorrectionView(model: taught, original: "สร้างบาสใหม่", replacements: []) {}
        try photograph(OnboardingView(model: empty, session: PracticeSession(model: empty, kind: .firstRun)) {}, "w1-onboarding")
        try photograph(OnboardingView(model: broken, session: PracticeSession(model: broken, kind: .firstRun)) {}, "w2-onboarding-problems")
        try photograph(SettingsView(model: taught), "w3-general")
        try photograph(GeneralSettings(model: taught).frame(width: 580, height: 1000), "w3-general-all")
        for (index, activity) in [
            Activity.listening(handsFree: true), .rewriting(.translate, isSlow: true),
            .notice(L("คัดลอกข้อความไว้แล้ว กด ⌘V เพื่อวาง\nยาวเกินกว่าจะเรียบเรียงได้ทัน วางข้อความเดิมให้แล้ว", "Copied. Press ⌘V to paste.\nToo long to rewrite. Kept the original.")),
            .notice(L("เปิดไมโครโฟนไม่ได้ ตรวจสิทธิ์และอุปกรณ์", "Could not use the microphone. Check its permission and connection.")),
        ].enumerated() {
            let shown = try #require(Presentation.on(activity, keyName: "F5", showsCharacter: true, mode: .translate))
            try photograph(StatusBar(presentation: shown, level: 0.5).padding(), "b\(index)-bar")
        }
        try photograph(SampleBar(done: {}, cancel: {}), "w0-sample-bar")
        taught.update { $0.useDevVocabulary = true }
        try photograph(VocabularySettings(model: taught).frame(width: 560, height: 480), "w4-words")
        try photograph(VocabularySettings(model: empty).frame(width: 560, height: 480), "w5-no-words")
        try photograph(AboutView().frame(width: 460), "w6-about")
        let used = try model("used")
        let day = 86_400.0
        used.remember(HistoryEntry(date: .now - 3 * day, transcript: "นัดประชุมทีมวันศุกร์ตอนบ่ายสาม"))
        used.remember(HistoryEntry(date: .now - day, transcript: "พรุ่งนี้ไม่ว่าง อย่าเพิ่งนัดใครนะ", rewrite: "พรุ่งนี้ไม่ว่างครับ รบกวนอย่าเพิ่งนัดใครนะครับ", mode: .polite))
        used.remember(HistoryEntry(transcript: String(repeating: "ช่วยแก้ bug หน้า login แล้วเปิด pull request ให้ด้วย ", count: 14)))
        used.remember(HistoryEntry(
            transcript: "เปิดไฟล์ config ดูก่อนว่า port อะไร แล้วเปลี่ยนเป็น 8080 จากนั้น restart server",
            rewrite: "1. เปิดไฟล์ config ดูว่า port อะไร\n2. เปลี่ยนเป็น 8080\n3. restart server", mode: .prompt))
        try photographPractice(try model("practice") { $0.useDevVocabulary = true })
        try photograph(CorrectionView(model: taught, original: "นัดบ้านพรุ่งนี้ แล้วสร้างบ้านใหม่", edited: "นัด Baan พรุ่งนี้ แล้วสร้างบ้านใหม่", replacements: []) {}, "w10-correction-warning")
        func sized(_ view: some View) -> some View { view.frame(width: 580, height: 520) }
        try photograph(sized(AISettings(model: used)), "h1-ai")
        try photograph(sized(ModelsSettings(model: used)), "h2-models")
        let translating = try model("translating") { $0.rewriteMode = .translate }
        let ai = HistoryEntry(transcript: "เออ บอกพี่เขาว่างานเสร็จแล้วนะ", rewrite: "งานเสร็จเรียบร้อยแล้ว", mode: .polite)
        try photograph(ExampleView(model: used, entry: ai) {}, "e1-example-unchanged")
        try photograph(ExampleView(model: used, entry: ai, edited: "งานเสร็จแล้วนะพี่") {}, "e2-example")
        used.remember(RewriteExample(mode: .prompt, spoken: "เอ่อ ช่วยแก้หน้า login หน่อย", written: "แก้หน้า login"))
        used.remember(RewriteExample(mode: .polite, spoken: "งานเสร็จแล้วนะ", written: "งานเสร็จแล้วนะพี่"))
        try photograph(AISettings(model: used).frame(width: 580, height: 1100), "e3-ai-examples")
        try photograph(AISettings(model: translating).frame(width: 580, height: 900), "h9-translating")
        try photograph(sized(HistorySettings(model: used)), "h3-history-settings")
        try photograph(sized(HistoryView(model: used)), "h4-history")
        let damaged = FileManager.default.temporaryDirectory.appending(path: "zabu-damaged-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: damaged) }
        try FileManager.default.createDirectory(at: damaged, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: damaged.appending(path: "history.json"))
        try photograph(sized(HistorySettings(model: AppModel(folder: damaged))), "h8-damaged")
        try photograph(sized(HistoryView(model: used, query: "8080")), "h5-search")
        try photograph(sized(HistoryView(model: used, query: "ไม่มีคำนี้")), "h6-nothing-found")
        try photograph(sized(HistoryView(model: empty)), "h7-empty")
        try photograph(one, "w7-correction-unchanged")
        try photograph(CorrectionView(model: taught, original: "สร้าง บาส ใหม่", edited: "สร้าง branch ใหม่", replacements: []) {}, "w8-correction-one")
        try photograph(CorrectionView(
            model: taught, original: "เปิด บาส แล้ว แก้ บัก ใน รีดัก กับ สไตร ก่อน ดีพลอย ขึ้น เวอเซล",
            edited: "เปิด branch แล้ว แก้ bug ใน Redux กับ Stripe ก่อน deploy ขึ้น Vercel", replacements: []) {}, "w9-correction-many")
    }

    private func photographPractice(_ model: AppModel) throws {
        func session(_ kind: PracticeSession.Kind = .again) -> PracticeSession {
            let session = PracticeSession(model: model, kind: kind)
            session.isFront = { true }
            return session
        }
        func say(_ text: String, _ session: PracticeSession) throws {
            let receive = try #require(session.receiver())
            receive.take(HistoryEntry(transcript: text))
        }
        func page(_ name: String, _ readiness: Readiness = .ready, saying text: String? = nil) throws {
            let session = session()
            if let text { try say(text, session) }
            try photograph(PracticePage(model: model, session: session, readiness: readiness).frame(minHeight: 280).padding(24).frame(width: 520), name)
        }
        try page("p1-waiting")
        try page("p2-loading", .loading)
        try page("p2-failed", .failed)
        try page("p3-correct", saying: "จอง class โยคะแล้วดู package ที่คุ้มสุด")
        try page("p4-misheard", saying: "จองคล้าซโยคะแล้วดู package ที่คุ้มสุด")
        try page("p5-misheard-two", saying: "จองคล้าซโยคะแล้วดูแพ้กเก้ทที่คุ้มสุด")
        try page("p6-other-words", saying: "จอง class โยคะแล้วดู package ที่คุ้มมาก")
        try page("p7-again", saying: "วันนี้อากาศดีมาก")
        let whole = session(.firstRun)
        for name in ["p0-checklist", "p8-hello", "p8-try-out", "p8-style", "p8-practice", "p9-comfort", "p9-ai", "p9-summary-empty"] {
            try photograph(OnboardingView(model: model, session: whole) {}, name)
            whole.skipPage()
        }
        func sized(_ view: some View) -> some View { view.frame(minHeight: 280).padding(24).frame(width: 520) }
        let hello = session(.firstRun)
        hello.skipPage()
        try photograph(sized(HelloPage(model: model, session: hello, readiness: .ready)), "q1-hello")
        try #require(hello.receiver()).fail(L("ไม่ได้ยินเสียงพูด", "No speech heard"))
        try photograph(sized(HelloPage(model: model, session: hello, readiness: .ready)), "q2-hello-nothing-heard")
        try say(HelloPage.example, hello)
        try photograph(sized(HelloPage(model: model, session: hello, readiness: .ready)), "q3-hello-heard")
        hello.skipPage()
        try photograph(sized(TryOutPage(model: model, session: hello, readiness: .ready)), "q4-try-out")
        try say("ก๋วยเตี๋ยวไหม", hello)
        try photograph(sized(TryOutPage(model: model, session: hello, readiness: .ready)), "q5-try-out-missed")
        hello.isInField = true
        try say("ก๋วยเตี๋ยวไหม", hello)
        try photograph(sized(TryOutPage(model: model, session: hello, readiness: .ready)), "q6-try-out-done")
        try photograph(KeyTest(model: model).padding(24).frame(width: 520), "q7-key-test")
        for kind in [PracticeSession.Kind.howTo, .again] {
            let end = session(kind)
            end.skipToSummary()
            try photograph(OnboardingView(model: model, session: end) {}, "q8-summary-\(kind)")
        }
        let done = session()
        try say("จองคล้าซโยคะแล้วดูแพ้กเก้ทที่คุ้มสุด", done)
        done.learnAndContinue()
        done.skipPage()
        try photograph(OnboardingView(model: model, session: done) {}, "p9-summary")
        let tried = HistoryEntry(transcript: AIPage.example, rewrite: "ส่งงานวันอังคาร", mode: .prompt)
        try photograph(AITrial(heard: tried, key: "⌥F5", mode: .prompt).padding(24).frame(width: 520), "p9-ai-tried")
    }

    private func photograph(_ view: some View, _ name: String) throws {
        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let window = NSWindow(contentViewController: NSHostingController(
                rootView: view.background(Color(nsColor: .windowBackgroundColor))))
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearance)
            let content = try #require(window.contentView)
            content.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now + 0.05)
            let image = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: image)
            try #require(image.representation(using: .png, properties: [:]))
                .write(to: folder.appending(path: "\(name)-\(suffix)-\(Language.current.rawValue).png"))
        }
    }

    /// Glass needs something behind it, so this puts its own backdrop there and photographs only that area.
    @Test func glass() async throws {
        let screen = try #require(NSScreen.main), area = CGRect(x: screen.visibleFrame.midX - 420, y: screen.visibleFrame.minY, width: 840, height: 330)
        for dark in [false, true] {
            let backdrop = NSPanel(contentRect: area, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            backdrop.isReleasedWhenClosed = false
            backdrop.level = .floating
            backdrop.hidesOnDeactivate = false
            backdrop.contentView = NSHostingView(rootView: ZStack(alignment: .topLeading) {
                LinearGradient(colors: dark ? [.black, .indigo] : [.white, .orange.opacity(0.5)], startPoint: .leading, endPoint: .trailing)
                VStack(alignment: .leading) { ForEach(0..<18, id: \.self) { Text("\($0)  let value = compute(input) // some code behind the bar, long enough to pass under it").monospaced() } }
                    .foregroundStyle(dark ? .white : .black)
            })
            backdrop.orderFrontRegardless()
            let stage = CharacterStage { 0.7 }
            let panel = CharacterPanel(stage: stage)
            let picker = PositionPicker()
            for appearance in [panel.panel, backdrop] { appearance.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) }
            stage.present(.init(
                pose: .listening, message: "", showsLevel: true,
                live: LiveText(settled: "ช่วยแก้ bug หน้า login แล้วเปิด pull request", tentative: " เพิ่ม test ให้ครบ"), hint: "แตะ F5 เมื่อพูดจบ"))
            picker.show(at: BarPosition(x: 0.5, y: 0.78)) { _ in }
            try await Task.sleep(for: .seconds(0.8))
            let top = screen.frame.maxY - area.maxY
            let capture = try Process.run(URL(filePath: "/usr/sbin/screencapture"), arguments: [
                "-x", "-R\(area.minX),\(top),\(area.width),\(area.height)", folder.appending(path: "glass-\(dark ? "dark" : "light").png").path()])
            while capture.isRunning { try await Task.sleep(for: .milliseconds(20)) }
            picker.close()
            panel.panel.close()
            backdrop.close()
        }
    }

    /// Shows the real panel in each state and photographs only that window.
    @Test func panel() async throws {
        let stage = CharacterStage { 0.7 }
        let panel = CharacterPanel(stage: stage)
        let states: [(String, Presentation)] = [
            ("1-hold", .init(pose: .listening, message: "กำลังฟัง", showsLevel: true)),
            ("2-live", .init(pose: .listening, message: "", showsLevel: true, live: LiveText(settled: "ช่วยแก้ bug หน้า login", tentative: " แล้วเปิด"))),
            ("3-long", .init(
                pose: .listening, message: "", showsLevel: true,
                live: LiveText(settled: "ช่วยแก้ bug หน้า login แล้วเปิด pull request เพิ่ม test ให้ครบก่อน จากนั้นช่วยสรุปว่าแก้อะไรไปบ้าง", tentative: " ส่งใน Slack"),
                hint: "แตะ F5 เมื่อพูดจบ")),
            ("6-ai", .init(pose: .listening, message: "กำลังฟัง", showsLevel: true, badge: "คำสั่ง AI")),
            ("7-rewriting", .init(pose: .writing, message: "กำลังเรียบเรียง", showsLevel: false, hint: "กด Esc เพื่อยกเลิก", badge: "สุภาพ")),
            ("4-writing", .init(pose: .writing, message: "กำลังเขียน", showsLevel: false)),
            ("5-problem", .init(pose: .problem, message: "ซาบูเตรียมตัวไม่สำเร็จ เปิดเมนู Zabu เพื่อลองใหม่", showsLevel: false)),
        ]
        for (name, presentation) in states {
            stage.present(presentation)
            try await Task.sleep(for: .seconds(0.7))
            let capture = try Process.run(
                URL(filePath: "/usr/sbin/screencapture"),
                arguments: ["-x", "-o", "-l\(panel.panel.windowNumber)", folder.appending(path: "\(name).png").path()])
            while capture.isRunning { try await Task.sleep(for: .milliseconds(20)) }
            #expect(!panel.panel.isKeyWindow && panel.panel.ignoresMouseEvents)
        }
        print("PANEL", panel.panel.frame, NSScreen.main?.visibleFrame ?? .zero)
        stage.present(nil)
        await stage.exit?.value
        #expect(!panel.panel.isVisible)
    }
}
