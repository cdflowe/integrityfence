import SwiftUI
import PhotosUI

struct JobPhoto: Codable, Identifiable {
    let id: UUID
    let jobName: String
    let date: Date
    let beforeFileName: String?
    let afterFileName: String?
    let category: String

    private static var baseDir: URL {
        StorageManager.shared.directoryFor("BeforeAfter")
    }

    var beforeURL: URL? {
        guard let f = beforeFileName else { return nil }
        return Self.baseDir.appendingPathComponent(f)
    }

    var afterURL: URL? {
        guard let f = afterFileName else { return nil }
        return Self.baseDir.appendingPathComponent(f)
    }

    static func saveImage(_ data: Data) -> String {
        let name = StorageManager.shared.saveFile(data: data, subfolder: "BeforeAfter") ?? (UUID().uuidString + ".jpg")
        return name
    }

    static func deleteImage(_ fileName: String?) {
        guard let f = fileName else { return }
        StorageManager.shared.deleteFile(name: f, subfolder: "BeforeAfter")
    }
}

@Observable
class BeforeAfterStore {
    static let shared = BeforeAfterStore()
    var jobs: [JobPhoto] = []
    private let key = "beforeAfterJobs"

    init() { load() }

    func add(_ job: JobPhoto) {
        jobs.insert(job, at: 0)
        persist()
    }

    func update(_ job: JobPhoto) {
        if let idx = jobs.firstIndex(where: { $0.id == job.id }) {
            jobs[idx] = job
            persist()
        }
    }

    func delete(_ job: JobPhoto) {
        JobPhoto.deleteImage(job.beforeFileName)
        JobPhoto.deleteImage(job.afterFileName)
        jobs.removeAll { $0.id == job.id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(jobs) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([JobPhoto].self, from: data) {
            jobs = decoded
        }
    }
}

struct BeforeAfterGalleryView: View {
    @State private var store = BeforeAfterStore.shared
    @State private var showAddJob = false

    var body: some View {
        List {
            if store.jobs.isEmpty {
                Section {
                    VStack(spacing: 16) {
                        Image(systemName: "photo.stack.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(.tertiary)
                        Text("No before & after photos")
                            .foregroundStyle(.secondary)
                        Text("Capture your best work to show prospective customers")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                }
            } else {
                ForEach(store.jobs) { job in
                    NavigationLink {
                        BeforeAfterDetailView(job: job, store: store)
                    } label: {
                        HStack(spacing: 12) {
                            HStack(spacing: 2) {
                                thumbnailView(url: job.beforeURL, label: "B")
                                thumbnailView(url: job.afterURL, label: "A")
                            }
                            .frame(width: 80, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: 6))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(job.jobName)
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                Text(job.category)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(job.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            store.delete(job)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .navigationTitle("Before & After")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddJob = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(Theme.orange)
                        .font(.title3)
                }
            }
        }
        .sheet(isPresented: $showAddJob) {
            AddBeforeAfterSheet(store: store)
        }
    }

    @ViewBuilder
    private func thumbnailView(url: URL?, label: String) -> some View {
        if let url, let data = try? Data(contentsOf: url), let img = UIImage(data: data) {
            Image(uiImage: img)
                .resizable()
                .scaledToFill()
                .frame(width: 40, height: 40)
                .clipped()
        } else {
            Rectangle()
                .fill(Color.gray.opacity(0.15))
                .frame(width: 40, height: 40)
                .overlay {
                    Text(label)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
        }
    }
}

struct BeforeAfterDetailView: View {
    let job: JobPhoto
    let store: BeforeAfterStore
    @State private var beforePicker: [PhotosPickerItem] = []
    @State private var afterPicker: [PhotosPickerItem] = []
    @State private var shareURL: IdentifiableURL?
    @State private var refreshID = UUID()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text(job.jobName)
                    .font(.title3)
                    .fontWeight(.bold)

                HStack(spacing: 12) {
                    VStack(spacing: 6) {
                        Text("BEFORE")
                            .font(.caption)
                            .fontWeight(.bold)
                            .foregroundStyle(.red)
                        photoView(url: job.beforeURL)
                        PhotosPicker(selection: $beforePicker, maxSelectionCount: 1, matching: .images) {
                            Text(job.beforeURL != nil ? "Replace" : "Add Photo")
                                .font(.caption)
                                .foregroundStyle(Theme.orange)
                        }
                    }

                    Image(systemName: "arrow.right")
                        .font(.title2)
                        .foregroundStyle(Theme.orange)

                    VStack(spacing: 6) {
                        Text("AFTER")
                            .font(.caption)
                            .fontWeight(.bold)
                            .foregroundStyle(.green)
                        photoView(url: job.afterURL)
                        PhotosPicker(selection: $afterPicker, maxSelectionCount: 1, matching: .images) {
                            Text(job.afterURL != nil ? "Replace" : "Add Photo")
                                .font(.caption)
                                .foregroundStyle(Theme.orange)
                        }
                    }
                }
                .padding()

                if job.beforeURL != nil && job.afterURL != nil {
                    Button {
                        if let url = renderSideBySide() {
                            shareURL = IdentifiableURL(url: url)
                        }
                    } label: {
                        HStack {
                            Image(systemName: "square.and.arrow.up")
                            Text("Share Side-by-Side")
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.orange)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.vertical)
        }
        .id(refreshID)
        .background(Theme.background)
        .navigationTitle("Before & After")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: beforePicker) { _, items in
            handlePick(items, isBefore: true)
        }
        .onChange(of: afterPicker) { _, items in
            handlePick(items, isBefore: false)
        }
        .sheet(item: $shareURL) { item in
            ShareSheet(items: [item.url])
        }
    }

    @ViewBuilder
    private func photoView(url: URL?) -> some View {
        if let url, let data = try? Data(contentsOf: url), let img = UIImage(data: data) {
            Image(uiImage: img)
                .resizable()
                .scaledToFill()
                .frame(width: 150, height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.gray.opacity(0.15))
                .frame(width: 150, height: 150)
                .overlay {
                    Image(systemName: "photo")
                        .font(.title)
                        .foregroundStyle(.tertiary)
                }
        }
    }

    private func handlePick(_ items: [PhotosPickerItem], isBefore: Bool) {
        Task {
            guard let item = items.first,
                  let data = try? await item.loadTransferable(type: Data.self),
                  let uiImage = UIImage(data: data),
                  let jpeg = uiImage.jpegData(compressionQuality: 0.8) else { return }

            if isBefore {
                JobPhoto.deleteImage(job.beforeFileName)
                let fileName = JobPhoto.saveImage(jpeg)
                let updated = JobPhoto(
                    id: job.id, jobName: job.jobName, date: job.date,
                    beforeFileName: fileName, afterFileName: job.afterFileName,
                    category: job.category
                )
                store.update(updated)
            } else {
                JobPhoto.deleteImage(job.afterFileName)
                let fileName = JobPhoto.saveImage(jpeg)
                let updated = JobPhoto(
                    id: job.id, jobName: job.jobName, date: job.date,
                    beforeFileName: job.beforeFileName, afterFileName: fileName,
                    category: job.category
                )
                store.update(updated)
            }
            beforePicker = []
            afterPicker = []
            refreshID = UUID()
        }
    }

    private func renderSideBySide() -> URL? {
        guard let bURL = job.beforeURL, let aURL = job.afterURL,
              let bData = try? Data(contentsOf: bURL), let bImg = UIImage(data: bData),
              let aData = try? Data(contentsOf: aURL), let aImg = UIImage(data: aData) else { return nil }

        let size = CGSize(width: 1200, height: 640)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { _ in
            UIColor.black.setFill()
            UIBezierPath(rect: CGRect(origin: .zero, size: size)).fill()

            let halfW = size.width / 2 - 10
            bImg.draw(in: CGRect(x: 5, y: 40, width: halfW, height: size.height - 50))
            aImg.draw(in: CGRect(x: size.width / 2 + 5, y: 40, width: halfW, height: size.height - 50))

            let beforeAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 24),
                .foregroundColor: UIColor.red
            ]
            ("BEFORE" as NSString).draw(at: CGPoint(x: halfW / 2 - 30, y: 8), withAttributes: beforeAttrs)

            let afterAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 24),
                .foregroundColor: UIColor.green
            ]
            ("AFTER" as NSString).draw(at: CGPoint(x: size.width / 2 + halfW / 2 - 20, y: 8), withAttributes: afterAttrs)
        }

        guard let jpeg = image.jpegData(compressionQuality: 0.9) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("before_after_\(UUID().uuidString).jpg")
        try? jpeg.write(to: url)
        return url
    }
}

struct AddBeforeAfterSheet: View {
    let store: BeforeAfterStore
    @Environment(\.dismiss) private var dismiss
    @State private var jobName = ""
    @State private var category = ""
    @State private var beforeItems: [PhotosPickerItem] = []
    @State private var afterItems: [PhotosPickerItem] = []
    @State private var beforeData: Data?
    @State private var afterData: Data?

    var body: some View {
        NavigationStack {
            Form {
                Section("Job Details") {
                    TextField("Job / Customer Name", text: $jobName)
                    TextField("Fence Type (e.g. 6' Cedar Privacy)", text: $category)
                }

                Section("Before Photo") {
                    if let data = beforeData, let img = UIImage(data: data) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 150)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    PhotosPicker(selection: $beforeItems, maxSelectionCount: 1, matching: .images) {
                        HStack {
                            Image(systemName: "camera.fill")
                            Text(beforeData == nil ? "Select Before Photo" : "Change Photo")
                        }
                        .foregroundStyle(Theme.orange)
                    }
                }

                Section("After Photo") {
                    if let data = afterData, let img = UIImage(data: data) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 150)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    PhotosPicker(selection: $afterItems, maxSelectionCount: 1, matching: .images) {
                        HStack {
                            Image(systemName: "camera.fill")
                            Text(afterData == nil ? "Select After Photo" : "Change Photo")
                        }
                        .foregroundStyle(Theme.orange)
                    }
                }

                Section {
                    Button {
                        saveJob()
                    } label: {
                        HStack {
                            Spacer()
                            Text("Save")
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(canSave ? Theme.orange : Color.gray)
                    .disabled(!canSave)
                }
            }
            .navigationTitle("Add Before & After")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onChange(of: beforeItems) { _, items in
                loadPhoto(from: items) { beforeData = $0 }
            }
            .onChange(of: afterItems) { _, items in
                loadPhoto(from: items) { afterData = $0 }
            }
        }
    }

    private var canSave: Bool {
        !jobName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func loadPhoto(from items: [PhotosPickerItem], completion: @escaping (Data?) -> Void) {
        Task {
            guard let item = items.first,
                  let data = try? await item.loadTransferable(type: Data.self),
                  let img = UIImage(data: data),
                  let jpeg = img.jpegData(compressionQuality: 0.8) else { return }
            completion(jpeg)
        }
    }

    private func saveJob() {
        let beforeFile = beforeData.map { JobPhoto.saveImage($0) }
        let afterFile = afterData.map { JobPhoto.saveImage($0) }
        let job = JobPhoto(
            id: UUID(), jobName: jobName, date: Date(),
            beforeFileName: beforeFile, afterFileName: afterFile,
            category: category
        )
        store.add(job)
        dismiss()
    }
}
