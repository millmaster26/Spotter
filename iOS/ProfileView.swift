import SwiftUI
import SwiftData
import PhotosUI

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

    @AppStorage(Settings.name) private var name = ""
    @AppStorage(Settings.bow) private var bow = "Recurve"
    @AppStorage(Settings.drawWeight) private var drawWeight = 30
    @AppStorage(Settings.photo) private var photo: Data?
    @State private var photoItem: PhotosPickerItem?
    @AppStorage(Settings.magnifier) private var magnifier = true
    @AppStorage(Settings.hideScores) private var hideScores = false
    @AppStorage(WorkoutManager.enabledKey) private var saveToHealth = true

    @State private var confirmErase = false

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

                Section("Data") {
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
