import SwiftUI
import ZabuSystem

struct MenuContent: View {
    let model: AppModel
    let windows: Windows

    var body: some View {
        Text(model.controller.status.label)
        if model.controller.status == .ready, model.hotkeyIsActive {
            Text("กด \(Shortcut.name(of: model.settings.hotkey)) ค้างแล้วพูด หรือแตะเพื่อพูดยาว")
        }
        if model.controller.loadFailed {
            Button("ลองโหลดโมเดลอีกครั้ง") { Task { await model.controller.load() } }
            Text("ถ้ายังไม่ได้ ให้ลบแล้วดาวน์โหลดใหม่ในหน้าตั้งค่า")
        }
        if model.settingsNotSaved { Text(SettingsProblem.text) }
        if !model.isSetUp {
            Button("ตั้งค่าให้เสร็จ…") { windows.show(.onboarding) }
        }
        Divider()
        if let text = model.controller.lastTranscript {
            Text(text.count > 40 ? text.prefix(40) + "…" : text)
            Button("คัดลอกข้อความล่าสุด") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            Button("แก้ข้อความล่าสุด…") { windows.show(.correction) }
            Divider()
        }
        Button("ตั้งค่า…") { windows.show(.settings) }.keyboardShortcut(",")
        Button("ออกจาก Zabu") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
