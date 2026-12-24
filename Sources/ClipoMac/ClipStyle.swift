import SwiftUI

/// What a clip looks like it contains, used to pick its icon and label.
enum ClipStyle {
    case text, link, email, color(Color), number, code, file, image

    var label: String {
        switch self {
        case .text: return "Text"
        case .link: return "Link"
        case .email: return "Email"
        case .color: return "Color"
        case .number: return "Number"
        case .code: return "Code"
        case .file: return "File"
        case .image: return "Image"
        }
    }

    var symbol: String {
        switch self {
        case .text: return "textformat"
        case .link: return "link"
        case .email: return "envelope.fill"
        case .color: return "paintpalette.fill"
        case .number: return "number"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .file: return "doc.fill"
        case .image: return "photo.fill"
        }
    }

    var colors: [Color] {
        switch self {
        case .text: return [Color(red: 0.55, green: 0.36, blue: 0.96), Color(red: 0.36, green: 0.30, blue: 0.90)]
        case .link: return [Color(red: 0.20, green: 0.60, blue: 1.00), Color(red: 0.10, green: 0.40, blue: 0.95)]
        case .email: return [Color(red: 0.10, green: 0.78, blue: 0.70), Color(red: 0.05, green: 0.58, blue: 0.62)]
        case .color(let c): return [c, c]
        case .number: return [Color(red: 1.00, green: 0.62, blue: 0.20), Color(red: 0.95, green: 0.42, blue: 0.15)]
        case .code: return [Color(red: 0.30, green: 0.32, blue: 0.38), Color(red: 0.14, green: 0.15, blue: 0.19)]
        case .file: return [Color(red: 0.98, green: 0.72, blue: 0.20), Color(red: 0.94, green: 0.55, blue: 0.10)]
        case .image: return [Color(red: 1.00, green: 0.38, blue: 0.55), Color(red: 0.90, green: 0.22, blue: 0.45)]
        }
    }
}

extension ClipItem {
    var style: ClipStyle {
        switch kind {
        case .image: return .image
        case .file: return .file
        case .text: break
        }
        let t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let singleLine = !t.contains("\n")

        if singleLine, let color = Self.parseHexColor(t) { return .color(color) }
        if singleLine, !t.contains(" "),
           t.hasPrefix("http://") || t.hasPrefix("https://") || t.hasPrefix("www.") { return .link }
        if singleLine, t.range(of: #"^[^\s@]+@[^\s@]+\.[A-Za-z]{2,}$"#, options: .regularExpression) != nil {
            return .email
        }
        if singleLine, t.count < 40,
           t.range(of: #"^[+\-]?[\d\s.,]+%?$"#, options: .regularExpression) != nil,
           t.contains(where: \.isNumber) { return .number }
        if Self.looksLikeCode(t) { return .code }
        return .text
    }

    private static func parseHexColor(_ s: String) -> Color? {
        guard s.range(of: #"^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$"#, options: .regularExpression) != nil else {
            return nil
        }
        var hex = String(s.dropFirst())
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard let v = UInt32(hex, radix: 16) else { return nil }
        return Color(red: Double((v >> 16) & 0xFF) / 255,
                     green: Double((v >> 8) & 0xFF) / 255,
                     blue: Double(v & 0xFF) / 255)
    }

    private static func looksLikeCode(_ s: String) -> Bool {
        let markers = ["{", "}", "};", "=>", "->", "();", "func ", "def ", "import ", "const ", "let ",
                       "var ", "class ", "return ", "</", "/>", "#include", "SELECT ", "print("]
        let hits = markers.filter { s.contains($0) }.count
        let lines = s.split(whereSeparator: \.isNewline)
        let indented = lines.filter { $0.hasPrefix("  ") || $0.hasPrefix("\t") }.count
        return hits >= 2 || (hits >= 1 && indented >= 1) || (lines.count > 2 && indented * 2 >= lines.count)
    }
}

/// The colored icon at the start of each row.
struct ClipBadge: View {
    let style: ClipStyle

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(LinearGradient(colors: style.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
            switch style {
            case .color:
                RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.9), lineWidth: 1.5)
                    .frame(width: 10, height: 10)
            case .text:
                Text("Aa")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            default:
                Image(systemName: style.symbol)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 24, height: 24)
        .shadow(color: style.colors.last!.opacity(0.35), radius: 3, y: 1)
    }
}
