import SwiftUI
import UIKit
import ImageIO

// Collection artwork never passes authenticated URLs to the public ArtworkLoader.
// Only the account-scoped server store supplies bytes, and only visible views load.
enum ServerCollectionKind: String {
    case album, playlist
    var symbol: String { self == .playlist ? "music.note.list" : "opticaldisc" }
    var title: String { self == .playlist ? "歌单" : "专辑" }
}

struct ServerCollectionInfo {
    let service: String
    let kind: ServerCollectionKind
    let id: String
    let title: String
    let artist: String?
    let songCount: Int?
    let accountScope: String
    let artworkVersion: String?

    var artworkKey: String {
        // Length prefixes avoid collisions when server IDs contain punctuation.
        [service, kind.rawValue, id, artworkVersion ?? ""]
            .map { "\($0.utf8.count):\($0)" }.joined()
    }
    var accessibilityID: String { "serverCollection.\(service).\(kind.rawValue).\(id)" }
    var metadata: String? {
        var parts: [String] = []
        if let artist = artist?.trimmingCharacters(in: .whitespacesAndNewlines), !artist.isEmpty {
            parts.append(artist)
        }
        if let songCount, songCount >= 0 { parts.append("\(songCount) 首") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    func activeScope(_ scope: String?) -> String? { scope == accountScope ? scope : nil }
}

@MainActor struct ServerCollectionRow: View {
    let collection: ServerCollectionInfo
    let scope: String?
    var diagnosticLoad: (@MainActor (Int) async throws -> ServerArtworkResult)? = nil
    var diagnosticService: ServerArtworkDiagnostic.Service? = nil
    // Keep the Data-only loader last for existing Emby/fixture trailing closures.
    let load: @MainActor (Int) async throws -> Data?

    var body: some View {
        HStack(spacing: 12) {
            ServerArtworkView(key: collection.artworkKey, scope: collection.activeScope(scope),
                              symbol: collection.kind.symbol, pixels: 180, size: 60,
                              accessibilityID: collection.accessibilityID + ".artwork",
                              diagnosticLoad: diagnosticLoad, diagnosticService: diagnosticService, load: load)
            VStack(alignment: .leading, spacing: 4) {
                Text(collection.title).foregroundStyle(.primary).lineLimit(2)
                if let metadata = collection.metadata {
                    Text(metadata).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .frame(minHeight: 68)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
    }
}

@MainActor struct ServerCollectionHeader: View {
    let collection: ServerCollectionInfo
    let scope: String?
    var diagnosticLoad: (@MainActor (Int) async throws -> ServerArtworkResult)? = nil
    var diagnosticService: ServerArtworkDiagnostic.Service? = nil
    // Keep the Data-only loader last for existing Emby/fixture trailing closures.
    let load: @MainActor (Int) async throws -> Data?

    var body: some View {
        VStack(spacing: 12) {
            ServerArtworkView(key: collection.artworkKey, scope: collection.activeScope(scope),
                              symbol: collection.kind.symbol, pixels: 630, size: 210, corner: 18,
                              showsStatus: true,
                              accessibilityID: collection.accessibilityID + ".header.artwork",
                              diagnosticLoad: diagnosticLoad, diagnosticService: diagnosticService, load: load)
            Text(collection.title).font(.title2.weight(.semibold)).foregroundStyle(.primary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(collection.accessibilityID + ".header.title")
                .accessibilityAddTraits(.isHeader)
            if let metadata = collection.metadata {
                Text(metadata).font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(collection.accessibilityID + ".header.metadata")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(collection.accessibilityID + ".header")
    }
}

@MainActor struct ServerCollectionTile: View {
    let collection: ServerCollectionInfo
    let scope: String?
    var diagnosticLoad: (@MainActor (Int) async throws -> ServerArtworkResult)? = nil
    var diagnosticService: ServerArtworkDiagnostic.Service? = nil
    let load: @MainActor (Int) async throws -> Data?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            GeometryReader { geometry in
                ServerArtworkView(key: collection.artworkKey, scope: collection.activeScope(scope),
                                  symbol: collection.kind.symbol, pixels: 320,
                                  size: geometry.size.width, corner: 12,
                                  accessibilityID: collection.accessibilityID + ".artwork",
                                  diagnosticLoad: diagnosticLoad, diagnosticService: diagnosticService, load: load)
            }
            .aspectRatio(1, contentMode: .fit)
            Text(collection.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                .lineLimit(2).frame(height: 38, alignment: .topLeading)
            if let metadata = collection.metadata {
                Text(metadata).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct ServerArtworkRequest: Hashable {
    let key: String
    let scope: String?
    let pixels: Int
    let retry: Int
}

private enum ServerArtworkPhase: Equatable {
    case idle, loading, loaded, missing, failed
    var message: String {
        switch self {
        case .idle, .failed: return "封面暂未载入"
        case .loading: return "正在载入封面…"
        case .loaded: return "已载入服务器封面"
        case .missing: return "服务器未提供封面"
        }
    }
}

@MainActor struct ServerArtworkView: View {
    let key: String
    let scope: String?
    let symbol: String
    let pixels: Int
    var size: CGFloat = 60
    var corner: CGFloat = 9
    var showsStatus = false
    var accessibilityID = "serverArtwork"
    var diagnosticLoad: (@MainActor (Int) async throws -> ServerArtworkResult)? = nil
    var diagnosticService: ServerArtworkDiagnostic.Service? = nil
    let load: @MainActor (Int) async throws -> Data?
    @StateObject private var state = ServerArtworkState()
    @State private var retry = 0
    @State private var showsDiagnostic = false

    private var request: ServerArtworkRequest {
        ServerArtworkRequest(key: key, scope: scope, pixels: min(max(pixels, 1), 700), retry: retry)
    }
    // Render guards clear stale artwork on the very first account/key change,
    // before SwiftUI starts the replacement task or invokes onChange.
    private var isCurrent: Bool { scope != nil && state.request == request }
    private var image: UIImage? { isCurrent ? state.image : nil }
    private var phase: ServerArtworkPhase { isCurrent ? state.phase : .idle }
    private var diagnostic: ServerArtworkDiagnostic? { isCurrent ? state.diagnostic : nil }
    // The binding also refuses stale presentation before onChange can run.
    private var diagnosticPresentation: Binding<Bool> {
        Binding(get: { showsDiagnostic && diagnostic != nil },
                set: { showsDiagnostic = $0 })
    }

    var body: some View {
        VStack(spacing: 6) {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
                .frame(width: size, height: size)
                .overlay {
                    // Only the square owns layout/accessibility geometry. A
                    // landscape scaled-to-fill image may draw outside its frame,
                    // so keep the decorative overlay out of the accessibility tree.
                    GeometryReader { geometry in
                        ZStack {
                            Image(systemName: symbol)
                                .font(.system(size: size * 0.38, weight: .regular))
                                .foregroundStyle(.secondary)
                            if let image {
                                ServerArtworkImage(image: image)
                                    .frame(width: geometry.size.width, height: geometry.size.height)
                                    .clipped()
                            }
                            if phase == .loading {
                                ProgressView().controlSize(.small).padding(6)
                                    .background(.regularMaterial, in: Circle())
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                                    .padding(5)
                            }
                        }
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                    }
                    .accessibilityHidden(true)
                }
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel(symbol == "music.note.list" ? "歌单封面" : "专辑封面")
                .accessibilityValue(phase.message)
                .accessibilityIdentifier(accessibilityID)
            if showsStatus && phase != .loaded {
                Text(phase.message).font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier(accessibilityID + ".status")
                if phase == .failed && scope != nil {
                    Button { retry += 1 } label: {
                        Label("重试封面", systemImage: "arrow.clockwise")
                            .font(.caption).frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier(accessibilityID + ".retry")
                }
                if diagnostic != nil {
                    Button { showsDiagnostic = true } label: {
                        Label("封面诊断", systemImage: "info.circle")
                            .font(.caption).frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier(accessibilityID + ".diagnostic")
                }
            }
        }
        .frame(width: size)
        .contextMenu {
            if diagnostic != nil {
                Button { showsDiagnostic = true } label: { Label("封面诊断", systemImage: "info.circle") }
            }
            if phase == .failed && scope != nil {
                Button { retry += 1 } label: { Label("重新载入封面", systemImage: "arrow.clockwise") }
            }
        }
        .sheet(isPresented: diagnosticPresentation) {
            if let diagnostic {
                ServerArtworkDiagnosticView(diagnostic: diagnostic,
                                            accessibilityID: accessibilityID + ".diagnostic")
            }
        }
        .task(id: request) {
            guard !Task.isCancelled else { return }
            state.start(request, diagnosticLoad: diagnosticLoad,
                        diagnosticService: diagnosticService, load: load)
        }
        .onChange(of: request) { value in
            showsDiagnostic = false
            state.invalidate(unless: value)
        }
        .onDisappear { showsDiagnostic = false; state.cancel() }
    }
}

/// A non-intrinsic UIKit container bounds both the rendered image and its
/// accessibility extent. SwiftUI scaledToFill can report the uncropped image
/// bounds to accessibility even when its visual drawing is clipped.
@MainActor private struct ServerArtworkImage: UIViewRepresentable {
    let image: UIImage
    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.clipsToBounds = true
        container.isAccessibilityElement = false
        let imageView = UIImageView()
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.isAccessibilityElement = false
        container.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: container.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        return container
    }
    func updateUIView(_ uiView: UIView, context: Context) {
        (uiView.subviews.first as? UIImageView)?.image = image
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }
}

@MainActor private final class ServerArtworkState: ObservableObject {
    @Published private(set) var request: ServerArtworkRequest?
    @Published private(set) var image: UIImage?
    @Published private(set) var phase: ServerArtworkPhase = .idle
    @Published private(set) var diagnostic: ServerArtworkDiagnostic?
    private var generation = UUID()
    private var worker: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?

    func invalidate(unless next: ServerArtworkRequest) {
        if request != next { cancel() }
    }
    func cancel() {
        generation = UUID()
        worker?.cancel(); watchdog?.cancel()
        worker = nil; watchdog = nil
        image = nil; diagnostic = nil; request = nil; phase = .idle
    }
    func start(_ next: ServerArtworkRequest,
               diagnosticLoad: (@MainActor (Int) async throws -> ServerArtworkResult)? = nil,
               diagnosticService: ServerArtworkDiagnostic.Service? = nil,
               load: @escaping @MainActor (Int) async throws -> Data?) {
        if request == next, phase == .loaded || phase == .missing || worker != nil { return }
        cancel()
        request = next
        guard let scope = next.scope, !scope.isEmpty else { return }
        let ticket = generation
        phase = .loading
        worker = Task { @MainActor [weak self] in
            do {
                try Task.checkCancellation()
                let data: Data?
                let diagnostic: ServerArtworkDiagnostic?
                // Select exactly one loader; the Data-only adapter must not
                // cause a second authenticated request when diagnostics exist.
                if let diagnosticLoad {
                    let result = try await diagnosticLoad(next.pixels)
                    data = result.data; diagnostic = result.diagnostic
                } else {
                    data = try await load(next.pixels); diagnostic = nil
                }
                try Task.checkCancellation()
                guard let self, self.generation == ticket, self.request == next else { return }
                self.diagnostic = diagnostic
                if let data {
                    if let image = Self.thumbnail(data, pixels: next.pixels) {
                        self.image = image; self.phase = .loaded
                    } else {
                        // Preserve observed HTTP/API/format fields; this is a
                        // separate UI decoding failure, not a server diagnosis.
                        var failure = diagnostic ?? Self.uiDiagnostic(service: diagnosticService,
                                                                       pixels: next.pixels,
                                                                       stage: .thumbnail, issue: .thumbnail)
                        failure?.stage = .thumbnail; failure?.issue = .thumbnail
                        self.diagnostic = failure; self.phase = .failed
                    }
                } else { self.phase = .missing }
            } catch is CancellationError {
                guard let self, self.generation == ticket, self.request == next else { return }
                self.cancel()
                return
            } catch let failure as ServerArtworkDiagnosticFailure {
                guard let self, !Task.isCancelled, self.generation == ticket, self.request == next else { return }
                self.diagnostic = failure.diagnostic
                self.phase = failure.diagnostic.issue == .notFound ? .missing : .failed
            } catch {
                guard let self, !Task.isCancelled, self.generation == ticket, self.request == next else { return }
                // Never display or retain unknown Error/localizedDescription.
                self.diagnostic = Self.uiDiagnostic(service: diagnosticService, pixels: next.pixels,
                                                    stage: .request, issue: .unknown)
                self.phase = .failed
            }
            guard let self, self.generation == ticket, self.request == next else { return }
            self.watchdog?.cancel(); self.watchdog = nil; self.worker = nil
        }
        // A single bounded attempt, not a retry loop. Invalidate first so even
        // a non-cooperative late completion cannot replace the failed placeholder.
        watchdog = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds: 20_000_000_000) }
            catch { return }
            guard let self, !Task.isCancelled, self.generation == ticket, self.request == next else { return }
            self.generation = UUID()
            self.worker?.cancel(); self.worker = nil; self.watchdog = nil
            self.image = nil; self.phase = .failed
            // A UI deadline has no observed HTTP or Subsonic code. Never
            // recycle a previous result or label it as a missing server cover.
            self.diagnostic = Self.uiDiagnostic(service: diagnosticService, pixels: next.pixels,
                                                stage: .uiDeadline, issue: .uiDeadline)
        }
    }
    private static func uiDiagnostic(service: ServerArtworkDiagnostic.Service?, pixels: Int,
                                     stage: ServerArtworkDiagnostic.Stage,
                                     issue: ServerArtworkDiagnostic.Issue) -> ServerArtworkDiagnostic? {
        guard let service else { return nil } // Data-only Emby views have no Subsonic diagnostic.
        var diagnostic = ServerArtworkDiagnostic(service: service, pixels: pixels)
        diagnostic.origin = .ui; diagnostic.stage = stage; diagnostic.issue = issue
        return diagnostic
    }
    private static func thumbnail(_ data: Data, pixels: Int) -> UIImage? {
        guard data.count <= 4_000_000,
              let source = CGImageSourceCreateWithData(data as CFData,
                                                       [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0, width <= 16_384, height <= 16_384,
              width * height <= 80_000_000,
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: min(max(pixels, 1), 700),
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
