import SwiftUI
import ZabuCore
import ZabuSystem

struct AISettings: View {
    let model: AppModel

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
            Section {
                Text("AI อาจเข้าใจผิดได้ ถ้าตัวเลขหรือคำอังกฤษไม่ตรงกับที่พูด ซาบูจะเตือน ข้อความเดิมดูได้ในประวัติ")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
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
