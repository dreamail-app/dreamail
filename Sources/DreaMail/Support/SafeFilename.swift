import Foundation

/// File names that come from a message (its sender) and are saved on disk:
/// attachment downloads (`DownloadFolder`) and decrypted encrypted-mail attachments.
enum SafeFilename {
    /// APFS and HFS+ limit for one path component, in UTF-8 bytes.
    static let maxBytes = 255
    static let fallback = "attachment"

    /// A name that cannot leave the folder the user chose or mislead them:
    /// no path separators (`/`, `\`, `:` become `_`), no control,
    /// formatting, bidirectional or invisible characters (an RTL override
    /// that shows `exe.pdf` for `fdp.exe`; Hangul fillers or blanks that push
    /// `.command` out of sight after `invoice.pdf`), runs of spaces as one,
    /// no leading dots (hidden files, `..`), at most `maxBytes` of
    /// UTF-8 with the extension kept. Empty becomes `attachment`.
    static func make(_ raw: String?) -> String {
        var cleaned = String.UnicodeScalarView()
        for scalar in (raw ?? "").precomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .unassigned:
                continue
            default:
                break
            }
            if scalar.properties.isDefaultIgnorableCodePoint || invisible.contains(scalar.value) { continue }
            if scalar == "/" || scalar == "\\" || scalar == ":" {
                cleaned.append("_")
            } else if scalar.properties.isWhitespace {
                if cleaned.last != " " { cleaned.append(" ") }
            } else {
                cleaned.append(scalar)
            }
        }
        var name = String(cleaned).trimmingCharacters(in: .whitespaces)
        while name.hasPrefix(".") { name.removeFirst() }
        while let last = name.last, last == "." || last == " " { name.removeLast() }
        name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return fallback }
        return truncated(name)
    }

    /// Blank-looking letters that are not default-ignorable everywhere:
    /// Hangul fillers, the halfwidth Hangul filler, the blank Braille pattern.
    private static let invisible: Set<UInt32> = [0x115F, 0x1160, 0x3164, 0xFFA0, 0x2800]

    /// Name and extension, `.tar.gz`, `.tar.bz2` and `.tar.xz` kept whole
    /// as Chrome does (`archive (1).tar.gz`).
    static func split(_ name: String) -> (stem: String, ext: String) {
        for compound in ["tar.gz", "tar.bz2", "tar.xz"]
        where name.lowercased().hasSuffix("." + compound) && name.count > compound.count + 1 {
            return (String(name.dropLast(compound.count + 1)), String(name.suffix(compound.count)))
        }
        let ns = name as NSString
        return ns.pathExtension.isEmpty ? (name, "") : (ns.deletingPathExtension, ns.pathExtension)
    }

    /// Cut to `maxBytes`, keeping a short extension.
    private static func truncated(_ name: String) -> String {
        guard name.utf8.count > maxBytes else { return name }
        let ext = split(name).ext
        let keep = ext.isEmpty || ext.utf8.count > 16 ? "" : "." + ext
        var stem = keep.isEmpty ? name : String(name.dropLast(keep.count))
        while stem.utf8.count + keep.utf8.count > maxBytes { stem.removeLast() }
        let out = stem.trimmingCharacters(in: .whitespaces) + keep
        return out.isEmpty || out == keep ? fallback : out
    }
}
