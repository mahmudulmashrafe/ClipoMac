import Foundation

enum ClipKind: String, Codable {
    case text, image, file

    var symbol: String {
        switch self {
        case .text: return "text.alignleft"
        case .image: return "photo"
        case .file: return "doc"
        }
    }

    var label: String {
        switch self {
        case .text: return "Text"
        case .image: return "Image"
        case .file: return "File"
        }
    }
}

enum ClipFilter: String, CaseIterable, Identifiable {
    case all, text, images, files, pinned
    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All"
        case .text: return "Text"
        case .images: return "Images"
        case .files: return "Files"
        case .pinned: return "Pinned"
        }
    }

    func matches(_ item: ClipItem) -> Bool {
        switch self {
        case .all: return true
        case .text: return item.kind == .text
        case .images: return item.kind == .image
        case .files: return item.kind == .file
        case .pinned: return item.pinned
        }
    }
}

struct ClipItem: Codable, Identifiable, Equatable {
    let id: UUID
    var kind: ClipKind
    var text: String?          // text content, or file paths separated by newlines
    var imageFile: String?     // name of the encrypted image blob in the vault folder
    var imageWidth: Double?
    var imageHeight: Double?
    var created: Date
    var lastUsed: Date
    var pinned: Bool
    var sourceApp: String?
    var sourceBundleID: String?
    var hash: String           // used to de-duplicate repeated copies

    var previewTitle: String {
        switch kind {
        case .image:
            return "Image  \(Int(imageWidth ?? 0)) × \(Int(imageHeight ?? 0))"
        case .file:
            let names = filePaths.map { URL(fileURLWithPath: $0).lastPathComponent }
            if names.count == 1 { return names[0] }
            return "\(names.count) files: " + names.prefix(3).joined(separator: ", ")
        case .text:
            let head = (text ?? "").prefix(300)
            return head
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: "  ")
        }
    }

    var filePaths: [String] {
        (text ?? "").split(separator: "\n").map(String.init)
    }

    /// Short description shown in the footer for the selected clip.
    var stats: String {
        switch kind {
        case .text:
            let t = text ?? ""
            let words = t.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
            let lines = t.split(whereSeparator: \.isNewline).count
            return "\(t.count) characters · \(words) words" + (lines > 1 ? " · \(lines) lines" : "")
        case .image:
            return "\(Int(imageWidth ?? 0)) × \(Int(imageHeight ?? 0)) px"
        case .file:
            let n = filePaths.count
            return n == 1 ? (filePaths.first ?? "") : "\(n) files"
        }
    }
}
