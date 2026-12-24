import SwiftUI
import ZabuCore
import ZabuSystem

struct AISettings: View {
    let model: AppModel
    @State private var asksToForget = false

    var body: some View {
        let isTranslating = model.settings.rewriteMode == .translate
        let downloads = model.downloads(for: model.settings.rewriteMode)
        Form {
            Section {
                ZabuBanner(.writing) {
                    Text("พูดตามสบาย เดี๋ยวซาบูเรียบเรียงหรือแปลให้").font(.headline)
                    Text("กดปุ่ม AI แทนปุ่มพูดปกติ ทุกอย่างทำในเครื่องนี้").foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
                if downloads.status != .ready {
                    LabeledContent(isTranslating ? "ต้องมีโมเดลแปลก่อน" : "ต้องมีโมเดลเรียบเรียงก่อน") {
                        ModelDownloadView(downloads: downloads)
                    }
                } else if isTranslating, model.rewriting.status != .ready {
                    LabeledContent("มีโมเดลเรียบเรียงด้วยจะแปลประโยคที่พูดแก้ได้ถูกขึ้น") {
                        ModelDownloadView(downloads: model.rewriting)
                    }
                }
            }
            Section("ปุ่ม AI") { AIKeyPicker(model: model) }
            Section("โหมด") {
                Picker("โหมด", selection: Binding(
                    get: { model.settings.rewriteMode }, set: { mode in model.update { $0.rewriteMode = mode } })
                ) {
                    ForEach(RewriteMode.allCases, id: \.self) { mode in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(mode.name)
                                if mode.isExperimental {
                                    Text("ทดลอง").font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(.quaternary, in: .capsule)
                                }
                            }
                            Text(mode.example(ending: model.settings.politeEnding)).font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                        .tag(mode)
                    }
                }
                .pickerStyle(.radioGroup).labelsHidden()
                Text("จากที่พูดว่า “เออ ส่งงานวันจันทร์ เอ้ย วันอังคารนะ”").font(.caption).foregroundStyle(.secondary)
                Picker("ลงท้ายประโยคในโหมดสุภาพ", selection: Binding(
                    get: { model.settings.politeEnding }, set: { ending in model.update { $0.politeEnding = ending } })
                ) {
                    Text("ไม่ใส่").tag(PoliteEnding.none)
                    Text("ครับ").tag(PoliteEnding.khrap)
                    Text("ค่ะ").tag(PoliteEnding.kha)
                }
                .disabled(model.settings.rewriteMode != .polite)
            }
            Section("ตัวอย่างที่ซาบูจำ") {
                if model.examplesNotSaved {
                    Label("บันทึกไม่สำเร็จ ตรวจพื้นที่ว่างในเครื่อง", systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
                if model.examplesAreSetAside {
                    Label("ไฟล์ตัวอย่างเดิมเสียหาย ซาบูแยกเก็บไว้ กด “ลบทั้งหมด” เพื่อลบไฟล์นั้น", systemImage: "exclamationmark.triangle")
                }
                if model.examples.isEmpty { Text("ยังไม่มี แก้ผลของ AI ได้จากปุ่มดินสอในประวัติ").foregroundStyle(.secondary) }
                ForEach(RewriteMode.allCases, id: \.self) { mode in
                    ForEach(model.examples.filter { $0.mode == mode }) { example in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(mode.name).font(.caption).foregroundStyle(.secondary)
                                Text(example.written).lineLimit(2)
                                Text("จาก “\(example.spoken)”").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Button("ลบตัวอย่าง", systemImage: "trash") { model.forgetExample(example.id) }
                                .labelStyle(.iconOnly).buttonStyle(.borderless).help("ลบตัวอย่าง")
                        }
                    }
                }
                if !model.examples.isEmpty || model.examplesAreSetAside {
                    Button("ลบทั้งหมด…", role: .destructive) { asksToForget = true }
                }
                Text("เก็บ 3 ตัวอย่างล่าสุดของแต่ละโหมดไว้ในเครื่องนี้ ไม่ได้ train โมเดล ถ้ายาวรวมกันเกิน 1,000 ตัวอักษรจะใช้เฉพาะอันใหม่ โหมดแปลอังกฤษไม่ใช้ตัวอย่าง เพราะทดลองแล้วแปลแย่ลง")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Text("AI อาจเข้าใจผิดได้ ถ้าตัวเลขหรือคำอังกฤษไม่ตรงกับที่พูด ซาบูจะเตือน ข้อความเดิมดูได้ในประวัติ")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("ลบตัวอย่างทั้งหมดไหม", isPresented: $asksToForget) {
            Button("ลบทั้งหมด", role: .destructive) { model.forgetAllExamples() }
            Button("ยกเลิก", role: .cancel) {}
        } message: {
            Text("กู้คืนไม่ได้")
        }
    }
}

private extension RewriteMode {
    func example(ending: PoliteEnding) -> String {
        switch self {
        case .prompt: "ส่งงานวันอังคาร"
        case .polite:
            switch ending {
            case .none: "รบกวนส่งงานวันอังคาร"
            case .khrap: "รบกวนส่งงานวันอังคารนะครับ"
            case .kha: "รบกวนส่งงานวันอังคารนะคะ"
            }
        case .casual: "ส่งงานวันอังคารนะ"
        case .formal: "โปรดส่งงานภายในวันอังคาร"
        case .translate: "Please send the work on Tuesday."
        }
    }
}
