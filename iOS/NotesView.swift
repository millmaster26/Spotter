import SwiftUI
import SwiftData

/// Apple Notes, in blue. Notes can stand alone or link to a scored end.
struct NotesView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Note.modified, order: .reverse) private var notes: [Note]
    @State private var search = ""
    @State private var path: [Note] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                section("Pinned", filtered.filter(\.pinned))
                section("Today", unpinned.filter { Calendar.current.isDateInToday($0.modified) })
                section("Previous 7 Days", unpinned.filter {
                    !Calendar.current.isDateInToday($0.modified) && $0.modified > .now.addingTimeInterval(-7 * 86_400)
                })
                section("Earlier", unpinned.filter { $0.modified <= .now.addingTimeInterval(-7 * 86_400) })
            }
            .overlay {
                if notes.isEmpty {
                    ContentUnavailableView("No Notes", systemImage: "list.bullet.clipboard",
                                           description: Text("Tap the compose button to write one."))
                }
            }
            .navigationTitle("Notes")
            .searchable(text: $search)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: compose) { Image(systemName: "square.and.pencil") }
                }
            }
            .navigationDestination(for: Note.self) { NoteEditorView(note: $0) }
        }
    }

    private var filtered: [Note] {
        search.isEmpty ? notes : notes.filter {
            $0.title.localizedCaseInsensitiveContains(search) || $0.body.localizedCaseInsensitiveContains(search)
        }
    }
    private var unpinned: [Note] { filtered.filter { !$0.pinned } }

    @ViewBuilder
    private func section(_ title: String, _ items: [Note]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { note in
                    NavigationLink(value: note) { NoteRow(note: note) }
                        .listRowBackground(Theme.card.overlay(Theme.blue.opacity(0.14)))
                        .swipeActions(edge: .leading) {
                            Button { note.pinned.toggle(); save() } label: {
                                Label(note.pinned ? "Unpin" : "Pin", systemImage: note.pinned ? "pin.slash.fill" : "pin.fill")
                            }
                            .tint(.orange)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { ctx.delete(note); save() } label: { Label("Delete", systemImage: "trash.fill") }
                        }
                }
            }
        }
    }

    private func compose() {
        let note = Note()
        ctx.insert(note)
        path.append(note)
    }

    private func save() {
        try? ctx.save()
        SyncManager.shared.pushContextToWatch()
    }
}

struct NoteRow: View {
    let note: Note

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(note.displayTitle).font(.headline)
            HStack(spacing: 7) {
                Text(dateLabel).foregroundStyle(.white.opacity(0.75))
                Text(note.preview).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            .font(.subheadline)
            if let link = note.linkLabel {
                Label(link, systemImage: "target").font(.footnote.weight(.semibold)).foregroundStyle(Theme.blue)
            }
        }
        .padding(.vertical, 2)
    }

    private var dateLabel: String {
        Calendar.current.isDateInToday(note.modified)
            ? note.modified.formatted(date: .omitted, time: .shortened)
            : note.modified.formatted(.dateTime.month(.abbreviated).day())
    }
}

struct NoteEditorView: View {
    @Bindable var note: Note
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @FocusState private var bodyFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(note.created.formatted(date: .long, time: .shortened))
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
                TextField("Title", text: $note.title, axis: .vertical)
                    .font(.title.bold())
                if let link = note.linkLabel {
                    HStack(spacing: 12) {
                        Image(systemName: "target").font(.title2).foregroundStyle(Theme.blue)
                            .frame(width: 44, height: 44)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.blue.opacity(0.18)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(link).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.blue)
                            Text("Linked end").font(.footnote).foregroundStyle(Theme.secondaryText)
                        }
                        Spacer()
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Theme.blue.opacity(0.16)))
                }
                TextField("Start writing…", text: $note.body, axis: .vertical)
                    .font(.body)
                    .focused($bodyFocused)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: "\(note.displayTitle)\n\n\(note.body)") { Image(systemName: "square.and.arrow.up") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { bodyFocused = false; dismiss() } label: { Image(systemName: "checkmark") }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.blue)
            }
        }
        .tint(Theme.blue)
        .onAppear { if note.title.isEmpty && note.body.isEmpty { bodyFocused = true } }
        .onDisappear(perform: commit)
    }

    private func commit() {
        if note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ctx.delete(note)
        } else {
            note.modified = .now
        }
        try? ctx.save()
        SyncManager.shared.pushContextToWatch()
    }
}
