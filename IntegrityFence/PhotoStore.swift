import SwiftUI
import PhotosUI

@Observable
class PhotoStore {
    static let shared = PhotoStore()

    static let builtInCategories: [String] = [
        "4' Chain Link", "5' Chain Link", "6' Chain Link"
    ] + WoodFenceStyle.allCases.map(\.rawValue)

    /// All categories: built-in + document fence types + custom user-created
    static var categories: [String] {
        var all = builtInCategories
        // Add document fence type names
        let docTypes = CustomFenceTypeStore.shared.types.map(\.displayName)
        for name in docTypes where !all.contains(name) {
            all.append(name)
        }
        // Add any persisted gallery names (survives fence type removal)
        let persisted = UserDefaults.standard.stringArray(forKey: "persistedGalleryCategories") ?? []
        for name in persisted where !all.contains(name) {
            all.append(name)
        }
        return all
    }

    /// Persist a gallery name so it survives fence type removal
    static func persistGalleryCategory(_ name: String) {
        var persisted = UserDefaults.standard.stringArray(forKey: "persistedGalleryCategories") ?? []
        if !persisted.contains(name) {
            persisted.append(name)
            UserDefaults.standard.set(persisted, forKey: "persistedGalleryCategories")
        }
    }

    /// Remove a persisted gallery category
    static func removeGalleryCategory(_ name: String) {
        var persisted = UserDefaults.standard.stringArray(forKey: "persistedGalleryCategories") ?? []
        persisted.removeAll { $0 == name }
        UserDefaults.standard.set(persisted, forKey: "persistedGalleryCategories")

        var custom = UserDefaults.standard.stringArray(forKey: "customGalleryCategories") ?? []
        custom.removeAll { $0 == name }
        UserDefaults.standard.set(custom, forKey: "customGalleryCategories")
    }

    func directoryFor(_ category: String) -> URL {
        let safe = category.replacingOccurrences(of: "'", with: "ft")
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "&", with: "and")
        return StorageManager.shared.directoryFor("Gallery/\(safe)")
    }

    func photoURLs(for category: String) -> [URL] {
        let dir = directoryFor(category)
        let files = StorageManager.shared.filesIn(subfolder: dir)
        return files.filter { $0.pathExtension.lowercased() == "jpg" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func savePhoto(_ data: Data, category: String) -> URL? {
        let safe = category.replacingOccurrences(of: "'", with: "ft")
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "&", with: "and")
        guard let name = StorageManager.shared.saveFile(data: data, subfolder: "Gallery/\(safe)") else {
            return nil
        }
        return directoryFor(category).appendingPathComponent(name)
    }

    func deletePhoto(at url: URL) {
        StorageManager.shared.deleteFile(at: url)
    }

    func photoCount(for category: String) -> Int {
        photoURLs(for: category).count
    }

    static func addCustomCategory(_ name: String) {
        var custom = UserDefaults.standard.stringArray(forKey: "customGalleryCategories") ?? []
        if !custom.contains(name) {
            custom.append(name)
            UserDefaults.standard.set(custom, forKey: "customGalleryCategories")
        }
    }
}
