import SwiftUI
import ZabuCore

struct HistoryView: View {
    let model: AppModel
    @State private var query: String
    @State private var teaching: HistoryEntry?
    @State private var correcting: HistoryEntry?

    init(model: AppModel, query: String = "") {
        self.model = model
        _query = State(initialValue: query)
    }

    var body: some View {
        let entries = model.history.matching(query)
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("ค้นหา", text: $query).textFieldStyle(.plain)
                if !query.isEmpty {
                    Button("ล้างคำค้น", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(10)
            Divider()
            if model.historyNotSaved { HistoryProblem().padding(10) }
            if model.historyIsSetAside { SetAsideHistory().padding(10) }
            if entries.isEmpty {
                VStack(spacing: 10) {
                    ZabuHead(query.isEmpty ? .ready : .problem).frame(height: 72)
                    Text(emptyMessage).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(days(entries), id: \.day) { group in
                        Section(group.title) {
                            ForEach(group.entries) { entry in
                                HistoryRow(
                                    entry: entry, teach: { teaching = entry }, correct: { correcting = entry },
                                    delete: { model.delete(entry.id) })
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .frame(minWidth: 460, idealWidth: 560, minHeight: 320, idealHeight: 560)
        .sheet(item: $teaching) { entry in
            CorrectionView(model: model, original: entry.transcript, replacements: entry.replacements) { teaching = nil }
        }
        .sheet(item: $correcting) { entry in ExampleView(model: model, entry: entry) { correcting = nil } }
    }

    private var emptyMessage: String {
        if !query.isEmpty { return "ไม่พบข้อความที่ค้นหา" }
        return model.settings.keepsHistory ? "ยังไม่มีประวัติ ลองพูดดูสักประโยค" : "ปิดการเก็บประวัติไว้"
    }

    private struct Day {
        var day: Date
        var entries: [HistoryEntry]
        var title: String {
            if Calendar.current.isDateInToday(day) { return "วันนี้" }
            if Calendar.current.isDateInYesterday(day) { return "เมื่อวาน" }
            return day.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "th_TH")))
        }
    }

    /// Entries are newest first already, and so are the days.
    private func days(_ entries: [HistoryEntry]) -> [Day] {
        Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.date) }
            .map { Day(day: $0.key, entries: $0.value) }.sorted { $0.day > $1.day }
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry
    let teach: () -> Void
    let correct: () -> Void
    let delete: () -> Void
    @State private var showsOriginal = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(entry.date.formatted(date: .omitted, time: .shortened)).foregroundStyle(.secondary).monospacedDigit()
                if let mode = entry.mode {
                    Text(mode.name).padding(.horizontal, 6).padding(.vertical, 1).background(.quaternary, in: .capsule)
                }
                Spacer()
                Button("คัดลอก", systemImage: "doc.on.doc") { copy(entry.text) }.help("คัดลอก")
                if entry.corrections.contains(.result) {
                    Menu("แก้แล้วสอนซาบู", systemImage: "pencil") { corrections }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("แก้แล้วสอนซาบู")
                } else {
                    Button("แก้แล้วสอนซาบู", systemImage: "pencil", action: teach).help("แก้แล้วสอนซาบู")
                }
                Button("ลบ", systemImage: "trash", action: delete).help("ลบ")
            }
            .font(.caption).labelStyle(.iconOnly).buttonStyle(.borderless)
            Text(entry.text).lineLimit(8).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            if entry.rewrite != nil {
                DisclosureGroup("ต้นฉบับ", isExpanded: $showsOriginal) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.transcript).foregroundStyle(.secondary).textSelection(.enabled)
                        Button("คัดลอกต้นฉบับ") { copy(entry.transcript) }.buttonStyle(.link)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.callout)
            }
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("คัดลอก") { copy(entry.text) }
            if entry.rewrite != nil { Button("คัดลอกต้นฉบับ") { copy(entry.transcript) } }
            corrections
            Divider()
            Button("ลบ", role: .destructive, action: delete)
        }
    }

    @ViewBuilder private var corrections: some View {
        Button("แก้คำที่ฟังผิด…", action: teach)
        if entry.corrections.contains(.result) { Button("แก้ผลของ AI…", action: correct) }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
