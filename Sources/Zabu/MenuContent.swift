import SwiftUI
import ZabuCore
import ZabuSystem

struct MenuContent: View {
    let model: AppModel
    let windows: Windows

    var body: some View {
        let status = model.controller.status
        Text(status == .rewriting && model.controller.activeMode == .translate ? "กำลังแปล" : status.label)
        if model.controller.status == .ready, model.hotkeyIsActive {
            Text("กด \(Shortcut.name(of: model.settings.hotkey)) ค้างแล้วพูด หรือแตะเพื่อพูดยาว")
            if model.aiHotkeyIsActive, model.downloads(for: model.settings.rewriteMode).status == .ready {
                Text("กด \(Shortcut.name(of: model.settings.aiHotkey)) \(model.settings.rewriteMode == .translate ? "เพื่อแปลเป็นอังกฤษ" : "เพื่อให้ AI เรียบเรียง")")
            }
        }
        if model.controller.loadFailed {
            Button("ลองโหลดโมเดลอีกครั้ง") { Task { await model.loadSpeech() } }
            Text("ถ้ายังไม่ได้ ให้ลบแล้วดาวน์โหลดใหม่ในหน้าตั้งค่า แท็บโมเดล")
        }
        if model.settingsNotSaved { Text(SettingsProblem.text) }
        if model.examplesNotSaved { Text("บันทึกตัวอย่างไม่สำเร็จ ตรวจพื้นที่ว่างในเครื่อง") }
        if model.historyNotSaved { Text("บันทึกประวัติไม่สำเร็จ ตรวจพื้นที่ว่างในเครื่อง") }
        if model.historyIsSetAside { Text("อ่านประวัติเดิมไม่ได้ ดูในหน้าตั้งค่า แท็บประวัติ") }
        if !model.isSetUp {
            Button("ตั้งค่าให้เสร็จ…") { windows.show(.onboarding) }
        }
        Divider()
        if let text = model.lastEntry?.text {
            Text(text.count > 40 ? text.prefix(40) + "…" : text)
            Button("คัดลอกข้อความล่าสุด") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            if !model.settings.keepsHistory {
                Button("แก้คำที่ฟังผิด…") { windows.show(.correction) }
                if model.lastEntry?.corrections.contains(.result) == true {
                    Button("แก้ผลของ AI…") { windows.show(.example) }
                }
            }
            Divider()
        }
        Picker("โหมด AI", selection: Binding(
            get: { model.settings.rewriteMode }, set: { mode in model.update { $0.rewriteMode = mode } })
        ) {
            ForEach(RewriteMode.allCases, id: \.self) { Text($0.name + ($0.isExperimental ? " (ทดลอง)" : "")).tag($0) }
        }
        .pickerStyle(.menu)
        Button("ประวัติ…") { windows.show(.history) }.keyboardShortcut("y")
        Button("ตั้งค่า…") { windows.show(.settings) }.keyboardShortcut(",")
        Button("เกี่ยวกับ Zabu") { windows.show(.about) }
        Button("ออกจาก Zabu") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
