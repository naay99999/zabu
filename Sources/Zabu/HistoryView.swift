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
                TextField(L("ค้นหา", "Search"), text: $query).textFieldStyle(.plain)
                if !query.isEmpty {
                    Button(L("ล้างคำค้น", "Clear search"), systemImage: "xmark.circle.fill") { query = "" }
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
        if !query.isEmpty { return L("ไม่พบข้อความที่ค้นหา", "Nothing found") }
        return model.settings.keepsHistory ? L("ยังไม่มีประวัติ ลองพูดดูสักประโยค", "Nothing here yet. Try saying something.") : L("ปิดการเก็บประวัติไว้", "The history is turned off")
    }

    private struct Day {
        var day: Date
        var entries: [HistoryEntry]
        var title: String {
            if Calendar.current.isDateInToday(day) { return L("วันนี้", "Today") }
            if Calendar.current.isDateInYesterday(day) { return L("เมื่อวาน", "Yesterday") }
            return day.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: Language.current == .thai ? "th_TH" : "en_US")))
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
                Button(L("คัดลอก", "Copy"), systemImage: "doc.on.doc") { copy(entry.text) }.help(L("คัดลอก", "Copy"))
                if entry.corrections.contains(.result) {
                    Menu(L("แก้แล้วสอนซาบู", "Correct and teach Zabu"), systemImage: "pencil") { corrections }
                        .menuStyle(.button).menuIndicator(.hidden).fixedSize().help(L("แก้แล้วสอนซาบู", "Correct and teach Zabu"))
                } else {
                    Button(L("แก้แล้วสอนซาบู", "Correct and teach Zabu"), systemImage: "pencil", action: teach).help(L("แก้แล้วสอนซาบู", "Correct and teach Zabu"))
                }
                Button(L("ลบ", "Delete"), systemImage: "trash", action: delete).help(L("ลบ", "Delete"))
            }
            .font(.caption).labelStyle(.iconOnly).buttonStyle(.borderless)
            Text(entry.text).lineLimit(8).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            if entry.rewrite != nil {
                DisclosureGroup(L("ต้นฉบับ", "Original"), isExpanded: $showsOriginal) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.transcript).foregroundStyle(.secondary).textSelection(.enabled)
                        Button(L("คัดลอกต้นฉบับ", "Copy original")) { copy(entry.transcript) }.buttonStyle(.link)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.callout)
            }
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button(L("คัดลอก", "Copy")) { copy(entry.text) }
            if entry.rewrite != nil { Button(L("คัดลอกต้นฉบับ", "Copy original")) { copy(entry.transcript) } }
            corrections
            Divider()
            Button(L("ลบ", "Delete"), role: .destructive, action: delete)
        }
    }

    @ViewBuilder private var corrections: some View {
        Button(L("แก้คำที่ฟังผิด…", "Correct misheard words…"), action: teach)
        if entry.corrections.contains(.result) { Button(L("แก้ผลของ AI…", "Correct the AI result…"), action: correct) }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
