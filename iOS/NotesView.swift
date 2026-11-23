import SwiftUI
import UIKit
import SwiftData
import PhotosUI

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
                    searchField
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
            .listSectionSpacing(Layout.cardSpacing + 4)
            .contentMargins(.horizontal, Layout.margin, for: .scrollContent)
            .contentMargins(.top, 0, for: .scrollContent)
            .scrollDismissesKeyboard(.immediately)
            .overlay {
                if notes.isEmpty {
                    ContentUnavailableView("No Notes", systemImage: "list.bullet.clipboard",
                                           description: Text("Tap the compose button to write one."))
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Note.self) { NoteEditorView(note: $0, onCompose: compose) }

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
                .font(.system(size: 19, weight: .semibold))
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
    /// New note from the compose button (Notes tab only).
    var onCompose: (() -> Void)? = nil

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router: AppRouter?
    @Query private var rounds: [Round]

    @StateObject private var controller = NoteTextController()
    @State private var loaded = false
    @State private var showFormat = false
    @State private var showPhotoPicker = false
    @State private var showCamera = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var linkPrompt = false
    @State private var linkAddress = ""
    @State private var linkTitle = ""
    @State private var tappedImage: ImageAttachment?
    @State private var viewingImage: UIImage?
    @State private var confirmDelete = false
    @FocusState private var titleFocused: Bool

    private var linkedRound: Round? { rounds.first { $0.id == note.roundID } }
    private var editing: Bool { controller.isEditing || titleFocused }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Title", text: $note.title, axis: .vertical)
                    .font(.title.bold())
                    .focused($titleFocused)
                    .submitLabel(.next)
                    .onSubmit { controller.beginEditing(at: 0) }
                if note.linkLabel != nil { linkCard }
                NoteTextView(controller: controller)
                // Tapping below the text starts typing at the end, like Notes.
                Color.clear.frame(height: 240).contentShape(Rectangle())
                    .onTapGesture { controller.beginEditing(at: controller.attributedText.length) }
            }
            .padding(.horizontal, 25)   // Apple Notes' text margin
            .padding(.top, 6)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar { topBar }
        .tint(Theme.blue)
        .safeAreaInset(edge: .bottom) { bottomBar }
        .onChange(of: titleFocused) { if titleFocused { withAnimation(.snappy) { showFormat = false } } }
        .onChange(of: controller.isEditing) { if !controller.isEditing { withAnimation(.snappy) { showFormat = false } } }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItems, maxSelectionCount: 10, matching: .images)
        .onChange(of: photoItems) {
            let picked = photoItems
            guard !picked.isEmpty else { return }
            photoItems = []
            Task { await addPhotos(picked) }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { addImage($0) }.ignoresSafeArea()
        }
        .fullScreenCover(item: Binding(get: { viewingImage.map(IdentifiedImage.init) }, set: { viewingImage = $0?.image })) { item in
            ImageViewer(image: item.image)
        }
        .confirmationDialog("Photo", isPresented: Binding(get: { tappedImage != nil }, set: { if !$0 { tappedImage = nil } }),
                            titleVisibility: .hidden, presenting: tappedImage) { img in
            Button("View") { viewingImage = img.original }
            Button("Small") { controller.resize(img, to: 0.34) }
            Button("Medium") { controller.resize(img, to: 0.6) }
            Button("Large") { controller.resize(img, to: 1) }
            Button("Delete Photo", role: .destructive) { deleteImage(img) }
        }
        .alert("Add Link", isPresented: $linkPrompt) {
            TextField("Address", text: $linkAddress).keyboardType(.URL).textInputAutocapitalization(.never)
            if controller.selectedText.isEmpty { TextField("Text (optional)", text: $linkTitle) }
            Button("Add") { addLink() }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this note?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Note", role: .destructive) { ctx.delete(note); try? ctx.save(); dismiss() }
        }
        .onAppear(perform: load)
        .onDisappear(perform: commit)
    }

    // MARK: Bars

    @ToolbarContentBuilder
    private var topBar: some ToolbarContent {
        if editing {
            ToolbarItem(placement: .topBarTrailing) {
                Button { controller.endEditing(); titleFocused = false } label: { Image(systemName: "checkmark") }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.blue)
            }
        } else {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: "\(note.displayTitle)\n\n\(note.body)") { Image(systemName: "square.and.arrow.up") }
                Menu {
                    Button(note.pinned ? "Unpin Note" : "Pin Note", systemImage: note.pinned ? "pin.slash" : "pin") {
                        note.pinned.toggle(); try? ctx.save()
                    }
                    Button("Delete Note", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: { Image(systemName: "ellipsis") }
            }
        }
    }

    /// Notes' bottom bar when reading (checklist, attach, link + compose), and the
    /// formatting bar above the keyboard while typing.
    @ViewBuilder
    private var bottomBar: some View {
        if showFormat {
            FormatPanel(current: controller.currentFormat, apply: { controller.apply($0) },
                        list: { controller.toggleList($0) }) {
                withAnimation(.snappy) { showFormat = false }
                controller.setFormatPanel(false)   // keyboard comes back, cursor unchanged
            }
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 30))
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
            HStack {
                GlassEffectContainer {
                    HStack(spacing: 26) {
                        if editing {
                            Button {
                                if titleFocused { titleFocused = false; controller.beginEditing(at: 0) }
                                controller.setFormatPanel(true)
                                withAnimation(.snappy) { showFormat = true }
                            } label: {
                                Image(systemName: "textformat")
                            }
                            .accessibilityLabel("Format")
                        }
                        Button { titleFocused = false; controller.toggleList(.checklist) } label: { Image(systemName: "checklist") }
                            .accessibilityLabel("Checklist")
                        attachMenu
                        Button { prepareLink() } label: { Image(systemName: "link") }
                            .accessibilityLabel("Add Link")
                    }
                    .font(.system(size: 20, weight: .medium))
                    .padding(.horizontal, 22)
                    .frame(height: 50)
                    .glassEffect(.regular.interactive(), in: Capsule())
                }
                Spacer()
                if editing {
                    EmptyView()   // swipe down on the note hides the keyboard
                } else if let onCompose {
                    Button(action: onCompose) {
                        Image(systemName: "square.and.pencil").font(.system(size: 20, weight: .medium))
                            .frame(width: 50, height: 50)
                    }
                    .glassEffect(.regular.interactive(), in: Circle())
                    .accessibilityLabel("New Note")
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(editing ? Theme.blue : .white)
            .padding(.horizontal, 16)
            .padding(.bottom, editing ? 10 : 4)
        }
    }

    private var attachMenu: some View {
        Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take Photo", systemImage: "camera") { controller.endEditing(); showCamera = true }
            }
            Button("Choose Photo", systemImage: "photo.on.rectangle") { controller.endEditing(); showPhotoPicker = true }
        } label: {
            Image(systemName: "paperclip")
        }
        .accessibilityLabel("Attach")
    }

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
            controller.endEditing()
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

    // MARK: Content

    private func load() {
        guard !loaded else { return }
        loaded = true
        let images = Dictionary(note.attachments.compactMap { a in UIImage(data: a.imageData).map { (a.id, $0) } },
                                uniquingKeysWith: { a, _ in a })
        var text = NoteDoc.decode(note.richBody, images: images) ?? RichNote.legacyText(note.richBody, plain: note.body)
        // Never show (and later save) an empty body for a note that has text.
        if NoteDoc.plain(text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            text = RichNote.legacyText(nil, plain: note.body)
        }
        // Photos added before photos were inline go at the end of the note, but only
        // for notes saved by the old editor; otherwise a deleted photo would come back.
        let isNewFormat = NoteDoc.decode(note.richBody, images: [:]) != nil
        var placed = Set<UUID>()
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { v, _, _ in
            if let i = v as? ImageAttachment { placed.insert(i.id) }
        }
        for a in note.attachments.sorted(by: { $0.created < $1.created }) where !isNewFormat && !placed.contains(a.id) {
            if let img = UIImage(data: a.imageData) {
                text.append(NSAttributedString(string: "\n", attributes: NoteFonts.attributes(.init())))
                text.append(NSAttributedString(attachment: ImageAttachment(id: a.id, image: img, widthFraction: 1)))
            }
        }
        controller.load(text)
        controller.onChange = { store() }
        controller.onImageTap = { tappedImage = $0 }
        if note.title.isEmpty && note.body.isEmpty { titleFocused = true }
    }

    private func store() {
        // Only after the note loaded and the user changed something.
        guard loaded, controller.userEdited else { return }
        let text = controller.attributedText
        note.body = NoteDoc.plain(text)
        note.richBody = NoteDoc.encode(text)
        // Photos removed from the text (backspace, cut, Delete Photo) are deleted for good.
        var inText = Set<UUID>()
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { v, _, _ in
            if let i = v as? ImageAttachment { inText.insert(i.id) }
        }
        for a in note.attachments where !inText.contains(a.id) {
            note.attachments.removeAll { $0.id == a.id }
            ctx.delete(a)
        }
    }

    private func prepareLink() {
        titleFocused = false
        linkAddress = ""
        linkTitle = ""
        if !controller.isEditing { controller.beginEditing(at: controller.attributedText.length) }
        linkPrompt = true
    }

    private func addLink() {
        var address = linkAddress.trimmingCharacters(in: .whitespaces)
        guard !address.isEmpty else { return }
        if !address.contains("://") { address = "https://" + address }
        guard let url = URL(string: address) else { return }
        controller.addLink(url, title: linkTitle)
    }

    private func addPhotos(_ picked: [PhotosPickerItem]) async {
        for item in picked {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else { continue }
            addImage(image)
        }
    }

    private func addImage(_ image: UIImage) {
        guard let jpeg = NoteImageStore.downscaled(image.jpegData(compressionQuality: 0.95) ?? Data()),
              let stored = UIImage(data: jpeg) else { return }
        let a = NoteAttachment(imageData: jpeg)
        ctx.insert(a)
        note.attachments.append(a)
        controller.insertImage(id: a.id, image: stored)
    }

    private func deleteImage(_ img: ImageAttachment) {
        controller.remove(img)
        if let a = note.attachments.first(where: { $0.id == img.id }) {
            note.attachments.removeAll { $0.id == img.id }
            ctx.delete(a)
        }
        store()
    }

    private func commit() {
        guard loaded else { return }
        store()
        if note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            note.attachments.isEmpty {
            ctx.delete(note)
        } else if controller.userEdited {
            note.modified = .now
        }
        try? ctx.save()
        SyncManager.shared.pushContextToWatch()
    }
}

private struct IdentifiedImage: Identifiable {
    let image: UIImage
    var id: ObjectIdentifier { ObjectIdentifier(image) }
}

/// Full-screen photo, pinch to zoom.
struct ImageViewer: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            Image(uiImage: image).resizable().scaledToFit()
                .scaleEffect(scale)
                .gesture(MagnifyGesture().onChanged { scale = max(1, $0.magnification) }.onEnded { _ in withAnimation { scale = 1 } })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            GlassIconButton(systemName: "xmark") { dismiss() }.padding(16)
        }
    }
}

/// Notes' "Aa" panel: paragraph styles as a row of text in each style, then
/// B / I / U / S, then list types.
struct FormatPanel: View {
    var current: RichNote.Format
    var apply: (RichNote.Change) -> Void
    var list: (RichNote.ListKind) -> Void
    var onClose: () -> Void
    @State private var format: RichNote.Format = .init()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Format").font(.headline)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(RichNote.Style.allCases, id: \.self) { s in
                        Button { format.style = s; apply(.style(s)) } label: {
                            Text(s.label).font(s.sample).fixedSize()
                                .foregroundStyle(format.style == s ? .white : .primary)
                                .padding(.horizontal, 12).frame(height: 40)
                                .background(Capsule().fill(format.style == s ? Theme.blue : .clear))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack(spacing: 10) {
                group {
                    segment("bold", on: format.bold) { format.bold.toggle(); apply(.bold) }
                    segment("italic", on: format.italic) { format.italic.toggle(); apply(.italic) }
                    segment("underline", on: format.underline) { format.underline.toggle(); apply(.underline) }
                    segment("strikethrough", on: format.strikethrough) { format.strikethrough.toggle(); apply(.strikethrough) }
                }
                group {
                    segment("checklist", on: false) { list(.checklist) }
                    segment("list.bullet", on: false) { list(.bullet) }
                    segment("list.dash", on: false) { list(.dash) }
                    segment("list.number", on: false) { list(.numbered) }
                }
            }
        }
        .padding(18)
        .onAppear { format = current }
    }

    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 0) { content() }
            .frame(maxWidth: .infinity)
            .glassEffect(.regular, in: Capsule())
    }

    private func segment(_ icon: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                .foregroundStyle(on ? Theme.blue : .primary)
                .frame(maxWidth: .infinity, minHeight: 42)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Stores note formatting as plain runs (style, bold, italic, …) so it survives saving
/// regardless of which SwiftUI attributes are codable.
enum RichNote {
    static let todo = "○ "
    static let done = "● "
    static let bullet = "• "

    enum ListKind { case checklist, bullet, dash, numbered
        func marker(number: Int) -> String {
            switch self { case .checklist: "○ "; case .bullet: "• "; case .dash: "– "; case .numbered: "\(number). " }
        }
    }

    struct ListPrefix { var kind: ListKind; var length: Int; var number = 0; var checked = false }

    /// The list marker a line starts with, if any.
    static func listPrefix(of line: String) -> ListPrefix? {
        if line.hasPrefix("○ ") { return .init(kind: .checklist, length: 2) }
        if line.hasPrefix("● ") { return .init(kind: .checklist, length: 2, checked: true) }
        if line.hasPrefix("• ") { return .init(kind: .bullet, length: 2) }
        if line.hasPrefix("– ") { return .init(kind: .dash, length: 2) }
        let digits = line.prefix { $0.isNumber }
        if !digits.isEmpty, digits.count <= 3, line.dropFirst(digits.count).hasPrefix(". "), let n = Int(digits) {
            return .init(kind: .numbered, length: digits.count + 2, number: n)
        }
        return nil
    }

    enum Style: String, Codable, CaseIterable {
        case title, heading, subheading, body
        var label: String {
            switch self { case .title: "Title"; case .heading: "Heading"; case .subheading: "Subheading"; case .body: "Body" }
        }
        var font: Font {
            switch self { case .title: .title.bold(); case .heading: .title2.bold(); case .subheading: .title3.weight(.semibold); case .body: .body }
        }
        var sample: Font {
            switch self { case .title: .title2.bold(); case .heading: .headline; case .subheading: .subheadline.weight(.semibold); case .body: .body }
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

    struct Run: Codable { var text: String; var format: Format }

    /// Notes saved before the UIKit editor: format runs, with "○ " / "● " checklist text.
    static func legacyText(_ data: Data?, plain: String) -> NSMutableAttributedString {
        let out = NSMutableAttributedString()
        if let data, let runs = try? JSONDecoder().decode([Run].self, from: data) {
            for r in runs { out.append(NSAttributedString(string: r.text, attributes: NoteFonts.attributes(r.format))) }
        } else {
            out.append(NSAttributedString(string: plain, attributes: NoteFonts.attributes(.init())))
        }
        // Turn old text checkboxes into real ones.
        var i = 0
        while i < out.length {
            let ns = out.string as NSString
            let line = ns.paragraphRange(for: NSRange(location: i, length: 0))
            let head = ns.substring(with: NSRange(location: line.location, length: min(2, line.length)))
            if head == "○ " || head == "● " {
                let box = NSMutableAttributedString(attachment: CheckboxAttachment(checked: head == "● "))
                box.addAttributes(NoteFonts.attributes(.init()), range: NSRange(location: 0, length: 1))
                out.replaceCharacters(in: NSRange(location: line.location, length: 1), with: box)
            }
            i = NSMaxRange((out.string as NSString).paragraphRange(for: NSRange(location: line.location, length: 0)))
            if i == line.location { i += 1 }
        }
        return out
    }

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
