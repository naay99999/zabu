import SwiftUI
import ZabuCore
import ZabuSystem

struct OnboardingView: View {
    let model: AppModel
    let session: PracticeSession
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZabuBanner(.greeting, headHeight: session.page == .checklist ? 84 : 64) {
                if session.kind != .again {
                    Text(L("หน้า \(session.pageNumber) จาก \(session.pages.count)", "Page \(session.pageNumber) of \(session.pages.count)")).font(.caption).foregroundStyle(.secondary)
                }
                Text(heading.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(heading.detail).foregroundStyle(.secondary)
            }
            .padding(EdgeInsets(top: 14, leading: 24, bottom: 14, trailing: 24))
            .background(ZabuTint())
            page.padding(24)
        }
        .frame(width: 520)
        .task {
            // System Settings does not tell apps when a permission changes.
            while !Task.isCancelled {
                model.refreshPermissions()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    @ViewBuilder private var page: some View {
        switch session.page {
        case .checklist: steps
        case .hello: HelloPage(model: model, session: session, readiness: readiness).frame(minHeight: 280)
        case .tryOut: TryOutPage(model: model, session: session, readiness: readiness).frame(minHeight: 280)
        case .style: StylePage(model: model, session: session)
        case .practice: PracticePage(model: model, session: session, readiness: readiness).frame(minHeight: 280)
        case .comfort: ComfortPage(model: model, session: session)
        case .ai: AIPage(model: model, session: session).frame(minHeight: 280)
        case .summary: SummaryPage(model: model, session: session, close: close)
        }
    }

    private var readiness: Readiness { model.controller.isLoaded ? .ready : model.controller.loadFailed ? .failed : .loading }

    private var heading: (title: String, detail: String) {
        switch session.page {
        case .checklist:
            (L("สวัสดี ซาบูเอง", "Hi, I'm Zabu"), L("พูดมาได้เลย เดี๋ยวพิมพ์ให้ เสียงของคุณอยู่ในเครื่องนี้เท่านั้น", "Just talk and I'll type. Your voice never leaves this Mac."))
        case .hello:
            (L("ลองพูดประโยคแรก", "Say your first sentence"), L("อ่านออกเสียงตามปกติ ไม่ต้องพูดช้าหรือดังกว่าเดิม", "Read it the way you usually talk, no slower or louder"))
        case .tryOut:
            (L("ลองตอบแชตด้วยเสียง", "Answer a chat with your voice"), L("ข้อความจะขึ้นตรงที่คุณคลิกไว้", "The text goes where you clicked"))
        case .style:
            (L("เขียนคำอังกฤษแบบไหน", "How to write English words"), L("เปลี่ยนได้ทุกเมื่อจากเมนูของซาบู", "You can change this in Zabu's menu at any time"))
        case .practice:
            (L("ให้ซาบูคุ้นเสียงคุณ", "Let Zabu get used to your voice"), L("อ่านประโยคสั้นๆ ถ้าซาบูฟังคำไหนผิด จะถามว่าให้จำไหม", "Read some short sentences. Zabu asks whether to remember a word it misheard."))
        case .comfort:
            (L("ปรับให้ถูกใจ", "Make it yours"), L("เลือกว่าแถบของซาบูจะขึ้นตรงไหนตอนคุณพูด", "Choose where Zabu's bar appears while you talk"))
        case .ai:
            (L("ลองปุ่ม AI (ทดลอง)", "Try the AI key (experimental)"), L("ปุ่มนี้เรียบเรียงสิ่งที่พูดก่อนวาง เช่น ตัดส่วนที่พูดแก้กลางประโยค", "This key tidies up what you say before pasting it. For example, it drops what you take back."))
        case .summary:
            session.kind == .again
                ? (L("ฝึกเสร็จแล้ว", "Practice is done"), L("ยิ่งใช้ ยิ่งรู้ใจ", "Knows you better every day"))
                : (L("ใช้ซาบูในทุกแอป", "Use Zabu in any app"), L("จำแค่ 3 ขั้นนี้", "Three steps are all you need"))
        }
    }

    private var steps: some View {
        // The download goes on by itself, so the next step does not wait for it.
        let isDownloading = model.speech.isRunning
        let done = [model.speech.status == .ready, model.hasMicrophone, model.hasAccessibility, session.keyWorks]
        let current = done.indices.first { !done[$0] && !($0 == 0 && isDownloading) }
        let left = done.count { !$0 }
        func step(_ index: Int, _ title: String, _ detail: String, @ViewBuilder action: () -> some View) -> some View {
            SetupStep(number: index + 1, title: title, detail: detail, isDone: done[index], isOpen: index == current || index == 0 && isDownloading, action: action)
        }
        return VStack(alignment: .leading, spacing: 18) {
            step(0, L("ชุดฟังเสียงภาษาไทย", "Thai speech files"), L("ดาวน์โหลดครั้งเดียว แล้วใช้ได้โดยไม่ต้องต่อเน็ต ทำขั้นต่อไประหว่างรอได้", "Download once, then use it without the internet. You can go on while it downloads.")) {
                ModelDownloadView(downloads: model.speech)
            }
            step(1, L("ไมโครโฟน", "Microphone"), L("ใช้ฟังเสียงเฉพาะตอนที่คุณกดปุ่ม", "Listens only while you use the key")) {
                Button(L("อนุญาต…", "Allow…")) { Task { await model.requestMicrophone() } }
            }
            step(2, L("ให้ซาบูพิมพ์แทนคุณ", "Let Zabu type for you"), L("เปิดสวิตช์ Zabu ในหน้า Accessibility (การช่วยการเข้าถึง) ใช้วางข้อความในแอปที่คุณใช้อยู่", "Turn on Zabu under Accessibility. It is used to put the text into the app you are using.")) {
                Button(L("เปิด System Settings…", "Open System Settings…")) { model.requestAccessibility() }
            }
            step(3, L("ปุ่มสำหรับพูด", "Key for talking"), L("เลือกปุ่ม แล้วลองกดหนึ่งครั้ง", "Choose a key, then press it once")) {
                HotkeyPicker(model: model)
                if model.hotkeyIsActive { KeyTest(model: model) }
            }

            Text(L("ซาบูเก็บประวัติข้อความไว้ในเครื่องนี้ \(model.settings.historyDays) วัน ปิดได้ในหน้าตั้งค่า", "Zabu keeps a history of your texts on this Mac for \(model.settings.historyDays) days. You can turn it off in Settings."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                if model.isSetUp { Button(L("ข้าม", "Skip"), action: session.skipToSummary) }
                Spacer()
                if left > 0 {
                    Text(current == nil ? L("รอดาวน์โหลดให้เสร็จ", "Waiting for the download") : L("เหลืออีก \(left) ขั้น", "Steps left: \(left)"))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Button(L("ลองพูดกับซาบู", "Try talking to Zabu")) { session.skipPage() }.keyboardShortcut(.defaultAction).disabled(!model.isSetUp || !session.keyWorks)
            }
        }
    }
}

/// Only the step that is up shows what to do, so there is one thing to look at.
private struct SetupStep<Action: View>: View {
    let number: Int
    let title: String
    let detail: String
    let isDone: Bool
    let isOpen: Bool
    @ViewBuilder let action: Action

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: isDone ? "checkmark.circle.fill" : isOpen ? "\(number).circle.fill" : "\(number).circle")
                .font(.title2).foregroundStyle(isDone ? AnyShapeStyle(.green) : isOpen ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .accessibilityLabel(isDone ? L("เสร็จแล้ว", "Done") : L("ขั้นที่ \(number)", "Step \(number)"))
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline).foregroundStyle(isDone || isOpen ? .primary : .secondary)
                if isOpen, !isDone {
                    Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    action
                }
            }
        }
    }
}

/// Asks for one press of the chosen key, because some keyboards never send it.
struct KeyTest: View {
    private static let f5: UInt16 = 96
    let model: AppModel
    @State private var sentPlainF5 = false
    @State private var monitor: Any?

    var body: some View {
        let hotkey = model.settings.hotkey
        VStack(alignment: .leading, spacing: 6) {
            Label(L("ลองกด\(hotkey.inSentence) หนึ่งครั้ง", "Press \(hotkey.inSentence) once"), systemImage: "hand.tap").font(.headline)
            if hotkey == .micKey, sentPlainF5 {
                Text(L("คีย์บอร์ดนี้ส่ง F5 แบบธรรมดา ไม่ใช่ปุ่มไมค์", "This keyboard sends an ordinary F5, not the mic key"))
                Button(L("ใช้ F5 ของคีย์บอร์ดนี้", "Use F5 on this keyboard")) {
                    model.choose(.combo(keyCode: UInt32(Self.f5), carbonModifiers: 0))
                }
            } else {
                Text(L("กดแล้วไม่มีเครื่องหมายถูกขึ้น ให้เลือกปุ่มอื่นด้านบน", "If no tick appears, choose another key above")).foregroundStyle(.secondary)
            }
            if hotkey == .fn {
                Text(L("ถ้ากดแล้ว Mac เปิดอีโมจิหรือสลับภาษาด้วย ไปที่ System Settings → Keyboard แล้วตั้งปุ่ม 🌐 เป็น Do Nothing (ไม่ต้องทำอะไร)", "If your Mac also opens emoji or switches language, go to System Settings → Keyboard and set the 🌐 key to Do Nothing"))
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ZabuTint().clipShape(.rect(cornerRadius: 10)))
        .onAppear {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                if event.keyCode == Self.f5 { sentPlainF5 = true }
                return event
            }
        }
        .onDisappear {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}

extension Hotkey {
    /// For the middle of a sentence. Follows the Thai verb without a space.
    var inSentence: String {
        let name = Shortcut.shortName(of: self)
        return self == .micKey ? L("ปุ่มไมค์ (F5)", "the mic key (F5)") : L("ปุ่ม \(name)", name)
    }
}
