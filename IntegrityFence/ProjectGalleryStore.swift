import SwiftUI
import PhotosUI

// MARK: - Project Gallery Photo Model

struct ProjectGalleryPhoto: Codable, Identifiable {
    let id: UUID
    let customerID: UUID
    let name: String           // user-typed name, e.g. "JoeSmith-Medina"
    let fenceCategory: String  // e.g. "4' Chain Link", "6' Cedar Privacy"
    let fileName: String       // stored file name
    let date: Date

    init(id: UUID = UUID(), customerID: UUID, name: String,
         fenceCategory: String, fileName: String, date: Date = Date()) {
        self.id = id
        self.customerID = customerID
        self.name = name
        self.fenceCategory = fenceCategory
        self.fileName = fileName
        self.date = date
    }

    var thumbnail: UIImage? {
        guard let data = StorageManager.shared.readFile(name: fileName, subfolder: "Gallery/\(Self.safeCategory(fenceCategory))") else { return nil }
        return UIImage(data: data)
    }

    static func safeCategory(_ category: String) -> String {
        category.replacingOccurrences(of: "'", with: "ft")
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "&", with: "and")
    }
}

// MARK: - Project Gallery Store

@Observable
class ProjectGalleryStore {
    static let shared = ProjectGalleryStore()
    private let key = "projectGalleryPhotos"
    var allPhotos: [ProjectGalleryPhoto] = []

    init() { load() }

    func photos(for customerID: UUID) -> [ProjectGalleryPhoto] {
        allPhotos.filter { $0.customerID == customerID }.sorted { $0.date > $1.date }
    }

    func addPhoto(customerID: UUID, name: String, fenceCategory: String, imageData: Data) {
        let safeCategory = ProjectGalleryPhoto.safeCategory(fenceCategory)
        guard let fileName = StorageManager.shared.saveFile(data: imageData, subfolder: "Gallery/\(safeCategory)") else { return }

        // Ensure the fence category exists in the gallery
        let allCategories = PhotoStore.categories + (UserDefaults.standard.stringArray(forKey: "customGalleryCategories") ?? [])
        if !allCategories.contains(fenceCategory) {
            PhotoStore.addCustomCategory(fenceCategory)
        }

        let photo = ProjectGalleryPhoto(
            customerID: customerID,
            name: name,
            fenceCategory: fenceCategory,
            fileName: fileName
        )
        allPhotos.append(photo)
        save()
    }

    func deletePhoto(_ photo: ProjectGalleryPhoto) {
        let safeCategory = ProjectGalleryPhoto.safeCategory(photo.fenceCategory)
        StorageManager.shared.deleteFile(name: photo.fileName, subfolder: "Gallery/\(safeCategory)")
        allPhotos.removeAll { $0.id == photo.id }
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(allPhotos) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }

    private func load() {
        if let d = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([ProjectGalleryPhoto].self, from: d) {
            allPhotos = decoded
        }
    }
}

// MARK: - Add Project Gallery View

struct AddProjectGalleryView: View {
    let customerID: UUID
    let customerName: String
    let linkedBids: [SavedBid]
    var onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var photoName = ""
    @State private var selectedCategory = ""
    @State private var selectedItems: [PhotosPickerItem] = []
    @State private var capturedImages: [UIImage] = []
    @State private var showCamera = false
    @State private var isSaving = false

    private var fenceCategories: [String] {
        let bidCategories = linkedBids.map(\.category).filter { !$0.isEmpty }
        return Array(Set(bidCategories)).sorted()
    }

    var body: some View {
        Form {
            Section("Gallery Name") {
                TextField("e.g. \(customerName.replacingOccurrences(of: " ", with: ""))-Medina", text: $photoName)
                    .font(.subheadline)
            }

            Section("Fence Type") {
                if fenceCategories.isEmpty {
                    Text("No linked bids — enter a category")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("e.g. 4' Chain Link", text: $selectedCategory)
                        .font(.subheadline)
                } else if fenceCategories.count == 1 {
                    HStack {
                        Text(fenceCategories[0])
                            .font(.subheadline)
                        Spacer()
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                } else {
                    ForEach(fenceCategories, id: \.self) { cat in
                        Button {
                            selectedCategory = cat
                        } label: {
                            HStack {
                                Text(cat)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if selectedCategory == cat {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                }
                            }
                        }
                    }
                }
            }

            Section {
                if !capturedImages.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(capturedImages.enumerated()), id: \.offset) { idx, img in
                                ZStack(alignment: .topTrailing) {
                                    Image(uiImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 80, height: 80)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))

                                    Button {
                                        capturedImages.remove(at: idx)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(.white)
                                            .background(Circle().fill(.black.opacity(0.5)))
                                    }
                                    .offset(x: 4, y: -4)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                HStack(spacing: 16) {
                    Button {
                        showCamera = true
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "camera.fill")
                                .font(.title2)
                            Text("Camera")
                                .font(.caption2)
                        }
                        .foregroundStyle(Theme.orange)
                        .frame(maxWidth: .infinity)
                    }

                    PhotosPicker(selection: $selectedItems, maxSelectionCount: 20, matching: .images) {
                        VStack(spacing: 6) {
                            Image(systemName: "photo.on.rectangle")
                                .font(.title2)
                            Text("Photos")
                                .font(.caption2)
                        }
                        .foregroundStyle(.blue)
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 8)
            } header: {
                Text("Photos (\(capturedImages.count))")
            } footer: {
                Text("Take photos or choose from your library. All photos will be saved to the \(resolvedCategory.isEmpty ? "fence type" : resolvedCategory) gallery.")
            }

            if !capturedImages.isEmpty {
                Section {
                    Button {
                        savePhotos()
                    } label: {
                        HStack {
                            Spacer()
                            if isSaving {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "square.and.arrow.down")
                                    .foregroundStyle(.white)
                                Text("Save \(capturedImages.count) Photo\(capturedImages.count == 1 ? "" : "s")")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.white)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(canSave ? Theme.orange : Color.gray)
                    .disabled(!canSave || isSaving)
                }
            }
        }
        .navigationTitle("Add Project Photos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Cancel") { dismiss() }
            }
        }
        .sheet(isPresented: $showCamera) {
            CheckPhotoPicker(sourceType: .camera) { image in
                capturedImages.append(image)
            }
        }
        .onChange(of: selectedItems) { _, items in
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        await MainActor.run { capturedImages.append(img) }
                    }
                }
                await MainActor.run { selectedItems = [] }
            }
        }
        .onAppear {
            if fenceCategories.count == 1 {
                selectedCategory = fenceCategories[0]
            }
        }
    }

    private var resolvedCategory: String {
        if fenceCategories.count == 1 { return fenceCategories[0] }
        return selectedCategory
    }

    private var canSave: Bool {
        !photoName.trimmingCharacters(in: .whitespaces).isEmpty &&
        !resolvedCategory.isEmpty &&
        !capturedImages.isEmpty
    }

    private func savePhotos() {
        guard canSave else { return }
        isSaving = true
        let name = photoName.trimmingCharacters(in: .whitespaces)
        let category = resolvedCategory

        DispatchQueue.global(qos: .userInitiated).async {
            for img in capturedImages {
                if let data = img.jpegData(compressionQuality: 0.8) {
                    ProjectGalleryStore.shared.addPhoto(
                        customerID: customerID,
                        name: name,
                        fenceCategory: category,
                        imageData: data
                    )
                }
            }
            DispatchQueue.main.async {
                isSaving = false
                onSave()
                dismiss()
            }
        }
    }
}
