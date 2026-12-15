import Foundation

struct Book: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var fileName: String          // stored file name inside Documents/Books
    var importedAt: Date = Date()
    var totalChapters: Int = 1
    var currentChapter: Int = 0   // 0-based
    var lastReadAt: Date?
    var bookmarks: [Int] = []     // chapter indices

    var progress: Double {
        guard totalChapters > 0 else { return 0 }
        return Double(currentChapter + 1) / Double(totalChapters)
    }
}

struct Chapter: Identifiable, Hashable {
    var id: Int { index }
    var index: Int
    var title: String
    var body: String
}

enum ReaderTheme: String, CaseIterable, Identifiable {
    case paper = "纸色"
    case white = "纯白"
    case night = "夜间"
    case green = "护眼"
    var id: String { rawValue }
}
