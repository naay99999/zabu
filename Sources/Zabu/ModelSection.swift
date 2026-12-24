import SwiftUI

/// The state of one model and the button that changes it.
struct ModelDownloadView: View {
    let downloads: ModelDownloads
    /// Set when the files are there but the model does not start.
    var retryLoading: (() -> Void)?

    var body: some View {
        switch (downloads.state, downloads.status) {
        case (.running(let fraction), _):
            HStack {
                ProgressView(value: fraction) { Text("กำลังดาวน์โหลด \(fraction.formatted(.percent.precision(.fractionLength(0))))") }
                Button("หยุด") { downloads.cancel() }
            }
        case (_, .ready):
            VStack(alignment: .leading) {
                if let retryLoading {
                    HStack {
                        Label("โหลดไม่สำเร็จ", systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                        Button("ลองใหม่", action: retryLoading)
                    }
                    if let size = downloads.sizeToDownloadAgain {
                        Button("ดาวน์โหลดใหม่ (\(size.formatted(.byteCount(style: .file))))") {
                            Task { await downloads.downloadAgain() }
                        }
                        .disabled(downloads.isBlocked())
                        Text("ถ้าลองใหม่แล้วยังไม่ได้ ไฟล์ในเครื่องอาจเสียหาย").font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Label("ดาวน์โหลดแล้ว", systemImage: "checkmark.circle.fill")
                }
                problem
            }
        case (_, let status):
            VStack(alignment: .leading) {
                Button(status == .missing ? "ดาวน์โหลด (\(downloads.size.formatted(.byteCount(style: .file))))" : "ดาวน์โหลดต่อ") {
                    downloads.start()
                }
                .disabled(downloads.isBlocked())
                if downloads.isBlocked() {
                    Text("กำลังดาวน์โหลดโมเดลอื่นอยู่").font(.caption).foregroundStyle(.secondary)
                }
                problem
            }
        }
    }

    @ViewBuilder private var problem: some View {
        if case .failed(let message) = downloads.state {
            Text(message).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        }
    }
}
