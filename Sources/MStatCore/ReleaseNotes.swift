import Foundation

/// Release notes as shown in the "What's new" window: headings, bullets and paragraphs
/// from the Markdown body of a GitHub release.
public enum ReleaseNotes {
    public enum Block: Equatable, Sendable {
        case heading(String)
        case bullet(String)
        case paragraph(String)
    }

    /// Shown once after the installed version changed to a newer one (not on first install).
    public static func shouldShow(current: String, seen: String?) -> Bool {
        guard let seen else { return false }
        return UpdateVerifier.isNewer(current, than: seen)
    }

    /// "feat(ui): add x" → "Add x": developer prefixes read better without.
    public static func cleanLine(_ text: String) -> String {
        var s = text
        if let range = s.range(of: #"^(feat|fix|perf|docs|chore|refactor|style|test|ci)(\([^)]*\))?!?:\s*"#,
                               options: .regularExpression) {
            s.removeSubrange(range)
        }
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    public static func parse(_ markdown: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: " "))) }
            paragraph = []
        }
        for raw in markdown.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flush()
            } else if line.hasPrefix("#") {
                flush()
                blocks.append(.heading(line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                flush()
                blocks.append(.bullet(cleanLine(String(line.dropFirst(2)))))
            } else {
                paragraph.append(line)
            }
        }
        flush()
        return blocks
    }
}
