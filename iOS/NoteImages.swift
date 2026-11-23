import SwiftUI
import SwiftData
import PhotosUI

/// Photos attached to a note: a grid under the text, tap to view full screen,
/// touch and hold to delete.
struct NoteImagesGrid: View {
    let note: Note
    @Environment(\.modelContext) private var ctx
    @State private var viewing: NoteAttachment?

    private var sorted: [NoteAttachment] { note.attachments.sorted { $0.created < $1.created } }

    var body: some View {
        if !note.attachments.isEmpty {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(sorted) { a in
                    if let ui = UIImage(data: a.imageData) {
                        Button { viewing = a } label: {
                            Color.clear
                                .aspectRatio(1, contentMode: .fit)
                                .overlay(Image(uiImage: ui).resizable().scaledToFill())
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Delete Photo", systemImage: "trash", role: .destructive) {
                                ctx.delete(a)
                                try? ctx.save()
                            }
                        }
                    }
                }
            }
            .fullScreenCover(item: $viewing) { a in PhotoViewer(attachment: a) }
        }
    }
}

struct PhotoViewer: View {
    let attachment: NoteAttachment
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if let ui = UIImage(data: attachment.imageData) {
                Image(uiImage: ui).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            GlassIconButton(systemName: "xmark") { dismiss() }
                .padding(16)
        }
    }
}

/// Picks photos and stores them on the note, downscaled so notes stay small.
struct AddPhotosButton: View {
    let note: Note
    @Environment(\.modelContext) private var ctx
    @State private var items: [PhotosPickerItem] = []

    var body: some View {
        PhotosPicker(selection: $items, maxSelectionCount: 10, matching: .images) {
            Image(systemName: "photo.badge.plus")
        }
        .accessibilityLabel("Add Photos")
        .onChange(of: items) {
            let picked = items
            items = []
            Task { await add(picked) }
        }
    }

    private func add(_ picked: [PhotosPickerItem]) async {
        for item in picked {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let jpeg = NoteImageStore.downscaled(data) else { continue }
            let a = NoteAttachment(imageData: jpeg)
            ctx.insert(a)
            note.attachments.append(a)
        }
        note.modified = .now
        try? ctx.save()
    }
}

enum NoteImageStore {
    static func downscaled(_ data: Data, maxSide: CGFloat = 2048) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }
}
