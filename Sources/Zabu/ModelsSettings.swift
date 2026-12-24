import SwiftUI
import ZabuCore
import ZabuSpeech

struct ModelsSettings: View {
    let model: AppModel

    var body: some View {
        Form {
            Section {
                ModelRow(
                    name: "VISAI OpenSpeech", use: L("ถอดเสียงพูด จำเป็นสำหรับทุกอย่าง", "Turns speech into text. Needed for everything."), downloads: model.speech,
                    retryLoading: model.controller.loadFailed ? { Task { await model.loadSpeech() } } : nil)
                Picker(L("โหมด", "Mode"), selection: Binding(get: { model.settings.mode }, set: { mode in model.update { $0.mode = mode } })) {
                    Text(L("ละเอียด (แนะนำ)", "Accurate (recommended)")).tag(EngineMode.accurate)
                    Text(L("เร็ว", "Fast")).tag(EngineMode.fast)
                }
                Text(L("โหมดละเอียดเขียนคำอังกฤษได้ถูกต้องกว่า โหมดเร็วตอบไวกว่าเล็กน้อย", "Accurate spells English words better. Fast is slightly quicker.")).font(.caption).foregroundStyle(.secondary)
            }
            Section {
                ModelRow(name: "Typhoon 2.5", use: L("เรียบเรียงข้อความ ใช้กับปุ่ม AI", "Rewrites text for the AI key"), downloads: model.rewriting)
                Text(L("ใช้หน่วยความจำราว 2.6 GB ระหว่างทำงาน และคืนให้เครื่องเมื่อไม่ได้ใช้ 5 นาที", "Uses about 2.6 GB of memory while working and frees it after 5 idle minutes.")).font(.caption).foregroundStyle(.secondary)
            }
            Section {
                ModelRow(name: "ChindaMT", use: L("แปลเป็นอังกฤษ ใช้กับปุ่ม AI", "Translates to English for the AI key"), downloads: model.translating)
                Text(L("ใช้หน่วยความจำราว 2.8 GB ระหว่างทำงาน ไม่อยู่ในหน่วยความจำพร้อมกับ Typhoon", "Uses about 2.8 GB of memory while working, never together with Typhoon.")).font(.caption).foregroundStyle(.secondary)
            }
            Section(L("พื้นที่", "Storage")) {
                LabeledContent(L("โมเดลทั้งหมด", "All models"), value: bytes(model.speech.sizeOnDisk + model.rewriting.sizeOnDisk + model.translating.sizeOnDisk))
                if let free = ModelStore.freeSpace() { LabeledContent(L("ว่างในเครื่อง", "Free on this Mac"), value: bytes(free)) }
            }
        }
        .formStyle(.grouped)
        .task {
            await model.speech.refresh()
            await model.rewriting.refresh()
            await model.translating.refresh()
        }
    }

    private func bytes(_ count: Int64) -> String { count.formatted(.byteCount(style: .file, spellsOutZero: false)) }
}

private struct ModelRow: View {
    let name: String
    let use: String
    let downloads: ModelDownloads
    var retryLoading: (() -> Void)?
    @State private var asksToDelete = false

    var body: some View {
        LabeledContent {
            if downloads.sizeOnDisk > 0 { Text(downloads.sizeOnDisk.formatted(.byteCount(style: .file))) }
        } label: {
            Text(name)
            Text(use)
        }
        HStack {
            ModelDownloadView(downloads: downloads, retryLoading: retryLoading)
            Spacer()
            if downloads.status != .missing, !downloads.isRunning {
                Button(L("ลบ…", "Delete…"), role: .destructive) { asksToDelete = true }
            }
        }
        .confirmationDialog(L("ลบ \(name) ออกจากเครื่องไหม", "Delete \(name) from this Mac?"), isPresented: $asksToDelete) {
            Button(L("ลบ", "Delete"), role: .destructive) { Task { await downloads.delete() } }
            Button(L("ยกเลิก", "Cancel"), role: .cancel) {}
        } message: {
            Text(L("ได้พื้นที่คืน \(downloads.sizeOnDisk.formatted(.byteCount(style: .file))) ถ้าจะใช้อีกต้องดาวน์โหลดใหม่", "Frees \(downloads.sizeOnDisk.formatted(.byteCount(style: .file))). To use it again, you have to download it again."))
        }
    }
}
