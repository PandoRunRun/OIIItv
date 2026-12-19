import SwiftUI

struct SearchView: View {
    @State private var query = ""
    @State private var items: [MgtvSearchItem] = []
    @State private var trending: [String] = []
    @State private var isSearching = false

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 36, alignment: .top),
        count: 4
    )

    var body: some View {
        ZStack {
            AppTheme.canvas.ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 32) {
                    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !trending.isEmpty {
                        VStack(alignment: .leading, spacing: 18) {
                            Text("热门搜索")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white)

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 16)], alignment: .leading, spacing: 16) {
                                ForEach(trending.prefix(12), id: \.self) { term in
                                    Button(term) {
                                        query = term
                                    }
                                    .buttonStyle(.bordered)
                                    .buttonBorderShape(.capsule)
                                }
                            }
                        }
                        .padding(.horizontal, 60)
                    } else if isSearching {
                        ProgressView()
                            .controlSize(.large)
                            .tint(.white)
                            .frame(maxWidth: .infinity, minHeight: 240)
                    } else if !items.isEmpty {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 36) {
                            ForEach(items) { item in
                                LandscapeShowCardLink(
                                    title: item.title,
                                    imageURL: item.thumbnail,
                                    collectionId: item.collectionId,
                                    detailPoster: item.thumbnail
                                )
                            }
                        }
                        .padding(.horizontal, 60)
                    } else if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("未找到相关内容")
                            .font(.title3)
                            .foregroundStyle(AppTheme.textSecondary)
                            .padding(.horizontal, 60)
                    }
                }
                .padding(.vertical, 40)
            }
        }
        .navigationTitle("搜索")
        .searchable(text: $query, prompt: "搜索节目、剧集")
        .task {
            if let res = try? await APIClient.shared.search(query: "") {
                trending = res.trending ?? []
            }
        }
        .onChange(of: query) { _, newValue in
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                items = []
                return
            }
            Task {
                isSearching = true
                if let res = try? await APIClient.shared.search(query: trimmed) {
                    if query.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed {
                        items = res.items
                    }
                }
                isSearching = false
            }
        }
    }
}
