import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct PickerImageData: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { data in
            PickerImageData(data: data)
        }
    }
}

struct GalleryView: View {
    @State private var photoStore = PhotoStore.shared
    @State private var refreshID = UUID()
    @State private var showNewGallery = false
    @State private var newGalleryName = ""
    @State private var customCategories: [String] = UserDefaults.standard.stringArray(forKey: "customGalleryCategories") ?? []
    @State private var showDeleteAlert = false
    @State private var galleryToDelete = ""

    private var allCategories: [String] {
        var cats = PhotoStore.categories
        for name in customCategories where !cats.contains(name) {
            cats.append(name)
        }
        return cats
    }

    var body: some View {
        List {
            ForEach(allCategories, id: \.self) { category in
                NavigationLink {
                    FenceGalleryView(category: category)
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: iconFor(category))
                            .font(.title3)
                            .foregroundStyle(Theme.orange)
                            .frame(width: 30)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(category)
                                .font(.body)
                                .fontWeight(.medium)
                            let count = photoStore.photoCount(for: category)
                            Text("\(count) photo\(count == 1 ? "" : "s")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        galleryToDelete = category
                        showDeleteAlert = true
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
        .id(refreshID)
        .navigationTitle("Gallery")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // Persist any gallery that has photos so it survives fence type removal
            for cat in allCategories {
                if photoStore.photoCount(for: cat) > 0 {
                    PhotoStore.persistGalleryCategory(cat)
                }
            }
            refreshID = UUID()
        }
        .hamburgerMenu(extraTrailingItems: {
            Button {
                showNewGallery = true
            } label: {
                Image(systemName: "plus.circle.fill")
                    .foregroundStyle(Theme.orange)
            }
        })
        .alert("New Gallery", isPresented: $showNewGallery) {
            TextField("Gallery Name", text: $newGalleryName)
            Button("Add") {
                let name = newGalleryName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty && !allCategories.contains(name) {
                    customCategories.append(name)
                    PhotoStore.addCustomCategory(name)
                    newGalleryName = ""
                    refreshID = UUID()
                }
            }
            Button("Cancel", role: .cancel) { newGalleryName = "" }
        } message: {
            Text("Enter a name for the new gallery category")
        }
        .alert("Delete Gallery?", isPresented: $showDeleteAlert) {
            Button("Delete", role: .destructive) {
                // Delete all photos in this gallery
                let photos = photoStore.photoURLs(for: galleryToDelete)
                for url in photos {
                    photoStore.deletePhoto(at: url)
                }
                // Remove from persisted and custom lists
                PhotoStore.removeGalleryCategory(galleryToDelete)
                customCategories.removeAll { $0 == galleryToDelete }
                galleryToDelete = ""
                refreshID = UUID()
            }
            Button("Cancel", role: .cancel) { galleryToDelete = "" }
        } message: {
            let count = photoStore.photoCount(for: galleryToDelete)
            Text("This will delete the \"\(galleryToDelete)\" gallery\(count > 0 ? " and all \(count) photo\(count == 1 ? "" : "s") in it" : ""). This cannot be undone.")
        }
    }

    private func iconFor(_ category: String) -> String {
        if category.contains("Chain Link") { return "link" }
        if category.contains("Horizontal") { return "line.3.horizontal" }
        if category.contains("Shadowbox") { return "square.split.2x2" }
        if category.contains("Cap & Trim") { return "crown" }
        if category.lowercased().contains("vinyl") { return "square.grid.3x3.fill" }
        if category.lowercased().contains("composite") { return "square.stack.3d.up.fill" }
        if category.lowercased().contains("aluminum") { return "line.3.horizontal" }
        if category.lowercased().contains("iron") { return "line.3.horizontal.decrease" }
        // Check if it matches a document fence type
        if let ft = CustomFenceTypeStore.shared.types.first(where: { $0.displayName == category }) {
            return ft.icon
        }
        return "rectangle.split.3x3"
    }
}

struct FenceGalleryView: View {
    let category: String
    @State private var photoStore = PhotoStore.shared
    @State private var photos: [URL] = []
    @State private var selectedItems: [PhotosPickerItem] = []
    @State private var fullscreenPhoto: URL?

    private let columns = [
        GridItem(.flexible(), spacing: 4),
        GridItem(.flexible(), spacing: 4),
        GridItem(.flexible(), spacing: 4)
    ]

    var body: some View {
        ScrollView {
            if photos.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 48))
                        .foregroundStyle(.tertiary)
                    Text("No photos yet")
                        .foregroundStyle(.secondary)
                    Text("Add photos of completed \(category) jobs")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding(.top, 80)
            } else {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(photos, id: \.absoluteString) { url in
                        Button {
                            fullscreenPhoto = url
                        } label: {
                            AsyncImageFromURL(url: url)
                                .aspectRatio(1, contentMode: .fill)
                                .clipped()
                        }
                    }
                }
                .padding(4)
            }
        }
        .navigationTitle(category)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                PhotosPicker(selection: $selectedItems, maxSelectionCount: 10, matching: .images) {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(Theme.orange)
                        .font(.title3)
                }
            }
        }
        .onChange(of: selectedItems) { _, items in
            Task {
                for item in items {
                    if let result = try? await item.loadTransferable(type: PickerImageData.self) {
                        if let uiImage = UIImage(data: result.data),
                           let jpegData = uiImage.jpegData(compressionQuality: 0.8) {
                            _ = photoStore.savePhoto(jpegData, category: category)
                        }
                    }
                }
                selectedItems = []
                loadPhotos()
            }
        }
        .onAppear { loadPhotos() }
        .fullScreenCover(item: $fullscreenPhoto) { url in
            FullscreenPhotoView(url: url) {
                photoStore.deletePhoto(at: url)
                fullscreenPhoto = nil
                loadPhotos()
            }
        }
    }

    private func loadPhotos() {
        photos = photoStore.photoURLs(for: category)
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

struct AsyncImageFromURL: View {
    let url: URL

    var body: some View {
        if let data = try? Data(contentsOf: url),
           let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
        } else {
            Rectangle()
                .fill(Color.gray.opacity(0.2))
                .overlay {
                    Image(systemName: "photo")
                        .foregroundStyle(.tertiary)
                }
        }
    }
}

struct FullscreenPhotoView: View {
    let url: URL
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirm = false
    @State private var showAnnotate = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let data = try? Data(contentsOf: url),
                   let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFit()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(.white)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showAnnotate = true
                    } label: {
                        Image(systemName: "pencil.tip.crop.circle")
                            .foregroundStyle(Theme.orange)
                    }
                    Button {
                        showDeleteConfirm = true
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.red)
                    }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .alert("Delete Photo?", isPresented: $showDeleteConfirm) {
                Button("Delete", role: .destructive) { onDelete() }
                Button("Cancel", role: .cancel) {}
            }
            .fullScreenCover(isPresented: $showAnnotate) {
                if let data = try? Data(contentsOf: url),
                   let uiImage = UIImage(data: data) {
                    PhotoAnnotationView(image: uiImage, saveURL: url)
                }
            }
        }
    }
}

struct Annotation: Identifiable {
    let id = UUID()
    var position: CGPoint
    var text: String
    var color: Color
}

struct PhotoAnnotationView: View {
    let image: UIImage
    let saveURL: URL
    @Environment(\.dismiss) private var dismiss
    @State private var annotations: [Annotation] = []
    @State private var selectedColor: Color = .orange
    @State private var currentText = ""
    @State private var showTextInput = false
    @State private var tapLocation: CGPoint = .zero
    @State private var showShareSheet = false
    @State private var shareImage: URL?

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                ZStack {
                    Color.black.ignoresSafeArea()

                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: geo.size.width, maxHeight: geo.size.height)
                        .onTapGesture { location in
                            tapLocation = location
                            showTextInput = true
                        }
                        .overlay {
                            ForEach(annotations) { ann in
                                AnnotationLabel(annotation: ann)
                                    .position(ann.position)
                            }
                        }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(.white)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        ForEach([Color.orange, .red, .green, .blue, .white], id: \.self) { color in
                            Circle()
                                .fill(color)
                                .frame(width: selectedColor == color ? 24 : 18)
                                .overlay {
                                    if selectedColor == color {
                                        Circle().stroke(.white, lineWidth: 2)
                                    }
                                }
                                .onTapGesture { selectedColor = color }
                        }
                    }
                    Button {
                        shareImage = renderAnnotatedImage()
                        if shareImage != nil { showShareSheet = true }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .foregroundStyle(.white)
                    }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .alert("Add Measurement", isPresented: $showTextInput) {
                TextField("e.g. 45 ft, Gate here", text: $currentText)
                Button("Add") {
                    if !currentText.isEmpty {
                        annotations.append(Annotation(position: tapLocation, text: currentText, color: selectedColor))
                        currentText = ""
                    }
                }
                Button("Cancel", role: .cancel) { currentText = "" }
            } message: {
                Text("Tap to place a label on the photo")
            }
            .sheet(isPresented: $showShareSheet) {
                if let shareImage {
                    ShareSheet(items: [shareImage])
                }
            }
        }
    }

    private func renderAnnotatedImage() -> URL? {
        let size = image.size
        let renderer = UIGraphicsImageRenderer(size: size)
        let annotated = renderer.image { ctx in
            image.draw(at: .zero)
            for ann in annotations {
                let screenBounds = UIApplication.shared.connectedScenes
                    .compactMap { ($0 as? UIWindowScene)?.keyWindow?.bounds }
                    .first ?? CGRect(x: 0, y: 0, width: 390, height: 844)
                let scaleX = size.width / screenBounds.width
                let scaleY = size.height / screenBounds.height
                let scaledPoint = CGPoint(x: ann.position.x * scaleX, y: ann.position.y * scaleY)

                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: 28 * scaleX),
                    .foregroundColor: UIColor(ann.color),
                    .backgroundColor: UIColor.black.withAlphaComponent(0.6)
                ]
                let textSize = (ann.text as NSString).size(withAttributes: attrs)
                let rect = CGRect(
                    x: scaledPoint.x - textSize.width / 2,
                    y: scaledPoint.y - textSize.height / 2,
                    width: textSize.width + 8 * scaleX,
                    height: textSize.height + 4 * scaleY
                )
                UIColor.black.withAlphaComponent(0.6).setFill()
                UIBezierPath(roundedRect: rect, cornerRadius: 6 * scaleX).fill()
                (ann.text as NSString).draw(
                    at: CGPoint(x: rect.origin.x + 4 * scaleX, y: rect.origin.y + 2 * scaleY),
                    withAttributes: attrs
                )
            }
        }
        guard let data = annotated.jpegData(compressionQuality: 0.9) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("annotated_\(UUID().uuidString).jpg")
        try? data.write(to: url)
        return url
    }
}

struct AnnotationLabel: View {
    let annotation: Annotation

    var body: some View {
        Text(annotation.text)
            .font(.caption)
            .fontWeight(.bold)
            .foregroundStyle(annotation.color)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(.black.opacity(0.7))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

#Preview {
    NavigationStack {
        GalleryView()
    }
}
