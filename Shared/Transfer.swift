import Foundation

struct Transfer: Codable {
    let id: UUID
    let text: String
    let created: Date
    static let lifetime: TimeInterval = 120
    static var location: URL? {
        #if os(iOS)
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:"group.com.yajasmalhotra.ducking")?
            .appendingPathComponent("dictation.json")
        #else
        nil
        #endif
    }
    static func read(from file: URL? = location, now: Date = Date()) -> Self? {
        guard let file, let data = try? Data(contentsOf:file),
              let item = try? JSONDecoder().decode(Self.self,from:data),
              (0..<lifetime).contains(now.timeIntervalSince(item.created)) else { return nil }
        return item
    }
    func save(to file: URL? = location) throws {
        guard let file else { throw CocoaError(.fileNoSuchFile) }
        var fileURL = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try JSONEncoder().encode(self).write(to:file,options:[.atomic,.completeFileProtection])
        try? fileURL.setResourceValues(values)
    }
    static func clear() {
        if let file = location { try? FileManager.default.removeItem(at:file) }
    }
}
