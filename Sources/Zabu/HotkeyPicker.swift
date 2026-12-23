import SwiftUI
import ZabuCore
import ZabuSystem

struct HotkeyPicker: View {
    let model: AppModel
    @State private var isCapturing = false
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("ปุ่มที่ใช้อยู่") {
                Text(model.hotkeyIsActive ? Shortcut.name(of: model.settings.hotkey) : "ยังไม่ได้เลือก")
            }
            HStack {
                Button("ใช้ปุ่มไมค์ (F5)") { choose(.micKey) }
                Button("ใช้ Fn / 🌐") { choose(.fn) }
                Button(isCapturing ? "กดปุ่มที่ต้องการ…" : "กำหนดเอง…") { isCapturing ? stop() : capture() }
            }
            Text("ปุ่มไมค์: ระหว่างเปิด Zabu ปุ่มนี้จะไม่เปิด Dictation และ Siri และจะกลับเป็นเหมือนเดิมเมื่อปิดแอป")
                .font(.caption).foregroundStyle(.secondary)
            if isCapturing {
                Text("กดปุ่ม F หรือปุ่มร่วมกับ ⌥ หรือ ⌃⇧ (กด Esc เพื่อยกเลิก)").font(.caption)
            }
            if let problem = model.hotkeyProblem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.red)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .onDisappear(perform: stop)
    }

    private func choose(_ hotkey: Hotkey) {
        stop()
        model.choose(hotkey)
    }

    private func capture() {
        isCapturing = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stop()
            } else if let hotkey = Shortcut.hotkey(keyCode: event.keyCode, modifiers: event.modifierFlags) {
                choose(hotkey)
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
