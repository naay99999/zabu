import SwiftUI

struct ModelDownloadView: View {
    let model: AppModel

    var body: some View {
        switch (model.download, model.modelStatus) {
        case (.running(let fraction), _):
            HStack {
                ProgressView(value: fraction) { Text("กำลังดาวน์โหลด \(fraction.formatted(.percent.precision(.fractionLength(0))))") }
                Button("หยุด") { model.cancelDownload() }
            }
        case (_, .ready) where model.controller.loadFailed:
            HStack {
                Label("โหลดไม่สำเร็จ", systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                Button("ลองใหม่") { Task { await model.controller.load() } }
            }
        case (_, .ready):
            Label("ดาวน์โหลดแล้ว", systemImage: "checkmark.circle.fill")
        case (_, let status):
            VStack(alignment: .leading) {
                Button(status == .missing ? "ดาวน์โหลดโมเดล (\(model.modelSize.formatted(.byteCount(style: .file))))" : "ดาวน์โหลดต่อ") {
                    model.startDownload()
                }
                if case .failed(let message) = model.download {
                    Text(message).font(.caption).foregroundStyle(.red)
                }
            }
        }
    }
}
