import SwiftUI

struct OnboardingView: View {
    let model: AppModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("พูดไทยปนอังกฤษ แล้วได้ข้อความที่ cursor").font(.title2.bold())
            Text("เสียงและข้อความอยู่ในเครื่องนี้เท่านั้น ใช้อินเทอร์เน็ตเฉพาะตอนดาวน์โหลดโมเดล").foregroundStyle(.secondary)

            step(1, "ไมโครโฟน", "ใช้ฟังเสียงเฉพาะตอนที่คุณกดปุ่ม", isDone: model.hasMicrophone) {
                Button("อนุญาต…") { Task { await model.requestMicrophone() } }
            }
            step(2, "Accessibility", "ใช้วางข้อความลงในแอปที่คุณกำลังใช้", isDone: model.hasAccessibility) {
                Button("เปิด System Settings…") { model.requestAccessibility() }
            }
            step(3, "โมเดลภาษา", "ดาวน์โหลดครั้งเดียว", isDone: model.modelStatus == .ready) {
                ModelDownloadView(model: model)
            }
            step(4, "ปุ่มลัด", "กดค้างแล้วพูด หรือแตะหนึ่งครั้งเพื่อพูดยาว กด Esc เพื่อยกเลิก", isDone: model.hotkeyIsActive) {
                HotkeyPicker(model: model)
            }

            HStack {
                Spacer()
                Button("เริ่มใช้งาน", action: close).keyboardShortcut(.defaultAction).disabled(!model.isSetUp)
            }
        }
        .padding(24)
        .frame(width: 520)
        .task {
            // System Settings does not tell apps when a permission changes.
            while !Task.isCancelled {
                model.refreshPermissions()
                try? await Task.sleep(for: .seconds(1))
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
