import Foundation
import Observation

@Observable
final class LibraryStore {
    private(set) var books: [Book] = []
    var errorMessage: String?

    private var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var booksDir: URL { documentsURL.appendingPathComponent("Books", isDirectory: true) }
    private var metadataURL: URL { documentsURL.appendingPathComponent("library.json") }

    init() {
        try? FileManager.default.createDirectory(at: booksDir, withIntermediateDirectories: true)
        load()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: metadataURL),
              let decoded = try? JSONDecoder().decode([Book].self, from: data) else { return }
        books = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(books) {
            try? data.write(to: metadataURL, options: .atomic)
        }
    }

    // MARK: - Import

    func importBook(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        do {
            let data = try Data(contentsOf: url)
            guard let text = TextDecoder.decode(data) else {
                errorMessage = "无法识别这个文件的编码，暂时只支持 TXT / Markdown 文本。"
                return
            }
            let title = url.deletingPathExtension().lastPathComponent
            let fileName = UUID().uuidString + ".txt"
            try text.write(to: booksDir.appendingPathComponent(fileName),
                           atomically: true, encoding: .utf8)
            let chapters = ChapterParser.parse(text)
            let book = Book(title: title, fileName: fileName, totalChapters: chapters.count)
            books.insert(book, at: 0)
            save()
        } catch {
            errorMessage = "导入失败：\(error.localizedDescription)"
        }
    }

    func delete(_ book: Book) {
        try? FileManager.default.removeItem(at: booksDir.appendingPathComponent(book.fileName))
        books.removeAll { $0.id == book.id }
        save()
    }

    func rename(_ book: Book, to newTitle: String) {
        guard let i = books.firstIndex(where: { $0.id == book.id }),
              !newTitle.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        books[i].title = newTitle
        save()
    }

    func updateProgress(bookID: UUID, chapter: Int) {
        guard let i = books.firstIndex(where: { $0.id == bookID }) else { return }
        books[i].currentChapter = chapter
        books[i].lastReadAt = Date()
        save()
    }

    func toggleBookmark(bookID: UUID, chapter: Int) {
        guard let i = books.firstIndex(where: { $0.id == bookID }) else { return }
        if let pos = books[i].bookmarks.firstIndex(of: chapter) {
            books[i].bookmarks.remove(at: pos)
        } else {
            books[i].bookmarks.append(chapter)
            books[i].bookmarks.sort()
        }
        save()
    }

    func book(withID id: UUID) -> Book? { books.first { $0.id == id } }

    func chapters(for book: Book) -> [Chapter] {
        let url = booksDir.appendingPathComponent(book.fileName)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return ChapterParser.parse(text)
    }
}

// MARK: - Text decoding (UTF-8 / UTF-16 / GB18030)

enum TextDecoder {
    static func decode(_ data: Data) -> String? {
        // UTF-16 files almost always carry a BOM; check it first.
        // Without this, GBK bytes can sometimes "successfully" decode
        // as UTF-16 garbage and never reach the GB18030 fallback.
        if data.count >= 2 {
            let b0 = data[data.startIndex], b1 = data[data.startIndex + 1]
            if (b0 == 0xFF && b1 == 0xFE) || (b0 == 0xFE && b1 == 0xFF) {
                return String(data: data, encoding: .utf16)
            }
        }
        if let s = String(data: data, encoding: .utf8) {
            return s.hasPrefix("\u{FEFF}") ? String(s.dropFirst()) : s
        }
        let gb = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        if let s = String(data: data, encoding: String.Encoding(rawValue: gb)) { return s }
        return String(data: data, encoding: .utf16)
    }
}

// MARK: - Chapter splitting

enum ChapterParser {
    /// Splits plain text into chapters by common Chinese/English headings.
    /// Falls back to chunking by length when no headings are found.
    static func parse(_ raw: String) -> [Chapter] {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let pattern = #"^\s*(第[0-9零一二三四五六七八九十百千两]+[章节卷回部篇].{0,40}|Chapter\s+\d+.{0,40}|序章|楔子|引子|后记|尾声|番外.{0,30})\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else {
            return chunk(text)
        }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard matches.count >= 2 else { return chunk(text) }

        var chapters: [Chapter] = []
        // Preface before first heading
        if let first = matches.first, first.range.location > 0 {
            let preface = ns.substring(with: NSRange(location: 0, length: first.range.location))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !preface.isEmpty {
                chapters.append(Chapter(index: 0, title: "前言", body: preface))
            }
        }
        for (i, match) in matches.enumerated() {
            let title = ns.substring(with: match.range)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let bodyStart = match.range.location + match.range.length
            let bodyEnd = i + 1 < matches.count ? matches[i + 1].range.location : ns.length
            let body = ns.substring(with: NSRange(location: bodyStart, length: bodyEnd - bodyStart))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            chapters.append(Chapter(index: chapters.count, title: title, body: body))
        }
        return chapters
    }

    private static func chunk(_ text: String, size: Int = 6000) -> [Chapter] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [Chapter(index: 0, title: "正文", body: "")] }
        var result: [Chapter] = []
        var start = trimmed.startIndex
        while start < trimmed.endIndex {
            let end = trimmed.index(start, offsetBy: size, limitedBy: trimmed.endIndex) ?? trimmed.endIndex
            result.append(Chapter(index: result.count,
                                  title: "第 \(result.count + 1) 部分",
                                  body: String(trimmed[start..<end])))
            start = end
        }
        return result
    }
}
