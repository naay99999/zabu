import SwiftUI
import ZabuCore

struct OnboardingView: View {
    let model: AppModel
    let session: PracticeSession
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZabuBanner(.greeting, headHeight: 84) {
                Text(L("สวัสดี ซาบูเอง", "Hi, I'm Zabu")).font(.title2.bold())
                Text(L("พูดมาได้เลย เดี๋ยวพิมพ์ให้ เสียงของคุณอยู่ในเครื่องนี้เท่านั้น", "Just talk and I'll type. Your voice never leaves this Mac.")).foregroundStyle(.secondary)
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
        case .practice:
            PracticePage(model: model, session: session, readiness: model.controller.isLoaded ? .ready : model.controller.loadFailed ? .failed : .loading)
                .frame(minHeight: 280)
        case .comfort: ComfortPage(model: model, session: session)
        case .ai: AIPage(model: model, session: session).frame(minHeight: 280)
        case .summary: SummaryPage(session: session, close: close)
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 20) {
            step(1, L("ไมโครโฟน", "Microphone"), L("ใช้ฟังเสียงเฉพาะตอนที่คุณกดปุ่ม", "Listens only while you use the key"), isDone: model.hasMicrophone) {
                Button(L("อนุญาต…", "Allow…")) { Task { await model.requestMicrophone() } }
            }
            step(2, "Accessibility", L("ใช้วางข้อความลงในแอปที่คุณกำลังใช้", "Pastes the text into the app you are using"), isDone: model.hasAccessibility) {
                Button(L("เปิด System Settings…", "Open System Settings…")) { model.requestAccessibility() }
            }
            step(3, L("โมเดลภาษา", "Speech model"), L("ดาวน์โหลดครั้งเดียว", "One download"), isDone: model.speech.status == .ready) {
                ModelDownloadView(downloads: model.speech)
            }
            step(4, L("ปุ่มลัด", "Key"), L("กดค้างแล้วพูด หรือแตะหนึ่งครั้งเพื่อพูดยาว กด Esc เพื่อยกเลิก", "Hold and talk, or tap once for longer dictation. Esc cancels."), isDone: model.hotkeyIsActive) {
                HotkeyPicker(model: model)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(L("ปุ่ม AI เรียบเรียงสิ่งที่พูดให้เป็นคำสั่งหรือข้อความที่อ่านง่าย จะดาวน์โหลดตอนนี้หรือทีหลังก็ได้", "The AI key turns what you say into a clear prompt or message. Download its model now or later."))
                ModelDownloadView(downloads: model.rewriting)
                Text(L("ซาบูเก็บประวัติข้อความไว้ในเครื่องนี้ \(model.settings.historyDays) วัน ปิดได้ในหน้าตั้งค่า", "Zabu keeps a history of your texts on this Mac for \(model.settings.historyDays) days. You can turn it off in Settings."))
            }
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            HStack {
                Button(L("ข้าม", "Skip"), action: close).disabled(!model.isSetUp)
                Spacer()
                Button(L("ลองพูดกับซาบู", "Try talking to Zabu")) { session.skipPage() }.keyboardShortcut(.defaultAction).disabled(!model.isSetUp)
            }
        }
    }

    private func step(
        _ number: Int, _ title: String, _ detail: String, isDone: Bool, @ViewBuilder action: () -> some View
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "\(number).circle")
                .font(.title2).foregroundStyle(isDone ? .green : .secondary)
                .accessibilityLabel(isDone ? L("เสร็จแล้ว", "Done") : L("ขั้นที่ \(number)", "Step \(number)"))
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary)
                if !isDone { action() }
            }
        }
    }
}
