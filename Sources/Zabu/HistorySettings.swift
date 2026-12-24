import SwiftUI

struct HistorySettings: View {
    static func warning(_ text: String, hasExamples: Bool) -> String {
        hasExamples ? text + " ตัวอย่างที่ซาบูจำไว้ยังอยู่ ลบได้ในแท็บปุ่ม AI" : text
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
                    Text("เก็บประวัติข้อความ")
                    Text("เก็บข้อความเท่านั้น ไม่เก็บเสียงและไม่จดว่าใช้กับแอปไหน")
                }
                Picker("เก็บไว้", selection: Binding(
                    get: { model.settings.historyDays }, set: { days in model.update { $0.historyDays = days } })
                ) {
                    ForEach([7, 30, 90], id: \.self) { Text("\($0) วัน").tag($0) }
                }
                .disabled(!model.settings.keepsHistory)
                if model.historyNotSaved { HistoryProblem() }
                if model.historyIsSetAside { SetAsideHistory() }
            }
            Section {
                LabeledContent("มีอยู่ \(model.history.count) รายการ") {
                    HStack {
                        Button("เปิดประวัติ…", action: openHistory)
                        Button("ลบทั้งหมด…", role: .destructive) { asksToDelete = true }.disabled(!model.hasStoredHistory)
                    }
                }
            }
            Section {
                Text("เก็บในเครื่องนี้เท่านั้นและไม่รวมใน Time Machine แต่ไม่ได้เข้ารหัสเพิ่ม ข้อความที่พูดใส่ช่องรหัสผ่านไม่ถูกเก็บ ยกเว้นใน terminal และแอปที่ไม่บอกว่าเป็นช่องรหัสผ่าน")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("ลบประวัติที่มีอยู่ด้วยไหม", isPresented: $asksAboutExisting) {
            Button("ลบทั้งหมด", role: .destructive) { model.setKeepsHistory(false, deleteExisting: true) }
            Button("เก็บของเดิมไว้") { model.setKeepsHistory(false, deleteExisting: false) }
            Button("ยกเลิก", role: .cancel) {}
        } message: {
            Text(Self.warning("หลังจากนี้ซาบูจะไม่เก็บข้อความใหม่", hasExamples: !model.examples.isEmpty))
        }
        .confirmationDialog("ลบประวัติทั้งหมดไหม", isPresented: $asksToDelete) {
            Button("ลบทั้งหมด", role: .destructive) { model.deleteAllHistory() }
            Button("ยกเลิก", role: .cancel) {}
        } message: {
            Text(Self.warning("กู้คืนไม่ได้", hasExamples: !model.examples.isEmpty))
        }
    }
}

struct SetAsideHistory: View {
    var body: some View {
        Label("ไฟล์ประวัติเดิมเสียหายหรืออ่านไม่ได้ ซาบูแยกเก็บไว้และเริ่มประวัติใหม่ให้ กด “ลบทั้งหมด” ในหน้าตั้งค่าเพื่อลบไฟล์นั้น",
              systemImage: "exclamationmark.triangle")
            .font(.callout).fixedSize(horizontal: false, vertical: true)
    }
}

struct HistoryProblem: View {
    var body: some View {
        Label("บันทึกประวัติไม่สำเร็จ สิ่งที่เพิ่มหรือลบล่าสุดจะไม่มีผลเมื่อเปิดแอปใหม่ ตรวจพื้นที่ว่างในเครื่อง", systemImage: "exclamationmark.triangle")
            .font(.callout).foregroundStyle(.red)
    }
}
