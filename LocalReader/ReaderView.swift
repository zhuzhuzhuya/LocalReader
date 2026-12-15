import SwiftUI

struct ReaderView: View {
    @Environment(LibraryStore.self) private var store
    let bookID: UUID

    @State private var chapters: [Chapter] = []
    @State private var chapterIndex = 0
    @State private var showSettings = false
    @State private var showCatalog = false
    @State private var showSearch = false

    @AppStorage("fontSize") private var fontSize: Double = 19
    @AppStorage("lineSpacing") private var lineSpacing: Double = 8
    @AppStorage("theme") private var themeRaw: String = ReaderTheme.paper.rawValue

    private var theme: ReaderTheme { ReaderTheme(rawValue: themeRaw) ?? .paper }
    private var book: Book? { store.book(withID: bookID) }
    private var current: Chapter? {
        chapters.indices.contains(chapterIndex) ? chapters[chapterIndex] : nil
    }
    private var isBookmarked: Bool { book?.bookmarks.contains(chapterIndex) ?? false }

    var body: some View {
        ZStack {
            backgroundColor.ignoresSafeArea()
            if let chapter = current {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            Text(chapter.title)
                                .font(.title3.bold())
                                .id("top")
                            Text(chapter.body)
                                .font(.system(size: fontSize))
                                .lineSpacing(lineSpacing)
                                .textSelection(.enabled)
                            chapterNavButtons
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onChange(of: chapterIndex) {
                        proxy.scrollTo("top", anchor: .top)
                        store.updateProgress(bookID: bookID, chapter: chapterIndex)
                    }
                }
            } else {
                ProgressView("正在打开…")
            }
        }
        .foregroundStyle(textColor)
        .navigationTitle(book?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showCatalog = true } label: { Image(systemName: "list.bullet") }
                Button { showSearch = true } label: { Image(systemName: "magnifyingglass") }
                Button {
                    store.toggleBookmark(bookID: bookID, chapter: chapterIndex)
                } label: {
                    Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                }
                Button { showSettings = true } label: { Image(systemName: "textformat.size") }
            }
        }
        .sheet(isPresented: $showSettings) { settingsSheet }
        .sheet(isPresented: $showCatalog) { catalogSheet }
        .sheet(isPresented: $showSearch) {
            SearchInBookView(chapters: chapters) { index in
                chapterIndex = index
                showSearch = false
            }
        }
        .task {
            if let book {
                chapters = store.chapters(for: book)
                chapterIndex = min(book.currentChapter, max(chapters.count - 1, 0))
            }
        }
        .onDisappear {
            store.updateProgress(bookID: bookID, chapter: chapterIndex)
        }
    }

    private var chapterNavButtons: some View {
        HStack {
            Button("上一章") { chapterIndex = max(chapterIndex - 1, 0) }
                .disabled(chapterIndex == 0)
            Spacer()
            Text("\(chapterIndex + 1) / \(chapters.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("下一章") { chapterIndex = min(chapterIndex + 1, chapters.count - 1) }
                .disabled(chapterIndex >= chapters.count - 1)
        }
        .padding(.top, 24)
    }

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Section("字号 \(Int(fontSize))") {
                    Slider(value: $fontSize, in: 14...30, step: 1)
                }
                Section("行距 \(Int(lineSpacing))") {
                    Slider(value: $lineSpacing, in: 2...16, step: 1)
                }
                Section("主题") {
                    Picker("主题", selection: $themeRaw) {
                        ForEach(ReaderTheme.allCases) { t in
                            Text(t.rawValue).tag(t.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle("阅读设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("完成") { showSettings = false }
            }
        }
        .presentationDetents([.medium])
    }

    private var catalogSheet: some View {
        NavigationStack {
            List {
                if let marks = book?.bookmarks, !marks.isEmpty {
                    Section("书签") {
                        ForEach(marks, id: \.self) { i in
                            if chapters.indices.contains(i) {
                                Button(chapters[i].title) {
                                    chapterIndex = i
                                    showCatalog = false
                                }
                            }
                        }
                    }
                }
                Section("目录") {
                    ForEach(chapters) { chapter in
                        Button {
                            chapterIndex = chapter.index
                            showCatalog = false
                        } label: {
                            HStack {
                                Text(chapter.title)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                if chapter.index == chapterIndex {
                                    Spacer()
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("目录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("关闭") { showCatalog = false }
            }
        }
    }

    private var backgroundColor: Color {
        switch theme {
        case .paper: return Color(red: 0.96, green: 0.92, blue: 0.84)
        case .white: return .white
        case .night: return Color(red: 0.08, green: 0.08, blue: 0.10)
        case .green: return Color(red: 0.85, green: 0.92, blue: 0.85)
        }
    }

    private var textColor: Color {
        theme == .night ? Color(white: 0.85) : Color(white: 0.15)
    }
}

struct SearchInBookView: View {
    let chapters: [Chapter]
    let onSelect: (Int) -> Void
    @State private var query = ""

    private var results: [(chapter: Chapter, snippet: String)] {
        guard query.count >= 1 else { return [] }
        return chapters.compactMap { chapter in
            guard let range = chapter.body.range(of: query) else { return nil }
            let start = chapter.body.index(range.lowerBound, offsetBy: -20,
                                           limitedBy: chapter.body.startIndex) ?? chapter.body.startIndex
            let end = chapter.body.index(range.upperBound, offsetBy: 40,
                                         limitedBy: chapter.body.endIndex) ?? chapter.body.endIndex
            return (chapter, "…" + String(chapter.body[start..<end]).replacingOccurrences(of: "\n", with: " ") + "…")
        }
    }

    var body: some View {
        NavigationStack {
            List(results, id: \.chapter.index) { item in
                Button { onSelect(item.chapter.index) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.chapter.title).font(.subheadline.bold())
                        Text(item.snippet)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
            .searchable(text: $query, prompt: "在本书中搜索")
            .navigationTitle("搜索")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
