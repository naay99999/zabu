import SwiftUI
import ZabuCore
import ZabuSystem

struct MenuContent: View {
    let model: AppModel
    let windows: Windows

    var body: some View {
        let status = model.controller.status
        Text(status == .rewriting && model.controller.activeMode == .translate ? L("กำลังแปล", "Translating") : status.label)
        if model.controller.status == .ready, model.hotkeyIsActive {
            let key = Shortcut.name(of: model.settings.hotkey)
            Text(L("กด \(key) ค้างแล้วพูด หรือแตะเพื่อพูดยาว", "Hold \(key) and talk, or tap for longer dictation"))
            if model.aiHotkeyIsActive, model.downloads(for: model.settings.rewriteMode).status == .ready {
                let aiKey = Shortcut.name(of: model.settings.aiHotkey)
                Text(model.settings.rewriteMode == .translate ? L("กด \(aiKey) เพื่อแปลเป็นอังกฤษ", "Press \(aiKey) to translate to English") : L("กด \(aiKey) เพื่อให้ AI เรียบเรียง", "Press \(aiKey) to have AI rewrite it"))
            }
        }
        if model.controller.loadFailed {
            Button(L("ลองอีกครั้ง", "Try again")) { Task { await model.loadSpeech() } }
            Text(L("ถ้ายังไม่ได้ ให้ลบชุดฟังเสียงแล้วดาวน์โหลดใหม่ในหน้าตั้งค่า แท็บดาวน์โหลด", "If that does not help, delete the speech files and download them again in Settings, Downloads"))
        }
        if model.settingsNotSaved { Text(SettingsProblem.text) }
        if model.examplesNotSaved { Text(L("บันทึกตัวอย่างไม่สำเร็จ ตรวจพื้นที่ว่างในเครื่อง", "Could not save the examples. Check the free space on this Mac.")) }
        if model.historyNotSaved { Text(L("บันทึกประวัติไม่สำเร็จ ตรวจพื้นที่ว่างในเครื่อง", "Could not save the history. Check the free space on this Mac.")) }
        if model.historyIsSetAside { Text(L("อ่านประวัติเดิมไม่ได้ ดูในหน้าตั้งค่า แท็บประวัติ", "The old history is unreadable. See Settings, History.")) }
        if !model.isSetUp {
            Button(L("ตั้งค่าให้เสร็จ…", "Finish setup…")) { windows.show(.onboarding) }
        }
        Divider()
        if let text = model.lastEntry?.text {
            Text(text.count > 40 ? text.prefix(40) + "…" : text)
            Button(L("คัดลอกข้อความล่าสุด", "Copy latest text")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            if !model.settings.keepsHistory {
                Button(L("แก้คำที่ฟังผิด…", "Correct misheard words…")) { windows.show(.correction) }
                if model.lastEntry?.corrections.contains(.result) == true {
                    Button(L("แก้ผลของ AI…", "Correct the AI result…")) { windows.show(.example) }
                }
            }
            Divider()
        }
        Picker(L("คำอังกฤษ", "English words"), selection: Binding(
            get: { model.settings.useDevVocabulary }, set: { on in model.update { $0.useDevVocabulary = on } })
        ) {
            Text(L("ธรรมดา (คลาส)", "Plain (คลาส)")).tag(false)
            Text(L("อังกฤษปนไทย (class)", "English mixed in (class)")).tag(true)
        }
        .pickerStyle(.menu)
        Picker(L("โหมด AI", "AI mode"), selection: Binding(
            get: { model.settings.rewriteMode }, set: { mode in model.update { $0.rewriteMode = mode } })
        ) {
            ForEach(RewriteMode.allCases, id: \.self) { Text($0.name + ($0.isExperimental ? L(" (ทดลอง)", " (experimental)") : "")).tag($0) }
        }
        .pickerStyle(.menu)
        Button(L("ประวัติ…", "History…")) { windows.show(.history) }.keyboardShortcut("y")
        Button(L("ตั้งค่า…", "Settings…")) { windows.show(.settings) }.keyboardShortcut(",")
        if model.isSetUp { Button(L("วิธีใช้ซาบู…", "How to use Zabu…")) { windows.show(.howTo) } }
        Button(L("เกี่ยวกับ Zabu", "About Zabu")) { windows.show(.about) }
        Button(L("ออกจาก Zabu", "Quit Zabu")) { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
