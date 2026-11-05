import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// "Save to Bexson": text, links, photos and PDFs go into Bexson's memory via /api/capture.
/// Files are uploaded to memory-files/<household>/<uid>/… first.
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let host = UIHostingController(rootView: ShareView(model: model) { [weak self] in self?.finish() })
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        Task { await model.save(items: items) }
    }

    private func finish() {
        extensionContext?.completeRequest(returningItems: nil)
    }
}

@Observable
@MainActor
final class ShareModel {
    enum State: Equatable {
        case saving
        case saved(String)
        case failed(String)
    }

    var state: State = .saving

    private struct Capture: Sendable {
        var kind: String
        var text: String?
        var url: String?
        var file: (data: Data, ext: String, contentType: String)?
    }

    func save(items: [NSExtensionItem]) async {
        let client = SupabaseProvider.client
        guard let session = try? await client.auth.session else {
            state = .failed("Open Bexson and sign in first.")
            return
        }
        let captures = await Self.captures(from: items)
        guard !captures.isEmpty else {
            state = .failed("Bexson can save text, links, photos and PDFs.")
            return
        }
        let api = BexsonAPI(baseURL: AppConfig.backendURL, accessToken: { try await client.auth.session.accessToken })
        do {
            let household = try await SupabaseProvider.householdID(client: client)
            var saved = 0
            var asked = 0
            for capture in captures.prefix(5) {
                var storagePath: String?
                if let file = capture.file {
                    let path = StoragePaths.memoryFile(household: household, user: session.user.id, ext: file.ext)
                    try await client.storage.from(StoragePaths.memoryBucket)
                        .upload(path, data: file.data, options: .init(contentType: file.contentType))
                    storagePath = path
                }
                let result = try await api.capture(.init(kind: capture.kind, text: capture.text, url: capture.url, storagePath: storagePath))
                if !result.refused { saved += 1 }
                asked += result.questions.count
            }
            if saved == 0 {
                state = .failed("Bexson couldn't save that.")
            } else if asked > 0 {
                state = .saved(asked == 1 ? "Saved. Bexson has a question in Chat." : "Saved. Bexson has \(asked) questions in Chat.")
            } else {
                state = .saved("Saved")
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Reads the shared items: images, PDFs, URLs, then plain text.
    private static func captures(from items: [NSExtensionItem]) async -> [Capture] {
        var result: [Capture] = []
        var note: String?
        for item in items {
            if let text = item.attributedContentText?.string, !text.isEmpty { note = text }
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier),
                   let data = await loadData(provider, type: .pdf), data.count <= 20 * 1024 * 1024 {
                    result.append(Capture(kind: "pdf", file: (data, "pdf", "application/pdf")))
                } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier),
                          let data = await loadData(provider, type: .image), let jpeg = jpeg(from: data) {
                    result.append(Capture(kind: "photo", file: (jpeg, "jpg", "image/jpeg")))
                } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                          let url = await loadURL(provider), url.scheme == "https" {
                    result.append(Capture(kind: "link", url: url.absoluteString))
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                          let text = await loadText(provider), !text.isEmpty {
                    result.append(Capture(kind: "text", text: String(text.prefix(20_000))))
                }
            }
        }
        // Attach the share sheet's note to files and links; on its own it's a text capture.
        if let note {
            if result.isEmpty {
                result.append(Capture(kind: "text", text: note))
            } else {
                for index in result.indices where result[index].kind != "text" && result[index].text == nil {
                    result[index].text = note
                }
            }
        }
        return result
    }

    private static func loadData(_ provider: NSItemProvider, type: UTType) async -> Data? {
        await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(for: type) { data, _ in continuation.resume(returning: data) }
        }
    }

    private static func loadURL(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
        }
    }

    private static func loadText(_ provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: String.self) { text, _ in continuation.resume(returning: text) }
        }
    }

    /// JPEG, at most 2048 px on the long side (backend limit 5 MB).
    private static func jpeg(from data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, 2048 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }.jpegData(compressionQuality: 0.82)
    }
}

/// A small quiet card: "Saving…" then "Saved", closing itself.
struct ShareView: View {
    let model: ShareModel
    let onDone: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea().onTapGesture(perform: onDone)
            VStack(spacing: 12) {
                switch model.state {
                case .saving:
                    ProgressView().tint(.bxMuted)
                    Text("Saving to Bexson…")
                case .saved(let message):
                    Image(systemName: "checkmark")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.bxOnAccent)
                        .frame(width: 36, height: 36)
                        .background(Color.bxAccent, in: Circle())
                    Text(message)
                case .failed(let message):
                    Text(message)
                        .foregroundStyle(Color.bxDueOverdue)
                    Button("Close", action: onDone)
                        .font(.geist(16, .medium, relativeTo: .body))
                        .foregroundStyle(Color.bxInk)
                        .frame(minWidth: 88, minHeight: 44)
                        .background(Color.bxDeep, in: Capsule())
                }
            }
            .font(.geist(17, relativeTo: .body))
            .foregroundStyle(Color.bxInk)
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: 300)
            .background(Color.bxSurface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 24, y: 12)
            .accessibilityElement(children: .combine)
        }
        .task(id: model.state) {
            if case .saved = model.state {
                try? await Task.sleep(for: .seconds(1.2))
                onDone()
            }
        }
    }
}
