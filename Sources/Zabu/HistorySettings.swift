import SwiftUI
import ZabuCore

struct HistorySettings: View {
    static func warning(_ text: String, hasExamples: Bool) -> String {
        hasExamples ? text + L(" ตัวอย่างที่ซาบูจำไว้ยังอยู่ ลบได้ในแท็บปุ่ม AI", " Examples Zabu remembers are kept. Delete them in the AI Key tab.") : text
    }

    let model: AppModel
    var openHistory: () -> Void = {}
    @State private var asksAboutExisting = false
    @State private var asksToDelete = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { model.settings.keepsHistory },
                    set: { on in
                        if !on, model.hasStoredHistory { asksAboutExisting = true } else { model.setKeepsHistory(on, deleteExisting: false) }
                    })
                ) {
                    Text(L("เก็บประวัติข้อความ", "Keep a history"))
                    Text(L("เก็บข้อความเท่านั้น ไม่เก็บเสียงและไม่จดว่าใช้กับแอปไหน", "Text only. No sound, and no record of which app you used."))
                }
                Picker(L("เก็บไว้", "Keep for"), selection: Binding(
                    get: { model.settings.historyDays }, set: { days in model.update { $0.historyDays = days } })
                ) {
                    ForEach([7, 30, 90], id: \.self) { Text(L("\($0) วัน", "\($0) days")).tag($0) }
                }
                .disabled(!model.settings.keepsHistory)
                if model.historyNotSaved { HistoryProblem() }
                if model.historyIsSetAside { SetAsideHistory() }
            }
            Section {
                LabeledContent(L("มีอยู่ \(model.history.count) รายการ", "Entries: \(model.history.count)")) {
                    HStack {
                        Button(L("เปิดประวัติ…", "Open history…"), action: openHistory)
                        Button(L("ลบทั้งหมด…", "Delete all…"), role: .destructive) { asksToDelete = true }.disabled(!model.hasStoredHistory)
                    }
                }
            }
            Section {
                Text(L("เก็บในเครื่องนี้เท่านั้นและไม่รวมใน Time Machine แต่ไม่ได้เข้ารหัสเพิ่ม ข้อความที่พูดใส่ช่องรหัสผ่านไม่ถูกเก็บ ยกเว้นในแอปที่ไม่บอกว่าเป็นช่องรหัสผ่าน เช่น Terminal", "Kept on this Mac only and left out of Time Machine, but without extra encryption. What you say into password fields is not kept, except in apps that do not mark them as password fields, such as Terminal."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(L("ลบประวัติที่มีอยู่ด้วยไหม", "Also delete the existing history?"), isPresented: $asksAboutExisting) {
            Button(L("ลบทั้งหมด", "Delete all"), role: .destructive) { model.setKeepsHistory(false, deleteExisting: true) }
            Button(L("เก็บของเดิมไว้", "Keep it")) { model.setKeepsHistory(false, deleteExisting: false) }
            Button(L("ยกเลิก", "Cancel"), role: .cancel) {}
        } message: {
            Text(Self.warning(L("หลังจากนี้ซาบูจะไม่เก็บข้อความใหม่", "Zabu will not keep new texts from now on."), hasExamples: !model.examples.isEmpty))
        }
        .confirmationDialog(L("ลบประวัติทั้งหมดไหม", "Delete the whole history?"), isPresented: $asksToDelete) {
            Button(L("ลบทั้งหมด", "Delete all"), role: .destructive) { model.deleteAllHistory() }
            Button(L("ยกเลิก", "Cancel"), role: .cancel) {}
        } message: {
            Text(Self.warning(L("กู้คืนไม่ได้", "This cannot be undone."), hasExamples: !model.examples.isEmpty))
        }
    }
}

struct SetAsideHistory: View {
    var body: some View {
        Label(L("ไฟล์ประวัติเดิมเสียหายหรืออ่านไม่ได้ ซาบูแยกเก็บไว้และเริ่มประวัติใหม่ให้ กด “ลบทั้งหมด” ในหน้าตั้งค่าเพื่อลบไฟล์นั้น", "The old history file is damaged or unreadable. Zabu set it aside and started a new one. “Delete all” in the settings removes it."),
              systemImage: "exclamationmark.triangle")
            .font(.callout).fixedSize(horizontal: false, vertical: true)
    }
}

struct HistoryProblem: View {
    var body: some View {
        Label(L("บันทึกประวัติไม่สำเร็จ สิ่งที่เพิ่มหรือลบล่าสุดจะไม่มีผลเมื่อเปิดแอปใหม่ ตรวจพื้นที่ว่างในเครื่อง", "Could not save the history. The latest additions or deletions will be lost when Zabu reopens. Check the free space on this Mac."), systemImage: "exclamationmark.triangle")
            .font(.callout).foregroundStyle(.red)
    }
}
