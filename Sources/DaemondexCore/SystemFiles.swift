import Foundation
import Security

/// Which files may enter the dataset: only those on the sealed system volume, or in a cryptex, the sealed image Apple
/// updates separately for Safari and WebKit. Writable places that look like /System or /usr are firmlinks and are refused.
public enum Sealed {
    static let cryptexReal = "/System/Volumes/Preboot/Cryptexes/"
    static let cryptexPublic = "/System/Cryptexes/"
    static let roots = ["/System/", "/usr/", "/bin/", "/sbin/"]

    /// Paths under the roots that macOS keeps on the writable data volume, from /usr/share/firmlinks.
    public static let firmlinks: [String] = ((try? String(contentsOfFile: "/usr/share/firmlinks", encoding: .utf8)) ?? "")
        .split(separator: "\n").compactMap { $0.split(separator: "\t").first.map(String.init) } + ["/usr/local"]

    /// The real path with cryptex files under their public name, /System/Cryptexes/…
    public static func canonical(_ path: String) -> String {
        guard let real = realpath(path, nil) else { return path }
        defer { free(real) }
        let s = String(cString: real)
        return s.hasPrefix(cryptexReal) ? cryptexPublic + s.dropFirst(cryptexReal.count) : s
    }

    public static func isCryptex(_ canonical: String) -> Bool { canonical.hasPrefix(cryptexPublic) }

    /// Decides by path alone, so the committed dataset can be checked on any machine.
    public static func allows(_ canonical: String) -> Bool {
        roots.contains(where: canonical.hasPrefix) && !canonical.hasPrefix("/System/Volumes/") && !canonical.contains("/../")
            && !firmlinks.contains { canonical == $0 || canonical.hasPrefix($0 + "/") }
    }

    /// Decides by asking the kernel which volume holds the file.
    public static func isOnSealedVolume(_ canonical: String) -> Bool {
        if isCryptex(canonical) { return true }
        var fs = statfs()
        guard statfs(canonical, &fs) == 0 else { return false }
        return Int32(bitPattern: fs.f_flags) & MNT_ROOTFS != 0 && Int32(bitPattern: fs.f_flags) & MNT_RDONLY != 0
    }
}

struct Signature {
    var state: Program.State
    var identifier: String?
    var entitlements: [String: Any] = [:]

    init(path: String) {
        guard FileManager.default.fileExists(atPath: path) else { state = .missing; return }
        guard FileManager.default.isReadableFile(atPath: path) else { state = .unreadable; return }
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let d = info as? [String: Any] else { state = .unreadable; return }
        identifier = d[kSecCodeInfoIdentifier as String] as? String
        entitlements = d[kSecCodeInfoEntitlementsDict as String] as? [String: Any] ?? [:]
        state = identifier == nil ? .unsigned : .read
    }
}

public enum ManPages {
    /// Only /usr/share/man on the system volume; `man -w` would also find Homebrew's pages.
    public static func path(for name: String) -> (path: String, section: String)? {
        for section in ["8", "1", "7", "5"] {
            for suffix in ["", ".gz"] {
                let p = "/usr/share/man/man\(section)/\(name).\(section)\(suffix)"
                if FileManager.default.fileExists(atPath: p) { return (p, section) }
            }
        }
        return nil
    }

    static func page(for name: String) -> ManPage? {
        guard let (path, section) = path(for: name) else { return nil }
        let source = path.hasSuffix(".gz") ? "" : (try? String(decoding: Data(contentsOf: URL(fileURLWithPath: path)), as: UTF8.self)) ?? ""
        return ManPage(section: section, line: oneLine(source))
    }

    /// The description in a page's NAME section, from mdoc's .Nd or man's "name \- text". nil when the page has none.
    static func oneLine(_ source: String) -> String? {
        let lines = source.components(separatedBy: .newlines)
        var text: String?
        if let nd = lines.first(where: { $0.hasPrefix(".Nd ") }) {
            text = String(nd.dropFirst(4))
        } else if let i = lines.firstIndex(where: { $0.hasPrefix(".SH") && $0.uppercased().contains("NAME") }) {
            let body = lines[(i + 1)...].prefix { !$0.hasPrefix(".SH") }.filter { !$0.hasPrefix(".") }.joined(separator: " ")
            text = body.range(of: #" \\?-+ "#, options: .regularExpression).map { String(body[$0.upperBound...]) }
        }
        guard var t = text else { return nil }
        for (a, b) in [("\\-", "-"), ("\\&", ""), ("\\fB", ""), ("\\fI", ""), ("\\fR", ""), ("\\fP", ""), ("\"", ""), ("\\(aq", "'"), ("\\(em", "-")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        t = t.replacingOccurrences(of: #"^(Nm|Tn|Xr)\s+"#, with: "", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " \t-."))
        // A quotation, not a copy: one short line or nothing.
        return t.isEmpty || t.count > 140 || t.contains("\\") ? nil : t
    }
}
