import SwiftUI

struct OnboardingView: View {
    let model: AppModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZabuBanner(.greeting, headHeight: 84) {
                Text("สวัสดี ซาบูเอง").font(.title2.bold())
                Text("พูดมาได้เลย เดี๋ยวพิมพ์ให้ เสียงของคุณอยู่ในเครื่องนี้เท่านั้น").foregroundStyle(.secondary)
            }
            .padding(EdgeInsets(top: 14, leading: 24, bottom: 14, trailing: 24))
            .background(ZabuTint())
            steps.padding(24)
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

    private var steps: some View {
        VStack(alignment: .leading, spacing: 20) {
            step(1, "ไมโครโฟน", "ใช้ฟังเสียงเฉพาะตอนที่คุณกดปุ่ม", isDone: model.hasMicrophone) {
                Button("อนุญาต…") { Task { await model.requestMicrophone() } }
            }
            step(2, "Accessibility", "ใช้วางข้อความลงในแอปที่คุณกำลังใช้", isDone: model.hasAccessibility) {
                Button("เปิด System Settings…") { model.requestAccessibility() }
            }
            step(3, "โมเดลภาษา", "ดาวน์โหลดครั้งเดียว", isDone: model.speech.status == .ready) {
                ModelDownloadView(downloads: model.speech)
            }
            step(4, "ปุ่มลัด", "กดค้างแล้วพูด หรือแตะหนึ่งครั้งเพื่อพูดยาว กด Esc เพื่อยกเลิก", isDone: model.hotkeyIsActive) {
                HotkeyPicker(model: model)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("ปุ่ม AI เรียบเรียงสิ่งที่พูดให้เป็นคำสั่งหรือข้อความที่อ่านง่าย จะดาวน์โหลดตอนนี้หรือทีหลังก็ได้")
                ModelDownloadView(downloads: model.rewriting)
                Text("ซาบูเก็บประวัติข้อความไว้ในเครื่องนี้ \(model.settings.historyDays) วัน ปิดได้ในหน้าตั้งค่า")
            }
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("เริ่มใช้งาน", action: close).keyboardShortcut(.defaultAction).disabled(!model.isSetUp)
            }
        }
    }

    private func step(
        _ number: Int, _ title: String, _ detail: String, isDone: Bool, @ViewBuilder action: () -> some View
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "\(number).circle")
                .font(.title2).foregroundStyle(isDone ? .green : .secondary)
                .accessibilityLabel(isDone ? "เสร็จแล้ว" : "ขั้นที่ \(number)")
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary)
                if !isDone { action() }
            }
        }
    }
}
