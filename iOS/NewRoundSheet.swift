import SwiftUI
import SwiftData

/// "New Round" setup. Nothing is preset beyond sensible defaults; every parameter can be changed.
/// Also used to edit an existing favourite.
struct NewRoundSheet: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Favorite.order) private var favorites: [Favorite]
    @Query private var sightMarks: [SightMark]

    var editing: Favorite? = nil
    var onStart: ((Round) -> Void)? = nil

    @State private var distance = 70
    @State private var face = 122
    @State private var ends = 12
    @State private var arrows = 6
    @State private var saveFavorite = false
    @State private var customDistance = false
    @State private var customFace = false

    private let distances = [18, 30, 50, 70]
    private let faces = [40, 60, 80, 122]

    init(editing: Favorite? = nil, onStart: ((Round) -> Void)? = nil) {
        self.editing = editing
        self.onStart = onStart
        if let f = editing {
            _distance = State(initialValue: f.distance)
            _face = State(initialValue: f.faceCm)
            _ends = State(initialValue: f.ends)
            _arrows = State(initialValue: f.arrowsPerEnd)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    sheetHeader
                    VStack(spacing: 2) {
                        Text("\(distance) m")
                            .font(.system(size: 64, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.yellow)
                        Text("\(ends) ends × \(arrows) arrows · \(ends * arrows * 10) max")
                            .font(.subheadline).foregroundStyle(Theme.secondaryText)
                        if let mark = sightMarks.first(where: { $0.distance == distance }) {
                            SightMarkBadge(value: mark.value).padding(.top, 6)
                        }
                    }
                    .frame(maxWidth: .infinity)

                    chipSection("Distance", values: distances, unit: "m", selection: $distance, custom: $customDistance)
                    chipSection("Target Face (cm)", values: faces, unit: "cm", unitInChips: false, selection: $face, custom: $customFace)

                    VStack(spacing: 0) {
                        StepperRow(title: "Ends", value: $ends, range: 1...60)
                        Divider().padding(.horizontal, 16)
                        StepperRow(title: "Arrows per End", value: $arrows, range: 1...12)
                    }
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22))
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 80)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom) {
                Button(action: primaryAction) {
                    Label(editing == nil ? "Start Round" : "Save", systemImage: editing == nil ? "play.fill" : "checkmark")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Capsule().fill(Theme.yellow))
                        .shadow(color: Theme.yellow.opacity(0.35), radius: 18, y: 6)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
        }
        .presentationDragIndicator(.visible)
        // A full-height (.large) sheet turns opaque; a partial-height one keeps the system
        // Liquid Glass background, so the Scoring cards show through like the Figma.
        .presentationDetents([.fraction(0.9)])
    }

    /// Glass close / favourite buttons either side of the title, like the Figma.
    private var sheetHeader: some View {
        HStack {
            GlassIconButton(systemName: "xmark") { dismiss() }
                .accessibilityLabel("Close")
            Spacer()
            Text(editing == nil ? "New Round" : "Edit Favorite").font(.headline)
            Spacer()
            if editing == nil {
                GlassIconButton(systemName: saveFavorite ? "star.fill" : "star", tint: Theme.yellow) {
                    withAnimation(.snappy) { saveFavorite.toggle() }
                }
                .accessibilityLabel(saveFavorite ? "Saved as favorite" : "Save as favorite")
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
    }

    private func chipSection(_ title: String, values: [Int], unit: String, unitInChips: Bool = true,
                             selection: Binding<Int>, custom: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondaryText)
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 7) {
                    ForEach(values, id: \.self) { v in
                        chip(unitInChips ? "\(v) \(unit)" : "\(v)", on: !custom.wrappedValue && selection.wrappedValue == v) {
                            custom.wrappedValue = false; selection.wrappedValue = v
                        }
                    }
                    chip("Custom", on: custom.wrappedValue, fill: false) { custom.wrappedValue = true }
                }
            }
            if custom.wrappedValue {
                HStack {
                    Text("Custom \(title.replacingOccurrences(of: " (\(unit))", with: "").lowercased())")
                    Spacer()
                    TextField("0", value: selection, format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .font(.body.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Theme.yellow)
                        .frame(width: 70)
                    Text(unit).foregroundStyle(Theme.secondaryText)
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18))
            }
        }
    }

    /// Glass capsule chip. Number chips share the row; "Custom" hugs its text with
    /// proper side padding so it never looks squeezed.
    private func chip(_ label: String, on: Bool, fill: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(on ? .black : .white)
                .padding(.vertical, 11).padding(.horizontal, fill ? 6 : 14)
                .frame(maxWidth: fill ? .infinity : nil)
                .fixedSize(horizontal: !fill, vertical: false)
        }
        .buttonStyle(.plain)
        .glassEffect(on ? .regular.tint(Theme.yellow).interactive() : .regular.interactive(), in: Capsule())
    }

    private func primaryAction() {
        if let f = editing {
            f.distance = distance; f.faceCm = face; f.ends = ends; f.arrowsPerEnd = arrows
            try? ctx.save()
            SyncManager.shared.pushContextToWatch()
            dismiss()
            return
        }
        if saveFavorite {
            ctx.insert(Favorite(distance: distance, faceCm: face, ends: ends, arrowsPerEnd: arrows,
                                order: (favorites.map(\.order).max() ?? -1) + 1))
        }
        let round = Round(distance: distance, faceCm: face, endsPlanned: ends, arrowsPerEnd: arrows)
        ctx.insert(round)
        try? ctx.save()
        SyncManager.shared.pushContextToWatch()
        onStart?(round)
        dismiss()
    }
}

struct StepperRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    @State private var editing = false

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            HStack(spacing: 0) {
                stepButton("minus") { value = max(range.lowerBound, value - 1) }
                Text("\(value)")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.yellow)
                    .frame(width: 40)
                    .onTapGesture(count: 2) { editing = true }   // double-tap to type a custom number
                stepButton("plus") { value = min(range.upperBound, value + 1) }
            }
            .glassEffect(.regular.interactive(), in: Capsule())
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
        .alert(title, isPresented: $editing) {
            TextField(title, value: $value, format: .number).keyboardType(.numberPad)
            Button("Done") { value = min(max(value, range.lowerBound), range.upperBound) }
        }
    }

    private func stepButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 34)
        }
        .buttonStyle(.plain)
    }
}
