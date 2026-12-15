import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(LibraryStore.self) private var store
    @State private var importing = false
    @State private var renaming: Book?
    @State private var newTitle = ""
    @State private var searchText = ""

    private var visibleBooks: [Book] {
        let sorted = store.books.sorted {
            ($0.lastReadAt ?? $0.importedAt) > ($1.lastReadAt ?? $1.importedAt)
        }
        guard !searchText.isEmpty else { return sorted }
        return sorted.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.books.isEmpty {
                    ContentUnavailableView {
                        Label("书架是空的", systemImage: "books.vertical")
                    } description: {
                        Text("点右上角 + 导入 TXT 或 Markdown 文件，\n书籍只保存在这台手机上。")
                    } actions: {
                        Button("导入书籍") { importing = true }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    List {
                        ForEach(visibleBooks) { book in
                            NavigationLink(value: book.id) {
                                BookRow(book: book)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { store.delete(book) } label: {
                                    Label("删除", systemImage: "trash")
                                }
                                Button {
                                    newTitle = book.title
                                    renaming = book
                                } label: {
                                    Label("重命名", systemImage: "pencil")
                                }
                                .tint(.orange)
                            }
                        }
                    }
                    .searchable(text: $searchText, prompt: "搜索书名")
                }
            }
            .navigationTitle("本地书架")
            .toolbar {
                Button { importing = true } label: {
                    Image(systemName: "plus")
                }
            }
            .navigationDestination(for: UUID.self) { id in
                ReaderView(bookID: id)
            }
            .fileImporter(isPresented: $importing,
                          allowedContentTypes: [.plainText, .text]
                              + ["md", "markdown", "txt"].compactMap { UTType(filenameExtension: $0) },
                          allowsMultipleSelection: true) { result in
                if case .success(let urls) = result {
                    urls.forEach { store.importBook(from: $0) }
                }
            }
            .alert("导入出错", isPresented: .init(
                get: { store.errorMessage != nil },
                set: { if !$0 { store.errorMessage = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(store.errorMessage ?? "")
            }
            .alert("重命名", isPresented: .init(
                get: { renaming != nil },
                set: { if !$0 { renaming = nil } }
            )) {
                TextField("书名", text: $newTitle)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    if let book = renaming { store.rename(book, to: newTitle) }
                }
            }
        }
    }
}

struct BookRow: View {
    let book: Book

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.accentColor.opacity(0.85))
                    .frame(width: 46, height: 64)
                Text(String(book.title.prefix(2)))
                    .font(.headline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(4)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(book.title)
                    .font(.headline)
                    .lineLimit(2)
                Text("共 \(book.totalChapters) 章 · 已读 \(Int(book.progress * 100))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ProgressView(value: book.progress)
            }
        }
        .padding(.vertical, 4)
    }
}
