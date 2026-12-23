import SwiftUI
import ZabuCore
import ZabuSpeech

struct ModelsSettings: View {
    let model: AppModel

    var body: some View {
        Form {
            Section {
                ModelRow(
                    name: "VISAI OpenSpeech", use: "ถอดเสียงพูด จำเป็นสำหรับทุกอย่าง", downloads: model.speech,
                    retryLoading: model.controller.loadFailed ? { Task { await model.controller.load() } } : nil)
                Picker("โหมด", selection: Binding(get: { model.settings.mode }, set: { mode in model.update { $0.mode = mode } })) {
                    Text("ละเอียด (แนะนำ)").tag(EngineMode.accurate)
                    Text("เร็ว").tag(EngineMode.fast)
                }
                Text("โหมดละเอียดเขียนคำอังกฤษได้ถูกต้องกว่า โหมดเร็วตอบไวกว่าเล็กน้อย").font(.caption).foregroundStyle(.secondary)
            }
            Section {
                ModelRow(name: "Typhoon 2.5", use: "เรียบเรียงข้อความ ใช้กับปุ่ม AI", downloads: model.rewriting)
                Text("ใช้หน่วยความจำราว 2.6 GB ระหว่างทำงาน และคืนให้เครื่องเมื่อไม่ได้ใช้ 5 นาที").font(.caption).foregroundStyle(.secondary)
            }
            Section("พื้นที่") {
                LabeledContent("โมเดลทั้งหมด", value: bytes(model.speech.sizeOnDisk + model.rewriting.sizeOnDisk))
                if let free = ModelStore.freeSpace() { LabeledContent("ว่างในเครื่อง", value: bytes(free)) }
            }
        }
        .formStyle(.grouped)
        .task {
            await model.speech.refresh()
            await model.rewriting.refresh()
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
            if downloads.status != .missing, !isRunning {
                Button("ลบ…", role: .destructive) { asksToDelete = true }
            }
        }
        .confirmationDialog("ลบ \(name) ออกจากเครื่องไหม", isPresented: $asksToDelete) {
            Button("ลบ", role: .destructive) { Task { await downloads.delete() } }
            Button("ยกเลิก", role: .cancel) {}
        } message: {
            Text("ได้พื้นที่คืน \(downloads.sizeOnDisk.formatted(.byteCount(style: .file))) ถ้าจะใช้อีกต้องดาวน์โหลดใหม่")
        }
    }

    private var isRunning: Bool {
        if case .running = downloads.state { true } else { false }
    }
}
