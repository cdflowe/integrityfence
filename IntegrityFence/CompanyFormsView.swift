import SwiftUI
import UniformTypeIdentifiers

@Observable
class FormsStore {
    static let shared = FormsStore()

    private let baseDir: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        baseDir = docs.appendingPathComponent("CompanyForms", isDirectory: true)
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
    }

    func allForms() -> [FormFile] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: baseDir,
            includingPropertiesForKeys: [.creationDateKey, .fileSizeKey],
            options: .skipsHiddenFiles
        )) ?? []

        return files.compactMap { url in
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            let date = attrs?[.creationDate] as? Date ?? Date()
            let size = attrs?[.size] as? Int ?? 0
            return FormFile(url: url, name: url.lastPathComponent, date: date, size: size)
        }
        .sorted { $0.date > $1.date }
    }

    func saveForm(from sourceURL: URL) -> Bool {
        guard sourceURL.startAccessingSecurityScopedResource() else { return false }
        defer { sourceURL.stopAccessingSecurityScopedResource() }

        let destName = uniqueName(for: sourceURL.lastPathComponent)
        let dest = baseDir.appendingPathComponent(destName)

        do {
            try FileManager.default.copyItem(at: sourceURL, to: dest)
            return true
        } catch {
            return false
        }
    }

    func deleteForm(at url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    private func uniqueName(for name: String) -> String {
        let dest = baseDir.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: dest.path) { return name }

        let stem = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var counter = 1
        while true {
            let candidate = ext.isEmpty ? "\(stem) (\(counter))" : "\(stem) (\(counter)).\(ext)"
            if !FileManager.default.fileExists(atPath: baseDir.appendingPathComponent(candidate).path) {
                return candidate
            }
            counter += 1
        }
    }
}

struct FormFile: Identifiable {
    let id = UUID()
    let url: URL
    let name: String
    let date: Date
    let size: Int

    var sizeLabel: String {
        if size < 1024 { return "\(size) B" }
        if size < 1024 * 1024 { return "\(size / 1024) KB" }
        return String(format: "%.1f MB", Double(size) / (1024 * 1024))
    }

    var icon: String {
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "pdf": return "doc.fill"
        case "doc", "docx": return "doc.text.fill"
        case "xls", "xlsx", "csv": return "tablecells.fill"
        case "png", "jpg", "jpeg", "heic": return "photo.fill"
        default: return "doc.fill"
        }
    }
}

struct CompanyFormsView: View {
    @State private var store = FormsStore.shared
    @State private var forms: [FormFile] = []
    @State private var showFilePicker = false
    @State private var showDeleteConfirm = false
    @State private var formToDelete: FormFile?
    private let auth = AuthManager.shared

    var body: some View {
        List {
            Section {
                if auth.canViewSettings {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        FormsNavRow(icon: "gearshape.fill", title: "App Settings",
                                    subtitle: "Tax rate, labor rates, margins, removal", color: Theme.orange)
                    }
                }
                if auth.canViewDashboard {
                    NavigationLink {
                        DashboardView()
                    } label: {
                        FormsNavRow(icon: "chart.bar.fill", title: "Stats Dashboard",
                                    subtitle: "Revenue, win rate, profit breakdown", color: .green)
                    }
                }
                NavigationLink {
                    JobMapView()
                } label: {
                    FormsNavRow(icon: "map.fill", title: "Job Map",
                                subtitle: "Pin job sites and get directions", color: .blue)
                }
                NavigationLink {
                    SupplierContactsView()
                } label: {
                    FormsNavRow(icon: "person.crop.rectangle.stack.fill", title: "Supplier Contacts",
                                subtitle: "Quick-dial your supplier reps", color: .purple)
                }
                NavigationLink {
                    VoiceMemosView()
                } label: {
                    FormsNavRow(icon: "mic.fill", title: "Voice Memos",
                                subtitle: "Record job site notes", color: .red)
                }
                NavigationLink {
                    BeforeAfterGalleryView()
                } label: {
                    FormsNavRow(icon: "photo.stack.fill", title: "Before & After",
                                subtitle: "Showcase your completed work", color: .teal)
                }
            }

            if forms.isEmpty {
                Section {
                    VStack(spacing: 16) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 44))
                            .foregroundStyle(.tertiary)
                        Text("No forms uploaded")
                            .foregroundStyle(.secondary)
                        Text("Add contracts, work orders, and other company documents")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                }
            } else {
                Section("\(forms.count) Document\(forms.count == 1 ? "" : "s")") {
                    ForEach(forms) { form in
                        Button {
                            openForm(form)
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: form.icon)
                                    .font(.title3)
                                    .foregroundStyle(Theme.orange)
                                    .frame(width: 28)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(form.name)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text("\(form.sizeLabel) — \(form.date.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 2)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                formToDelete = form
                                showDeleteConfirm = true
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showFilePicker = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(Theme.orange)
                        .font(.title3)
                }
            }
        }
        .fileImporter(
            isPresented: $showFilePicker,
            allowedContentTypes: [.pdf, .image, .plainText,
                                  UTType(filenameExtension: "doc") ?? .data,
                                  UTType(filenameExtension: "docx") ?? .data,
                                  UTType(filenameExtension: "xlsx") ?? .data,
                                  UTType(filenameExtension: "csv") ?? .data],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                for url in urls {
                    _ = store.saveForm(from: url)
                }
                loadForms()
            }
        }
        .alert("Delete Form?", isPresented: $showDeleteConfirm) {
            Button("Delete", role: .destructive) {
                if let form = formToDelete {
                    store.deleteForm(at: form.url)
                    loadForms()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let form = formToDelete {
                Text("Delete \"\(form.name)\"? This cannot be undone.")
            }
        }
        .onAppear { loadForms() }
    }

    private func loadForms() {
        forms = store.allForms()
    }

    private func openForm(_ form: FormFile) {
        UIApplication.shared.open(form.url)
    }
}

struct FormsNavRow: View {
    let icon: String
    let title: String
    let subtitle: String
    let color: Color

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.medium)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

#Preview {
    NavigationStack {
        CompanyFormsView()
    }
}
