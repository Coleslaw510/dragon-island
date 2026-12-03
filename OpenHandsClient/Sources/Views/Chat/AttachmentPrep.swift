import UIKit
import UniformTypeIdentifiers

struct AttachmentReadError: Error {
    let message: String
}

/// Turns picked photos and files into upload-ready payloads. Photos are
/// downscaled and re-encoded so a large camera image stays small. Documents
/// are passed through untouched up to the 10 MB limit.
enum AttachmentPrep {
    static let maxFileBytes = 10 * 1024 * 1024

    static func photo(_ data: Data, index: Int) -> PendingAttachment? {
        guard let image = UIImage(data: data) else { return nil }
        let scaled = scale(image, maxEdge: 1400)
        guard var jpeg = scaled.jpegData(compressionQuality: 0.7) else { return nil }
        if jpeg.count > 2_000_000, let smaller = scaled.jpegData(compressionQuality: 0.45) {
            jpeg = smaller
        }
        return PendingAttachment(
            id: UUID(),
            name: index == 0 ? "Photo.jpg" : "Photo-\(index + 1).jpg",
            mime: "image/jpeg",
            data: jpeg,
            isImage: true
        )
    }

    static func file(at url: URL) -> Result<PendingAttachment, AttachmentReadError> {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            return .failure(AttachmentReadError(message: "Couldn't read \(url.lastPathComponent)."))
        }
        let name = MessagePayload.safeName(url.lastPathComponent)

        if isImage(url), let photo = photo(data, index: 0) {
            return .success(PendingAttachment(
                id: photo.id,
                name: name,
                mime: "image/jpeg",
                data: photo.data,
                isImage: true
            ))
        }
        guard data.count <= maxFileBytes else {
            return .failure(AttachmentReadError(
                message: "\(name) is larger than 10 MB."
            ))
        }
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
            ?? "application/octet-stream"
        return .success(PendingAttachment(
            id: UUID(),
            name: name,
            mime: mime,
            data: data,
            isImage: false
        ))
    }

    private static func isImage(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
    }

    private static func scale(_ image: UIImage, maxEdge: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxEdge, longest > 0 else { return image }
        let ratio = maxEdge / longest
        let target = CGSize(width: size.width * ratio, height: size.height * ratio)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
