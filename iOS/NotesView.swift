import SwiftUI
import SwiftData

/// Apple Notes, in blue. Notes can stand alone or link to a scored end.
struct NotesView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(AppRouter.self) private var router
    @Query(sort: \Note.modified, order: .reverse) private var notes: [Note]
    @Query private var rounds: [Round]
    @State private var search = ""
    @State private var path: [Note] = []
    @State private var collapsed: Set<String> = []
    @AppStorage("notes.sort") private var sort = "edited"
    @State private var linkedOnly = false
    @State private var photosOnly = false
    private var filterActive: Bool { linkedOnly || photosOnly }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    TabHeader(title: "Notes", subtitle: "\(notes.count) Note\(notes.count == 1 ? "" : "s")") {
                        HStack(spacing: 10) {
                            filterMenu
                            GlassIconButton(systemName: "square.and.pencil", tint: Theme.blue, action: compose)
                                .accessibilityLabel("New Note")
                            ProfileButton()
                        }
                    }
                    searchField.padding(.top, 10)
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                section("Pinned", filtered.filter(\.pinned))
                section("Today", unpinned.filter { Calendar.current.isDateInToday($0.modified) })
                section("Previous 7 Days", unpinned.filter {
                    !Calendar.current.isDateInToday($0.modified) && $0.modified > .now.addingTimeInterval(-7 * 86_400)
                })
                section("Earlier", unpinned.filter { $0.modified <= .now.addingTimeInterval(-7 * 86_400) })
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(14)
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .contentMargins(.top, 0, for: .scrollContent)
            .scrollDismissesKeyboard(.immediately)
            .overlay {
                if notes.isEmpty {
                    ContentUnavailableView("No Notes", systemImage: "list.bullet.clipboard",
                                           description: Text("Tap the compose button to write one."))
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Note.self) { NoteEditorView(note: $0) }

        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondaryText)
            TextField("Search", text: $search)
                .submitLabel(.search)
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .glassEffect(.regular, in: Capsule())
    }

    private var filterMenu: some View {
        Menu {
            Toggle(isOn: $linkedOnly) { Label("Linked to a Round", systemImage: "target") }
            Toggle(isOn: $photosOnly) { Label("With Photos", systemImage: "photo") }
            Picker(selection: $sort) {
                Label("Date Edited", systemImage: "pencil").tag("edited")
                Label("Date Created", systemImage: "calendar").tag("created")
                Label("Title", systemImage: "textformat").tag("title")
            } label: {
                Label("Sort By", systemImage: "arrow.up.arrow.down")
            }
            .pickerStyle(.menu)
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
        }
        .glassEffect(filterActive ? .regular.tint(Theme.blue).interactive() : .regular.interactive(), in: Circle())
        .accessibilityLabel("Filter Notes")
    }

    private var filtered: [Note] {
        let base = (search.isEmpty ? notes : notes.filter {
            $0.title.localizedCaseInsensitiveContains(search) || $0.body.localizedCaseInsensitiveContains(search)
        }).filter { (!linkedOnly || $0.linkLabel != nil) && (!photosOnly || !$0.attachments.isEmpty) }
        switch sort {
        case "created": return base.sorted { $0.created > $1.created }
        case "title": return base.sorted { $0.displayTitle.localizedCompare($1.displayTitle) == .orderedAscending }
        default: return base
        }
    }
    private var unpinned: [Note] { filtered.filter { !$0.pinned } }

    @ViewBuilder
    private func section(_ title: String, _ items: [Note]) -> some View {
        if !items.isEmpty {
            Section {
                if !collapsed.contains(title) {
                    ForEach(items) { note in
                        NavigationLink(value: note) {
                            NoteRow(note: note, round: rounds.first { $0.id == note.roundID })
                        }
                        .listRowBackground(Theme.card.overlay(Theme.blue.opacity(0.14)))
                        .swipeActions(edge: .leading) {
                            Button { note.pinned.toggle(); save() } label: {
                                Label(note.pinned ? "Unpin" : "Pin", systemImage: note.pinned ? "pin.slash.fill" : "pin.fill")
                            }
                            .tint(.orange)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { ctx.delete(note); save() } label: { Label("Delete", systemImage: "trash.fill") }
                                .tint(Theme.red)
                        }
                    }
                }
            } header: {
                Button {
                    withAnimation(.snappy) {
                        if collapsed.contains(title) { collapsed.remove(title) } else { collapsed.insert(title) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(title).font(.title3.bold()).foregroundStyle(.white)
                        Image(systemName: "chevron.down")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Theme.blue)
                            .rotationEffect(.degrees(collapsed.contains(title) ? -90 : 0))
                    }
                }
                .buttonStyle(.plain)
                .textCase(nil)
                .padding(.leading, -16)
            }
        }
    }

    private func compose() {
        let note = Note()
        ctx.insert(note)
        path = [note]
    }

    private func save() {
        try? ctx.save()
        SyncManager.shared.pushContextToWatch()
    }
}

struct NoteRow: View {
    let note: Note
    var round: Round? = nil

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(note.displayTitle).font(.headline).lineLimit(1)
                HStack(spacing: 7) {
                    Text(note.modified.shortLabel).foregroundStyle(.white.opacity(0.75))
                    Text(note.preview).foregroundStyle(Theme.secondaryText).lineLimit(1)
                }
                .font(.subheadline)
                if let link = note.linkLabel {
                    HStack(spacing: 5) {
                        Image(systemName: "target")
                        Text(link)
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.blue)
                }
            }
            Spacer(minLength: 0)
            if note.linkLabel == nil, let first = note.attachments.min(by: { $0.created < $1.created }),
               let ui = UIImage(data: first.imageData) {
                Image(uiImage: ui).resizable().scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 11))
            } else if note.linkLabel != nil {
                MiniTarget(shots: round.map { r in note.endIndex.map { r.shots(inEnd: $0) } ?? r.shots } ?? [],
                           color: Theme.blue, dot: 3)
                    .frame(width: 34, height: 34)
                    .padding(5)
                    .background(RoundedRectangle(cornerRadius: 11).fill(Theme.blue.opacity(0.22)))
            }
        }
        .padding(.vertical, 2)
        // Keep the separator aligned with the title, not pushed in by the link icon.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

// MARK: - Editor

struct NoteEditorView: View {
    @Bindable var note: Note
    /// Off when opened mid-round, where jumping to History would leave the round.
    var canOpenLink = true

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router: AppRouter?
    @Environment(\.fontResolutionContext) private var fontContext
    @Query private var rounds: [Round]

    @State private var text = AttributedString()
    @State private var selection = AttributedTextSelection()
    @State private var loaded = false
    @State private var showFormat = false
    @FocusState private var bodyFocused: Bool

    private var linkedRound: Round? { rounds.first { $0.id == note.roundID } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(note.created.formatted(date: .long, time: .shortened))
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
                TextField("Title", text: $note.title, axis: .vertical)
                    .font(.title.bold())
                if note.linkLabel != nil { linkCard }
                TextEditor(text: $text, selection: $selection)
                    .font(.body)
                    .focused($bodyFocused)
                    .scrollDisabled(true)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: note.attachments.isEmpty ? 320 : 120, alignment: .top)
                    .padding(.horizontal, -5)
                NoteImagesGrid(note: note)
                    .padding(.bottom, 24)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: "\(note.displayTitle)\n\n\(note.body)") { Image(systemName: "square.and.arrow.up") }
                Button { bodyFocused = false; dismiss() } label: { Image(systemName: "checkmark") }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.blue)
            }
        }
        .tint(Theme.blue)
        // Like Notes, the format panel takes the keyboard's place; the selection is kept.
        .safeAreaInset(edge: .bottom) {
            if bodyFocused {
                formatBar
            } else if showFormat {
                FormatPanel(current: currentFormat, apply: applyFormat) {
                    withAnimation(.snappy) { showFormat = false }
                    bodyFocused = true
                }
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 30))
                .padding(.horizontal, 10)
                .padding(.bottom, 4)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onChange(of: bodyFocused) { if bodyFocused { withAnimation(.snappy) { showFormat = false } } }
        .onAppear(perform: load)
        .onChange(of: text) { if loaded { store() } }
        .onDisappear(perform: commit)
    }

    /// Notes-style glass bar that floats a fixed gap above the keyboard (the system
    /// keyboard toolbar sat flush against the keys).
    private var formatBar: some View {
        HStack {
            GlassEffectContainer {
                HStack(spacing: 22) {
                    Button { bodyFocused = false; withAnimation(.snappy) { showFormat = true } } label: {
                        Image(systemName: "textformat")
                    }
                    .accessibilityLabel("Format")
                    Button { toggleLinePrefix(.checklist) } label: { Image(systemName: "checklist") }
                        .accessibilityLabel("Checklist")
                    Button { toggleLinePrefix(.bullet) } label: { Image(systemName: "list.bullet") }
                        .accessibilityLabel("Bulleted List")
                    AddPhotosButton(note: note)
                }
                .font(.system(size: 19, weight: .medium))
                .padding(.horizontal, 20)
                .frame(height: 48)
                .glassEffect(.regular.interactive(), in: Capsule())
            }
            Spacer()
            Button { bodyFocused = false } label: {
                Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).frame(width: 48, height: 48)
            }
            .glassEffect(.regular.interactive(), in: Circle())
            .accessibilityLabel("Hide Keyboard")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.blue)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: Linked end

    private var linkCard: some View {
        let round = linkedRound
        let endShots = round.flatMap { r in note.endIndex.map { r.shots(inEnd: $0) } } ?? []
        let detail: String = {
            guard let round else { return "Round not found" }
            var parts = [round.startDate.formatted(.dateTime.month(.abbreviated).day().hour().minute())]
            if !endShots.isEmpty {
                parts.append("\(endShots.count) arrows")
                parts.append("\(endShots.reduce(0) { $0 + $1.score }) points")
            }
            return parts.joined(separator: " · ")
        }()
        let tappable = canOpenLink && round != nil && router != nil
        return Button {
            guard let round, let router else { return }
            bodyFocused = false
            router.open(round)
            dismiss()   // back to the Notes list, so returning to Notes isn't stuck in the note
        } label: {
            HStack(spacing: 12) {
                MiniTarget(shots: endShots.isEmpty ? (round?.shots ?? []) : endShots, color: Theme.blue, dot: 4)
                    .frame(width: 36, height: 36)
                    .padding(5)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.blue.opacity(0.22)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(note.linkLabel ?? "").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.blue)
                    Text(detail).font(.footnote).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                if tappable {
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.blue.opacity(0.16)))
        }
        .buttonStyle(.plain)
        .disabled(!tappable)
        .accessibilityHint(tappable ? "Opens this round in History" : "")
    }

    // MARK: Rich text

    private func load() {
        guard !loaded else { return }
        text = RichNote.decode(note.richBody) ?? AttributedString(note.body)
        loaded = true
        if note.title.isEmpty && note.body.isEmpty { bodyFocused = true }
    }

    private func store() {
        note.body = String(text.characters)
        note.richBody = RichNote.encode(text, context: fontContext)
    }

    private var currentFormat: RichNote.Format {
        let attrs = selection.typingAttributes(in: text)
        return RichNote.format(of: attrs, context: fontContext)
    }

    private func applyFormat(_ change: RichNote.Change) {
        text.transformAttributes(in: &selection) { c in
            var f = RichNote.format(of: c, context: fontContext)
            switch change {
            case .style(let s): f.style = s
            case .bold: f.bold.toggle()
            case .italic: f.italic.toggle()
            case .underline: f.underline.toggle()
            case .strikethrough: f.strikethrough.toggle()
            }
            RichNote.apply(f, to: &c)
        }
    }

    private enum LinePrefix { case checklist, bullet }

    /// Checklist cycles a line through ○ (to do) → ● (done) → plain. Bullet toggles "• ".
    private func toggleLinePrefix(_ kind: LinePrefix) {
        text.transform(updating: &selection) { t in
            let chars = t.characters
            var idx: AttributedString.Index
            switch selection.indices(in: t) {
            case .insertionPoint(let i): idx = i
            case .ranges(let r): idx = r.ranges.first?.lowerBound ?? chars.endIndex
            }
            var start = idx
            while start > chars.startIndex {
                let prev = chars.index(before: start)
                if chars[prev] == "\n" { break }
                start = prev
            }
            let line = String(chars[start...].prefix(2))
            func replacePrefix(with new: String?) {
                let end = t.characters.index(start, offsetBy: 2)
                if let new { t.replaceSubrange(start..<end, with: AttributedString(new)) }
                else { t.removeSubrange(start..<end) }
            }
            switch (kind, line) {
            case (.checklist, RichNote.todo): replacePrefix(with: RichNote.done)
            case (.checklist, RichNote.done): replacePrefix(with: nil)
            case (.bullet, RichNote.bullet): replacePrefix(with: nil)
            case (.checklist, RichNote.bullet): replacePrefix(with: RichNote.todo)
            case (.bullet, RichNote.todo), (.bullet, RichNote.done): replacePrefix(with: RichNote.bullet)
            case (.checklist, _): t.insert(AttributedString(RichNote.todo), at: start)
            case (.bullet, _): t.insert(AttributedString(RichNote.bullet), at: start)
            }
        }
    }

    private func commit() {
        if note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            note.attachments.isEmpty {
            ctx.delete(note)
        } else {
            note.modified = .now
        }
        try? ctx.save()
        SyncManager.shared.pushContextToWatch()
    }
}

/// Notes' "Aa" panel: paragraph style plus bold / italic / underline / strikethrough.
struct FormatPanel: View {
    var current: RichNote.Format
    var apply: (RichNote.Change) -> Void
    var onClose: () -> Void
    @State private var format: RichNote.Format = .init()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Format").font(.headline)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
            }
            HStack(spacing: 8) {
                ForEach(RichNote.Style.allCases, id: \.self) { s in
                    Button {
                        format.style = s; apply(.style(s))
                    } label: {
                        Text(s.label)
                            .font(s.sample)
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .foregroundStyle(format.style == s ? .white : .primary)
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(format.style == s ? .regular.tint(Theme.blue).interactive() : .regular.interactive(),
                                 in: RoundedRectangle(cornerRadius: 12))
                }
            }
            HStack(spacing: 8) {
                toggle("bold", on: format.bold) { format.bold.toggle(); apply(.bold) }
                toggle("italic", on: format.italic) { format.italic.toggle(); apply(.italic) }
                toggle("underline", on: format.underline) { format.underline.toggle(); apply(.underline) }
                toggle("strikethrough", on: format.strikethrough) { format.strikethrough.toggle(); apply(.strikethrough) }
            }
        }
        .padding(20)
        .onAppear { format = current }
    }

    private func toggle(_ icon: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(on ? .white : .primary)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.plain)
        .glassEffect(on ? .regular.tint(Theme.blue).interactive() : .regular.interactive(), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Stores note formatting as plain runs (style, bold, italic, …) so it survives saving
/// regardless of which SwiftUI attributes are codable.
enum RichNote {
    static let todo = "○ "
    static let done = "● "
    static let bullet = "• "

    enum Style: String, Codable, CaseIterable {
        case title, heading, subheading, body
        var label: String {
            switch self { case .title: "Title"; case .heading: "Heading"; case .subheading: "Subheading"; case .body: "Body" }
        }
        var font: Font {
            switch self { case .title: .title.bold(); case .heading: .title2.bold(); case .subheading: .title3.weight(.semibold); case .body: .body }
        }
        var sample: Font {
            switch self { case .title: .headline; case .heading: .subheadline.bold(); case .subheading: .subheadline.weight(.semibold); case .body: .subheadline }
        }
        /// Point size at the default Dynamic Type size, used to recognise a run's style.
        var size: CGFloat {
            switch self { case .title: 28; case .heading: 22; case .subheading: 20; case .body: 17 }
        }
    }

    struct Format: Codable, Equatable {
        var style: Style = .body
        var bold = false
        var italic = false
        var underline = false
        var strikethrough = false
    }

    enum Change { case style(Style), bold, italic, underline, strikethrough }

    private struct Run: Codable { var text: String; var format: Format }

    static func format(of c: AttributeContainer, context: Font.Context) -> Format {
        var f = Format()
        if let font = c.font {
            let r = font.resolve(in: context)
            let base = Style.allCases.map { s in (s, abs(s.font.resolve(in: context).pointSize - r.pointSize)) }
            f.style = base.min { $0.1 < $1.1 }?.0 ?? .body
            let styleIsBold = f.style.font.resolve(in: context).isBold
            f.bold = r.isBold && !styleIsBold || (styleIsBold && r.weight == .black)
            f.italic = r.isItalic
        }
        f.underline = c.underlineStyle != nil
        f.strikethrough = c.strikethroughStyle != nil
        return f
    }

    static func apply(_ f: Format, to c: inout AttributeContainer) {
        var font = f.style.font
        if f.bold { font = f.style == .body ? font.bold() : font.weight(.black) }
        if f.italic { font = font.italic() }
        c.font = f.style == .body && !f.bold && !f.italic ? nil : font
        c.underlineStyle = f.underline ? .single : nil
        c.strikethroughStyle = f.strikethrough ? .single : nil
    }

    static func encode(_ text: AttributedString, context: Font.Context) -> Data? {
        let runs = text.runs.map { run -> Run in
            var c = AttributeContainer()
            c.font = run.font
            c.underlineStyle = run.underlineStyle
            c.strikethroughStyle = run.strikethroughStyle
            return Run(text: String(text[run.range].characters), format: format(of: c, context: context))
        }
        return try? JSONEncoder().encode(runs)
    }

    static func decode(_ data: Data?) -> AttributedString? {
        guard let data, let runs = try? JSONDecoder().decode([Run].self, from: data) else { return nil }
        var out = AttributedString()
        for r in runs {
            var piece = AttributedString(r.text)
            var c = AttributeContainer()
            apply(r.format, to: &c)
            piece.mergeAttributes(c)
            out += piece
        }
        return out
    }
}
