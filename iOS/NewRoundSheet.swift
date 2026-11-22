import SwiftUI
import SwiftData

/// "New Round" setup. Nothing is preset beyond sensible defaults; every parameter can be changed.
/// Also used to edit an existing favourite.
struct NewRoundSheet: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Favorite.order) private var favorites: [Favorite]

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
                    VStack(spacing: 2) {
                        Text("\(distance) m")
                            .font(.system(size: 64, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.yellow)
                        Text("\(ends) ends × \(arrows) arrows · \(ends * arrows * 10) max")
                            .font(.subheadline).foregroundStyle(Theme.secondaryText)
                    }
                    .frame(maxWidth: .infinity)

                    chipSection("Distance", values: distances, unit: "m", selection: $distance, custom: $customDistance)
                    chipSection("Target Face", values: faces, unit: "cm", selection: $face, custom: $customFace)

                    VStack(spacing: 0) {
                        StepperRow(title: "Ends", value: $ends, range: 1...60)
                        Divider().padding(.leading, 16)
                        StepperRow(title: "Arrows per End", value: $arrows, range: 1...12)
                    }
                    .background(RoundedRectangle(cornerRadius: 22).fill(.white.opacity(0.07)))
                }
                .padding(20)
                .padding(.bottom, 80)
            }
            .navigationTitle(editing == nil ? "New Round" : "Edit Favorite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                }
                if editing == nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { saveFavorite.toggle() } label: {
                            Image(systemName: saveFavorite ? "star.fill" : "star")
                                .foregroundStyle(saveFavorite ? Theme.yellow : .white)
                        }
                        .accessibilityLabel(saveFavorite ? "Saved as favorite" : "Save as favorite")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: primaryAction) {
                    Label(editing == nil ? "Start Round" : "Save", systemImage: editing == nil ? "play.fill" : "checkmark")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Capsule().fill(Theme.yellow))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func chipSection(_ title: String, values: [Int], unit: String, selection: Binding<Int>, custom: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondaryText)
            HStack(spacing: 8) {
                ForEach(values, id: \.self) { v in
                    chip("\(v) \(unit)", on: !custom.wrappedValue && selection.wrappedValue == v) {
                        custom.wrappedValue = false; selection.wrappedValue = v
                    }
                }
                chip("Custom", on: custom.wrappedValue) { custom.wrappedValue = true }
            }
            if custom.wrappedValue {
                HStack {
                    Text("Custom \(title.lowercased())")
                    Spacer()
                    TextField("0", value: selection, format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .font(.body.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Theme.yellow)
                        .frame(width: 70)
                    Text(unit).foregroundStyle(Theme.secondaryText)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16).fill(.white.opacity(0.07)))
            }
        }
    }

    private func chip(_ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(on ? .black : .white)
                .padding(.vertical, 10).padding(.horizontal, 4)
                .frame(maxWidth: .infinity)
                .background(Capsule().fill(on ? Theme.yellow : .white.opacity(0.1)))
        }
        .buttonStyle(.plain)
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
            .background(Capsule().fill(.white.opacity(0.1)))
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
