import AppKit
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

struct ClipboardImage: Codable, Equatable {
    enum Format: String, Codable, CaseIterable {
        case png, jpeg, tiff

        var type: UTType {
            switch self {
            case .png: .png
            case .jpeg: .jpeg
            case .tiff: .tiff
            }
        }

        var pasteboardType: NSPasteboard.PasteboardType {
            .init(type.identifier)
        }
    }

    let format: Format
    let width: Int
    let height: Int
    let byteCount: Int

    init?(data: Data) {
        guard !data.isEmpty, data.count <= AppConstants.Clipboard.maxImageBytes,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) == 1,
              let type = CGImageSourceGetType(source),
              let format = Format.allCases.first(where: { $0.type.identifier == type as String }),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 40_000_000 / height,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { return nil }
        self.format = format
        self.width = width
        self.height = height
        byteCount = data.count
    }

    static func checksum(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func copiedFileData(at url: URL) -> Data? {
        // Finderで選択されたローカル画像だけを読み、任意ファイルやネットワークは参照しない。
        guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost",
              let type = UTType(filenameExtension: url.pathExtension),
              Format.allCases.contains(where: { type.conforms(to: $0.type) }),
              let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, (1 ... AppConstants.Clipboard.maxImageBytes).contains(size),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              ClipboardImage(data: data) != nil else { return nil }
        return data
    }

    static func thumbnail(at url: URL, maxPixels: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// 複数のサムネイルはメインスレッドの外で1枚ずつ読み込む。
actor ClipboardThumbnailLoader {
    static let shared = ClipboardThumbnailLoader()

    func load(_ url: URL, maxPixels: Int = 160) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        return ClipboardImage.thumbnail(at: url, maxPixels: maxPixels)
    }
}

enum ClipboardImageError: LocalizedError {
    case unreadable
    case cannotCopy

    var errorDescription: String? {
        switch self {
        case .unreadable: L10n.tr("history.image.unreadable")
        case .cannotCopy: L10n.tr("history.image.cannotCopy")
        }
    }
}
