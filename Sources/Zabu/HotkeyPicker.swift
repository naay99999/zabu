import SwiftUI
import ZabuCore
import ZabuSystem

struct HotkeyPicker: View {
    let model: AppModel

    var body: some View {
        KeyPicker(
            current: model.hotkeyIsActive ? Shortcut.name(of: model.settings.hotkey) : L("ยังไม่ได้เลือก", "Not chosen yet"),
            presets: [(L("ใช้ปุ่มไมค์ (F5)", "Use mic key (F5)"), .micKey), (L("ใช้ Fn / 🌐", "Use Fn / 🌐"), .fn)],
            note: L("ปุ่มไมค์: ระหว่างเปิด Zabu ปุ่มนี้จะไม่เปิด Siri หรือการป้อนตามคำบอกของ Mac และจะกลับเป็นเหมือนเดิมเมื่อปิดแอป", "Mic key: while Zabu is open, it does not start Dictation or Siri. It goes back to normal when you quit."),
            problem: model.hotkeyProblem, choose: model.choose)
    }
}

struct AIKeyPicker: View {
    let model: AppModel

    var body: some View {
        let usual = Hotkey.aiDefault(besides: model.settings.hotkey)
        KeyPicker(
            current: model.aiHotkeyIsActive ? Shortcut.name(of: model.settings.aiHotkey) : L("ยังใช้ไม่ได้", "Not available yet"),
            presets: [(L("ใช้ \(Shortcut.name(of: usual))", "Use \(Shortcut.name(of: usual))"), usual)],
            note: L("กดค้างแล้วพูด หรือแตะเพื่อพูดยาว เหมือนปุ่มพูดปกติ", "Hold and talk, or tap for longer dictation, just like the usual key"),
            problem: model.aiHotkeyProblem, choose: model.chooseAIKey)
    }
}

/// Shows the key in use and lets the user pick another or press one.
private struct KeyPicker: View {
    let current: String
    let presets: [(title: String, hotkey: Hotkey)]
    let note: String
    let problem: String?
    let choose: (Hotkey) -> Void
    @State private var isCapturing = false
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent(L("ปุ่มที่ใช้อยู่", "Current key")) { Text(current) }
            HStack {
                ForEach(presets, id: \.title) { preset in Button(preset.title) { pick(preset.hotkey) } }
                Button(isCapturing ? L("กดปุ่มที่ต้องการ…", "Press a key…") : L("กำหนดเอง…", "Custom…")) { isCapturing ? stop() : capture() }
            }
            Text(note).font(.caption).foregroundStyle(.secondary)
            if isCapturing {
                Text(L("กดปุ่ม F หรือปุ่มร่วมกับ ⌥ หรือ ⌃⇧ (กด Esc เพื่อยกเลิก)", "Press an F key, or a key together with ⌥ or ⌃⇧ (Esc to cancel)")).font(.caption)
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.red)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .onDisappear(perform: stop)
    }

    private func pick(_ hotkey: Hotkey) {
        stop()
        choose(hotkey)
    }

    private func capture() {
        isCapturing = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stop()
            } else if let hotkey = Shortcut.hotkey(keyCode: event.keyCode, modifiers: event.modifierFlags) {
                pick(hotkey)
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isCapturing = false
    }
}
