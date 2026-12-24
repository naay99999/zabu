import SwiftUI
import ZabuCore

/// The state of one model and the button that changes it.
struct ModelDownloadView: View {
    let downloads: ModelDownloads
    /// Set when the files are there but the model does not start.
    var retryLoading: (() -> Void)?

    var body: some View {
        switch (downloads.state, downloads.status) {
        case (.running(let fraction), _):
            HStack {
                ProgressView(value: fraction) { Text(L("กำลังดาวน์โหลด \(fraction.formatted(.percent.precision(.fractionLength(0))))", "Downloading \(fraction.formatted(.percent.precision(.fractionLength(0))))")) }
                Button(L("หยุด", "Stop")) { downloads.cancel() }
            }
        case (_, .ready):
            VStack(alignment: .leading) {
                if let retryLoading {
                    HStack {
                        Label(L("โหลดไม่สำเร็จ", "Did not load"), systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                        Button(L("ลองใหม่", "Try again"), action: retryLoading)
                    }
                    if let size = downloads.sizeToDownloadAgain {
                        Button(L("ดาวน์โหลดใหม่ (\(size.formatted(.byteCount(style: .file))))", "Download again (\(size.formatted(.byteCount(style: .file))))")) {
                            Task { await downloads.downloadAgain() }
                        }
                        .disabled(downloads.isBlocked())
                        Text(L("ถ้าลองใหม่แล้วยังไม่ได้ ไฟล์ในเครื่องอาจเสียหาย", "If trying again does not help, the files may be damaged")).font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Label(L("ดาวน์โหลดแล้ว", "Downloaded"), systemImage: "checkmark.circle.fill")
                }
                problem
            }
        case (_, let status):
            VStack(alignment: .leading) {
                Button(status == .missing ? L("ดาวน์โหลด (\(downloads.size.formatted(.byteCount(style: .file))))", "Download (\(downloads.size.formatted(.byteCount(style: .file))))") : L("ดาวน์โหลดต่อ", "Continue download")) {
                    downloads.start()
                }
                .disabled(downloads.isBlocked())
                if downloads.isBlocked() {
                    Text(L("กำลังดาวน์โหลดโมเดลอื่นอยู่", "Another model is downloading")).font(.caption).foregroundStyle(.secondary)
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
