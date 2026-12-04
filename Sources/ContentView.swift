import SwiftUI
import WebKit
import Photos

struct GiphyResponse: Codable {
    let data: [GifObject]
    let pagination: GiphyPagination
}

struct GiphyPagination: Codable {
    let totalCount: Int
    let count: Int
    let offset: Int

    enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
        case count
        case offset
    }
}

struct GifObject: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let images: GifImages

    static func == (lhs: GifObject, rhs: GifObject) -> Bool {
        lhs.id == rhs.id
    }
}

struct GifImages: Codable {
    let fixedWidthSmall: GifRendition
    let original: GifRendition

    enum CodingKeys: String, CodingKey {
        case fixedWidthSmall = "fixed_width_small"
        case original
    }
}

struct GifRendition: Codable {
    let url: String
}
struct AnimatedGifView: UIViewRepresentable {
    let url: URL
    var contentMode: String = "cover"

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView()
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.isUserInteractionEnabled = false
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let html = """
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
        <style>
            body, html { margin: 0; padding: 0; width: 100%; height: 100%; background-color: transparent; overflow: hidden; }
            img { width: 100%; height: 100%; object-fit: \(contentMode); }
        </style>
        </head>
        <body>
            <img src="\(url.absoluteString)" />
        </body>
        </html>
        """
        uiView.loadHTMLString(html, baseURL: nil)
    }
}
@MainActor
class GiphyViewModel: ObservableObject {
    @Published var gifs: [GifObject] = []
    @Published var searchText: String = ""
    @Published var selectedGif: GifObject? = nil

    @Published var isLoading: Bool = false
    @Published var isFetchingMore: Bool = false
    @Published var hasMorePages: Bool = true
    @Published var errorMessage: String?

    @Published var isDownloading: Bool = false
    @Published var downloadStatusMessage: String?
    @Published var showDownloadAlert: Bool = false

    private let apiKey = "ocCUdU8AzpI2TDV0NwunJQe9O5bAAwNs"
    private var currentOffset = 0
    private let pageSize = 20

    func startNewSearch() async {
        selectedGif = nil
        currentOffset = 0
        hasMorePages = true
        gifs = []

        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        await fetchGifs(query: trimmed, isInitial: true)
    }

    func loadMoreIfNeeded(currentItem: GifObject) async {
        guard let lastItem = gifs.last,
              lastItem.id == currentItem.id,
              !isLoading, !isFetchingMore, hasMorePages else { return }

        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        await fetchGifs(query: trimmed, isInitial: false)
    }

    private func fetchGifs(query: String, isInitial: Bool) async {
        if isInitial { isLoading = true } else { isFetchingMore = true }
        errorMessage = nil

        var components = URLComponents(string: "https://giphy.com")
        components?.queryItems = [
            URLQueryItem(name: "api_key", value: apiKey),
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: "\(pageSize)"),
            URLQueryItem(name: "offset", value: "\(currentOffset)"),
            URLQueryItem(name: "rating", value: "pg-13")
        ]

        guard let url = components?.url else {
            isLoading = false
            isFetchingMore = false
            return
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode != 200 {
                errorMessage = "API Error (\(httpResponse.statusCode)). Check your API key."
                isLoading = false
                isFetchingMore = false
                return
            }

            let decoded = try JSONDecoder().decode(GiphyResponse.self, from: data)
            let existingIds = Set(gifs.map { $0.id })
            let newUniqueGifs = decoded.data.filter { !existingIds.contains($0.id) }

            gifs.append(contentsOf: newUniqueGifs)
            currentOffset += decoded.pagination.count
            hasMorePages = currentOffset < decoded.pagination.totalCount
        } catch {
            errorMessage = "Failed to load GIFs: \(error.localizedDescription)"
        }

        isLoading = false
        isFetchingMore = false
    }

    func downloadGif(_ gif: GifObject) async {
        guard let url = URL(string: gif.images.original.url), !isDownloading else { return }
        isDownloading = true
        defer { isDownloading = false }

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            downloadStatusMessage = "Permission denied. Enable Photo Library access in Settings."
            showDownloadAlert = true
            return
        }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
            }
            downloadStatusMessage = "Saved animated GIF to your Photos!"
            showDownloadAlert = true
        } catch {
            downloadStatusMessage = "Download failed: \(error.localizedDescription)"
            showDownloadAlert = true
        }
    }
}
struct ContentView: View {
    @StateObject private var viewModel = GiphyViewModel()
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

    var body: some View {
        ZStack {
            Color(white: 0.35).ignoresSafeArea()

            VStack(spacing: 18) {
                Text("GIPHY")
                    .font(.system(size: 28, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 6)
                    .background(Color(white: 0.25))
                    .overlay(Rectangle().stroke(Color.black, lineWidth: 2))
                    .padding(.top, 8)

                HStack {
                    TextField(
                        "",
                        text: $viewModel.searchText,
                        prompt: Text("Search Bar").foregroundColor(Color(white: 0.45))
                    )
                    .foregroundStyle(.white)
                    .font(.system(size: 18, weight: .semibold))
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit { Task { await viewModel.startNewSearch() } }
                    .onChange(of: viewModel.searchText) { _, newValue in
                        if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            viewModel.gifs = []
                            viewModel.selectedGif = nil
                        }
                    }

                    if !viewModel.searchText.isEmpty {
                        Button {
                            viewModel.searchText = ""
                            viewModel.gifs = []
                            viewModel.selectedGif = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Color(white: 0.55))
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color(white: 0.16))
                .overlay(Rectangle().stroke(Color.black, lineWidth: 2))
                .padding(.horizontal, 20)

                if let selected = viewModel.selectedGif {
                    expandedGifView(gif: selected)
                } else if !viewModel.gifs.isEmpty {
                    resultsGridView
                } else {
                    emptyStateView
                }
            }
        }
        .alert("GIPHY Download", isPresented: $viewModel.showDownloadAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(viewModel.downloadStatusMessage ?? "")
        }
    }

    private var resultsGridView: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(viewModel.gifs) { gif in
                    if let url = URL(string: gif.images.fixedWidthSmall.url) {
                        AnimatedGifView(url: url, contentMode: "cover")
                            .aspectRatio(1, contentMode: .fit)
                            .background(Color(red: 0.80, green: 0.83, blue: 0.86))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    viewModel.selectedGif = gif
                                }
                            }
                            .onAppear {
                                Task { await viewModel.loadMoreIfNeeded(currentItem: gif) }
                            }
                    }
                }
            }
            .padding(.horizontal, 14)

            Group {
                if viewModel.isFetchingMore {
                    ProgressView().tint(.black)
                } else if viewModel.hasMorePages {
                    Text("Scroll to Load More...")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color(white: 0.12))
                }
            }
            .padding(.vertical, 24)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var emptyStateView: some View {
        VStack {
            Spacer()
            if viewModel.isLoading {
                ProgressView("Loading GIFs...")
                    .tint(.white)
                    .foregroundStyle(.white)
            } else if let error = viewModel.errorMessage {
                Text(error)
                    .foregroundStyle(.red.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
            Spacer()
            Text("Scroll to Load More...")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Color(white: 0.12))
                .padding(.bottom, 24)
        }
    }

    private func expandedGifView(gif: GifObject) -> some View {
        VStack(alignment: .trailing, spacing: 12) {
            ZStack(alignment: .topTrailing) {
                if let originalUrl = URL(string: gif.images.original.url) {
                    AnimatedGifView(url: originalUrl, contentMode: "contain")
                        .aspectRatio(1, contentMode: .fit)
                        .background(Color(red: 0.80, green: 0.83, blue: 0.86))
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        viewModel.selectedGif = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Color(white: 0.12))
                        .padding(12)
                        .contentShape(Rectangle())
                }
            }

            Button {
                Task { await viewModel.downloadGif(gif) }
            } label: {
                ZStack {
                    Circle()
                        .fill(Color(red: 0.80, green: 0.83, blue: 0.86))
                        .frame(width: 38, height: 38)

                    if viewModel.isDownloading {
                        ProgressView()
                            .tint(Color(white: 0.15))
                            .scaleEffect(0.8)
                    } else {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 18, weight: .black))
                            .foregroundStyle(Color(white: 0.18))
                    }
                }
            }
            .disabled(viewModel.isDownloading)

            Spacer()
        }
        .padding(.horizontal, 16)
    }
}
