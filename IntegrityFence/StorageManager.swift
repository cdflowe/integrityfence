import Foundation

@Observable
class StorageManager {
    static let shared = StorageManager()

    private let bookmarkKey = "defaultStorageFolderBookmark"
    private let fm = FileManager.default

    var storageURL: URL? {
        didSet { createSubfoldersIfNeeded() }
    }

    var hasStorageFolder: Bool { storageURL != nil }

    var storagePath: String {
        storageURL?.lastPathComponent ?? "Not Set"
    }

    /// Detect the cloud provider name from the folder path
    var providerName: String {
        guard let url = storageURL else { return "" }
        let path = url.path
        if path.contains("Google Drive") || path.contains("com.google") { return "Google Drive" }
        if path.contains("iCloud") || path.contains("com.apple.CloudDocs") { return "iCloud Drive" }
        if path.contains("Dropbox") { return "Dropbox" }
        if path.contains("OneDrive") || path.contains("com.microsoft") { return "OneDrive" }
        return "Local"
    }

    var isCloudStorage: Bool {
        providerName != "Local" && providerName != ""
    }

    /// Whether the current storage is specifically iCloud Drive
    var isICloudStorage: Bool {
        providerName == "iCloud Drive"
    }

    init() {
        restoreBookmark()
    }

    // MARK: - Directory Access

    /// Base directory for a given file type.
    /// When a storage folder is set (e.g. iCloud Drive, Google Drive), files go there.
    /// Otherwise falls back to the app's local Documents directory.
    func directoryFor(_ name: String) -> URL {
        if let base = storageURL {
            let dir = base.appendingPathComponent(name, isDirectory: true)
            accessStorage {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            return dir
        } else {
            let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let dir = docs.appendingPathComponent(name, isDirectory: true)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
    }

    // Convenience accessors for each file type
    var bidDiagrams: URL { directoryFor("BidDiagrams") }
    var receipts: URL { directoryFor("Receipts") }
    var beforeAfter: URL { directoryFor("BeforeAfter") }
    var gallery: URL { directoryFor("Gallery") }
    var priceLists: URL { directoryFor("PriceLists") }
    var saleOrders: URL { directoryFor("SaleOrders") }
    var photos: URL { directoryFor("Photos") }

    // MARK: - File Operations

    /// Write data to a file in the given subfolder, returns the filename
    func saveFile(data: Data, subfolder: String, extension ext: String = "jpg") -> String? {
        let name = UUID().uuidString + ".\(ext)"
        let dir = directoryFor(subfolder)
        let url = dir.appendingPathComponent(name)
        let success: Bool
        if storageURL != nil {
            success = accessStorage {
                do {
                    try data.write(to: url)
                    return true
                } catch { return false }
            } ?? false
        } else {
            do {
                try data.write(to: url)
                success = true
            } catch { success = false }
        }
        return success ? name : nil
    }

    /// Read a file from a subfolder
    func readFile(name: String, subfolder: String) -> Data? {
        let dir = directoryFor(subfolder)
        let url = dir.appendingPathComponent(name)
        if let base = storageURL {
            let accessing = base.startAccessingSecurityScopedResource()
            defer { if accessing { base.stopAccessingSecurityScopedResource() } }
            return try? Data(contentsOf: url)
        }
        return try? Data(contentsOf: url)
    }

    /// Get full URL for a file in a subfolder
    func fileURL(name: String, subfolder: String) -> URL {
        return directoryFor(subfolder).appendingPathComponent(name)
    }

    /// Delete a file from a subfolder
    func deleteFile(name: String, subfolder: String) {
        let url = directoryFor(subfolder).appendingPathComponent(name)
        if storageURL != nil {
            accessStorage { try? fm.removeItem(at: url) }
        } else {
            try? fm.removeItem(at: url)
        }
    }

    /// Delete a file at a specific URL
    func deleteFile(at url: URL) {
        if storageURL != nil {
            accessStorage { try? fm.removeItem(at: url) }
        } else {
            try? fm.removeItem(at: url)
        }
    }

    /// List files in a subfolder
    func filesIn(subfolder: String) -> [URL] {
        let dir = directoryFor(subfolder)
        if storageURL != nil {
            return accessStorage {
                (try? fm.contentsOfDirectory(
                    at: dir,
                    includingPropertiesForKeys: [.creationDateKey, .fileSizeKey],
                    options: .skipsHiddenFiles
                )) ?? []
            } ?? []
        }
        return (try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.creationDateKey, .fileSizeKey],
            options: .skipsHiddenFiles
        )) ?? []
    }

    func filesIn(subfolder url: URL?) -> [URL] {
        guard let dir = url else { return [] }
        if storageURL != nil {
            return accessStorage {
                (try? fm.contentsOfDirectory(
                    at: dir,
                    includingPropertiesForKeys: [.creationDateKey, .fileSizeKey],
                    options: .skipsHiddenFiles
                )) ?? []
            } ?? []
        }
        return (try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.creationDateKey, .fileSizeKey],
            options: .skipsHiddenFiles
        )) ?? []
    }

    // MARK: - Copy external file into storage
    func savePriceList(from sourceURL: URL) -> URL? {
        copyFile(from: sourceURL, to: priceLists)
    }

    func saveSaleOrder(from sourceURL: URL) -> URL? {
        copyFile(from: sourceURL, to: saleOrders)
    }

    func savePhoto(_ data: Data, name: String) -> URL? {
        let dir = photos
        if storageURL != nil {
            return accessStorage {
                let url = dir.appendingPathComponent(name)
                try? data.write(to: url)
                return url
            }
        }
        let url = dir.appendingPathComponent(name)
        try? data.write(to: url)
        return url
    }

    // MARK: - Folder Selection

    func setStorageFolder(_ url: URL) {
        guard url.startAccessingSecurityScopedResource() else { return }
        defer { url.stopAccessingSecurityScopedResource() }

        if let bookmarkData = try? url.bookmarkData(
            options: .minimalBookmark,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            UserDefaults.standard.set(bookmarkData, forKey: bookmarkKey)
        }
        storageURL = url
    }

    func clearStorageFolder() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        storageURL = nil
    }

    // MARK: - Private

    /// Whether the storage bookmark failed to restore (stale/broken)
    var bookmarkFailed = false

    private func restoreBookmark() {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return }
        var isStale = false
        do {
            let url = try URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isStale)
            storageURL = url
            bookmarkFailed = false
            if isStale {
                // Try to refresh the bookmark
                if url.startAccessingSecurityScopedResource() {
                    setStorageFolder(url)
                    url.stopAccessingSecurityScopedResource()
                } else {
                    // Can't access — bookmark is broken
                    bookmarkFailed = true
                    storageURL = nil
                }
            }
        } catch {
            // Bookmark data is invalid or expired
            bookmarkFailed = true
            storageURL = nil
            UserDefaults.standard.removeObject(forKey: bookmarkKey)
        }
    }

    private func createSubfoldersIfNeeded() {
        guard storageURL != nil else { return }
        accessStorage {
            for name in ["BidDiagrams", "Receipts", "BeforeAfter", "Gallery", "PriceLists", "SaleOrders", "Photos"] {
                let dir = storageURL!.appendingPathComponent(name, isDirectory: true)
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }
    }

    private func copyFile(from sourceURL: URL, to destDir: URL) -> URL? {
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessing { sourceURL.stopAccessingSecurityScopedResource() } }

        if storageURL != nil {
            return accessStorage {
                let destName = uniqueName(for: sourceURL.lastPathComponent, in: destDir)
                let dest = destDir.appendingPathComponent(destName)
                try? fm.copyItem(at: sourceURL, to: dest)
                return dest
            }
        }
        let destName = uniqueName(for: sourceURL.lastPathComponent, in: destDir)
        let dest = destDir.appendingPathComponent(destName)
        try? fm.copyItem(at: sourceURL, to: dest)
        return dest
    }

    @discardableResult
    private func accessStorage<T>(_ operation: () -> T) -> T? {
        guard let url = storageURL else { return nil }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        return operation()
    }

    private func uniqueName(for name: String, in dir: URL) -> String {
        let dest = dir.appendingPathComponent(name)
        if !fm.fileExists(atPath: dest.path) { return name }
        let stem = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var counter = 1
        while true {
            let candidate = ext.isEmpty ? "\(stem) (\(counter))" : "\(stem) (\(counter)).\(ext)"
            if !fm.fileExists(atPath: dir.appendingPathComponent(candidate).path) {
                return candidate
            }
            counter += 1
        }
    }
}
