import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers

/// Settings keys shared by the Profile page and the screens they change.
enum Settings {
    static let name = "profile.name"
    static let bow = "profile.bow"
    static let drawWeight = "profile.drawWeight"
    static let photo = "profile.photo"
    static let magnifier = "scoring.magnifier"
    static let hideScores = "scoring.hideScores"
}

/// Opens the Profile sheet. Shows the archer's initials once a name is set,
/// like the account button in Fitness / Workout.
struct ProfileButton: View {
    @AppStorage(Settings.name) private var name = ""
    @AppStorage(Settings.photo) private var photo: Data?
    @Environment(AppRouter.self) private var router

    var body: some View {
        Button { router.showProfile = true } label: {
            Group {
                if let photo, let ui = UIImage(data: photo) {
                    Image(uiImage: ui).resizable().scaledToFill().frame(width: 44, height: 44).clipShape(Circle())
                } else if let initials = initials(name) {
                    Text(initials).font(.system(size: 17, weight: .semibold, design: .rounded))
                } else {
                    Image(systemName: "person.fill").font(.system(size: 19, weight: .semibold))
                }
            }
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .accessibilityLabel("Profile")
    }
}

func initials(_ name: String) -> String? {
    let parts = name.split(separator: " ").prefix(2).compactMap(\.first)
    return parts.isEmpty ? nil : String(parts).uppercased()
}

/// Workout-style account sheet: avatar header, all-time stats, then grouped settings.
struct ProfileView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Round.startDate) private var rounds: [Round]
    @Query private var notes: [Note]
    @Query(sort: \SightMark.distance) private var sightMarks: [SightMark]
    @State private var addingOtherDistance = false
    @State private var otherDistance = ""

    @AppStorage(Settings.name) private var name = ""
    @AppStorage(Settings.bow) private var bow = "Recurve"
    @AppStorage(Settings.drawWeight) private var drawWeight = 30
    @AppStorage(Settings.photo) private var photo: Data?
    @State private var photoItem: PhotosPickerItem?
    @AppStorage(Settings.magnifier) private var magnifier = true
    @AppStorage(Settings.hideScores) private var hideScores = false
    @AppStorage(WorkoutManager.enabledKey) private var saveToHealth = true

    @State private var confirmErase = false
    @State private var importing = false
    @State private var importResult: String?

    private let bows = ["Recurve", "Compound", "Barebow", "Longbow"]

    var body: some View {
        NavigationStack {
            List {
                Section { header }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())

                Section { stats }
                    .listRowInsets(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))

                Section("Archer") {
                    LabeledContent("Name") {
                        TextField("Your name", text: $name)
                            .multilineTextAlignment(.trailing)
                            .textContentType(.name)
                    }
                    Picker("Bow", selection: $bow) {
                        ForEach(bows, id: \.self) { Text($0) }
                    }
                    Stepper(value: $drawWeight, in: 10...80) {
                        LabeledContent("Draw Weight", value: "\(drawWeight) lb")
                    }
                }

                sightMarksSection

                Section {
                    Toggle(isOn: $magnifier) {
                        Label("Magnifier While Plotting", systemImage: "plus.magnifyingglass")
                    }
                } header: {
                    Text("Scoring")
                } footer: {
                    Text("The magnifier floats above your finger so you can see exactly where the arrow lands.")
                }

                Section {
                    Toggle(isOn: $hideScores) {
                        Label("Hide Scores While Shooting", systemImage: "eye.slash")
                    }
                } header: {
                    Text("Focus")
                } footer: {
                    Text("Blurs arrow values and totals during a round so you can focus on your shot process. Every arrow is still scored, and the full results appear when you finish. Touch and hold the end panel to peek.")
                }

                Section {
                    Toggle(isOn: $saveToHealth) {
                        Label("Save Rounds as Workouts", systemImage: "heart.fill")
                    }
                    .onChange(of: saveToHealth) {
                        if saveToHealth { Task { await WorkoutManager.shared.requestAuthorization() } }
                    }
                } header: {
                    Text("Apple Health")
                } footer: {
                    Text("Each round is logged as an Archery workout with heart rate and active energy. With a paired Apple Watch, the Watch records it so heart rate comes from your wrist.")
                }

                Section {
                    LabeledContent {
                        Text(watchStatus).foregroundStyle(Theme.secondaryText)
                    } label: {
                        Label("Apple Watch", systemImage: "applewatch")
                    }
                } header: {
                    Text("Devices")
                } footer: {
                    Text("Favorites and notes sync to your Watch. Rounds you shoot on the Watch show up in History.")
                }

                Section {
                    Button { importing = true } label: {
                        Label("Import Rounds from CSV", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        SampleData.load(into: ctx)
                    } label: {
                        Label("Load Sample Data", systemImage: "wand.and.stars")
                    }
                    Button(role: .destructive) {
                        confirmErase = true
                    } label: {
                        Label("Erase All Rounds & Notes", systemImage: "trash")
                            .foregroundStyle(Theme.red)
                    }
                } header: {
                    Text("Data")
                } footer: {
                    Text("Import a CSV exported from another app (like RISE) or a spreadsheet. It needs Date, Distance and Score columns; Face, Ends, Arrows per End, X count and per-arrow scores are used when present.")
                }

                Section {
                } footer: {
                    Text("Archery Scoring \(version)")
                        .frame(maxWidth: .infinity)
                }
            }
            .listStyle(.insetGrouped)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Image(systemName: "checkmark") }
                        .buttonStyle(.glassProminent)
                        .tint(Theme.yellow)
                }
            }
            .confirmationDialog("Erase all rounds and notes?", isPresented: $confirmErase, titleVisibility: .visible) {
                Button("Erase All", role: .destructive) { SampleData.erase(ctx) }
            } message: {
                Text("This can't be undone. Favorites and settings are kept.")
            }
        }
        .tint(Theme.yellow)
        // On the outermost view: inside the List the importer never presented.
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText, .text]) { result in
            guard case .success(let url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url),
                  let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                importResult = "Couldn't open that file."
                return
            }
            importResult = CSVImport.importCSV(text, into: ctx).message
        }
        .alert("Import", isPresented: Binding(get: { importResult != nil }, set: { if !$0 { importResult = nil } })) {
            Button("OK") { importResult = nil }
        } message: {
            Text(importResult ?? "")
        }
    }

    // MARK: Sight marks

    private static let commonDistances = [18, 20, 25, 30, 40, 50, 60, 70, 90]

    private var sightMarksSection: some View {
        Section {
            ForEach(sightMarks) { mark in
                SightMarkRow(mark: mark) { saveMarks() }
            }
            .onDelete { idx in
                idx.map { sightMarks[$0] }.forEach(ctx.delete)
                saveMarks()
            }
            Menu {
                ForEach(Self.commonDistances.filter { d in !sightMarks.contains { $0.distance == d } }, id: \.self) { d in
                    Button("\(d) m") { addMark(d) }
                }
                Divider()
                Button("Other Distance…") { otherDistance = ""; addingOtherDistance = true }
            } label: {
                Label("Add Distance", systemImage: "plus.circle.fill")
            }
        } header: {
            Text("Sight Marks")
        } footer: {
            Text("Your mark shows on the Scoring card, when you start a round and while you shoot. Tap it during a round to adjust; the new mark is saved here.")
        }
        .alert("Distance", isPresented: $addingOtherDistance) {
            TextField("Metres", text: $otherDistance).keyboardType(.numberPad)
            Button("Add") { if let d = Int(otherDistance), d > 0 { addMark(d) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func addMark(_ distance: Int) {
        guard !sightMarks.contains(where: { $0.distance == distance }) else { return }
        // Start from the nearest saved mark so the new row is a sensible guess.
        let guess = sightMarks.min { abs($0.distance - distance) < abs($1.distance - distance) }?.value ?? 5
        ctx.insert(SightMark(distance: distance, value: guess))
        saveMarks()
    }

    private func saveMarks() {
        try? ctx.save()
        SyncManager.shared.pushContextToWatch()
    }

    private var header: some View {
        VStack(spacing: 8) {
            // Tap the avatar to choose a profile photo, like the Fitness account sheet.
            PhotosPicker(selection: $photoItem, matching: .images) {
                ProfileAvatar(name: name, photo: photo, size: 84)
                    .overlay(alignment: .bottom) {
                        Text("Edit").font(.caption2.weight(.semibold)).foregroundStyle(.white)
                            .frame(width: 84, height: 22)
                            .background(.black.opacity(0.45))
                    }
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                if photo != nil {
                    Button("Remove Photo", systemImage: "trash", role: .destructive) { photo = nil }
                }
            }
            .onChange(of: photoItem) {
                guard let item = photoItem else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        photo = NoteImageStore.downscaled(data, maxSide: 400)
                    }
                    photoItem = nil
                }
            }
            Text(name.isEmpty ? "Archer" : name).font(.title2.bold())
            Text(subtitle).font(.subheadline).foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .padding(.bottom, 4)
    }

    private var subtitle: String {
        var parts = ["\(bow) · \(drawWeight) lb"]
        if let first = rounds.first { parts.append("Since \(first.startDate.formatted(.dateTime.month(.abbreviated).year()))") }
        return parts.joined(separator: " · ")
    }

    private var finished: [Round] { rounds.filter(\.finished) }

    private var stats: some View {
        HStack(spacing: 0) {
            stat("Rounds", "\(finished.count)", Theme.yellow)
            Divider().frame(height: 36)
            stat("Arrows", "\(finished.reduce(0) { $0 + $1.shots.count })", Theme.green)
            Divider().frame(height: 36)
            stat("Best", finished.filter(\.isComplete).map(\.total).max().map(String.init) ?? "–", Theme.red)
            Divider().frame(height: 36)
            stat("Notes", "\(notes.count)", Theme.blue)
        }
    }

    private func stat(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
    }

    private var watchStatus: String {
        SyncManager.shared.watchPaired ? "Paired" : "Not Paired"
    }

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
}

/// Profile photo, or initials / a person glyph on the yellow gradient.
struct ProfileAvatar: View {
    var name: String
    var photo: Data?
    var size: CGFloat

    var body: some View {
        ZStack {
            if let photo, let ui = UIImage(data: photo) {
                Image(uiImage: ui).resizable().scaledToFill()
            } else {
                Circle().fill(LinearGradient(colors: [Theme.yellow, Color(red: 1, green: 0.62, blue: 0.04)],
                                             startPoint: .top, endPoint: .bottom))
                if let i = initials(name) {
                    Text(i).font(.system(size: size * 0.4, weight: .bold, design: .rounded)).foregroundStyle(.black)
                } else {
                    Image(systemName: "person.fill").font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(.black)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

/// "70 m ........ 8.1" with an editable value and a small stepper.
struct SightMarkRow: View {
    @Bindable var mark: SightMark
    var onChange: () -> Void

    var body: some View {
        HStack {
            Text("\(mark.distance) m").font(.body.weight(.semibold))
            Spacer()
            TextField("0", value: $mark.value, format: .number.precision(.fractionLength(0...2)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.system(.body, design: .rounded).weight(.bold))
                .foregroundStyle(Theme.yellow)
                .frame(width: 70)
                .onSubmit(onChange)
            Stepper("", value: $mark.value, step: 0.1)
                .labelsHidden()
        }
        .onChange(of: mark.value) { mark.updated = .now; onChange() }
    }
}
