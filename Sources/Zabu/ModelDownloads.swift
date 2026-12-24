import Foundation
import Observation
import ZabuCore
import ZabuSpeech

/// One model's files: getting them, removing them and how much room they take.
@MainActor @Observable final class ModelDownloads {
    enum State: Equatable {
        case idle
        case running(Double)
        case failed(String)
    }

    private(set) var state = State.idle
    private(set) var status = ModelStore.Status.missing
    private(set) var sizeOnDisk: Int64 = 0
    /// Set when a damaged model could only be repaired by downloading this much.
    private(set) var sizeToDownloadAgain: Int64?
    var size: Int64 { store.manifest.totalSize }

    var isRunning: Bool { if case .running = state { true } else { false } }

    /// Whether another model is being downloaded. Together they could use up the space that has to stay free.
    @ObservationIgnored var isBlocked: () -> Bool = { false }
    /// Called when a download has finished.
    @ObservationIgnored var onReady: (() async -> Void)?
    /// Has to let go of the files, which are about to be deleted.
    @ObservationIgnored var willDelete: (() async -> Void)?

    @ObservationIgnored private let store: ModelStore
    @ObservationIgnored private var task: Task<Void, Never>?

    init(store: ModelStore) {
        self.store = store
    }

    func refresh() async {
        status = await store.status()
        sizeOnDisk = await store.sizeOnDisk()
        sizeToDownloadAgain = await store.sizeToDownloadAgain()
    }

    func start() {
        guard task == nil, !isBlocked() else { return }
        state = .running(0)
        let total = Double(size)
        let (progress, continuation) = AsyncStream.makeStream(of: Int64.self, bufferingPolicy: .bufferingNewest(1))
        task = Task {
            let display = Task {
                for await bytes in progress { state = .running(Double(bytes) / total) }
            }
            var result = State.idle
            do {
                try await store.download { continuation.yield($0) }
            } catch {
                if !Task.isCancelled { result = .failed(Self.describe(error)) }
            }
            continuation.finish()
            await display.value
            task = nil
            await refresh()
            state = result
            if status == .ready { await onReady?() }
        }
    }

    /// Frees the space of files that are not needed any more. Call it once the model has loaded.
    func discardSources() async {
        guard task == nil else { return }
        // Failing only costs space, and the next start tries again.
        try? await store.discardSources()
        await refresh()
    }

    /// For a model that no longer loads.
    func downloadAgain() async {
        guard !isBlocked() else { return }
        await willDelete?()
        try? await store.discardCompiled()
        await refresh()
        start()
    }

    func cancel() {
        task?.cancel()
    }

    func delete() async {
        await willDelete?()
        do {
            try await store.delete()
            state = .idle
        } catch {
            state = .failed(L("ลบโมเดลไม่สำเร็จ", "Could not delete the model"))
        }
        await refresh()
    }

    private static func tooLittleSpace(missing: Int64) -> String {
        // Rounded up, or the amount shown would still not be enough.
        let step: Int64 = 100_000_000
        let size = ((missing + step - 1) / step * step).formatted(.byteCount(style: .file))
        return L("พื้นที่ว่างไม่พอ ลบไฟล์ออกอีกอย่างน้อย \(size) แล้วลองใหม่", "Not enough space. Free up at least \(size) and try again.")
    }

    static func describe(_ error: any Error) -> String {
        switch error {
        case ModelStoreError.checksumMismatch: L("ไฟล์ที่ดาวน์โหลดเสียหาย กดดาวน์โหลดอีกครั้ง", "The download is damaged. Please download again.")
        case ModelStoreError.notEnoughDisk(let needed, let available):
            tooLittleSpace(missing: needed - available)
        case ModelStoreError.http(let status): L("เซิร์ฟเวอร์ตอบกลับผิดพลาด (\(status)) ลองใหม่ภายหลัง", "The server reported an error (\(status)). Try again later.")
        default: L("ดาวน์โหลดไม่สำเร็จ ตรวจอินเทอร์เน็ตแล้วลองใหม่ ระบบจะทำต่อจากเดิม", "The download failed. Check your internet connection and try again. It continues where it stopped.")
        }
    }
}
