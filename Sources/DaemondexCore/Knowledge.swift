import Foundation

/// A protected data type whose meaning Apple states somewhere. See services.json.
public struct Service: Codable, Equatable {
    public var key: String
    public var service: String
    public var title: String
    public var phrase: String
    public var source: String
}

public enum Services {
    private struct File: Codable { var services: [Service] }
    public static let all: [Service] = try! JSONDecoder().decode(File.self, from: Data(PackageResources.services_json)).services
    public static let byName = Dictionary(uniqueKeysWithValues: all.map { ($0.service, $0) })
}

/// The human part: one file per program in notes/. Every statement is a quote with its source.
public struct Note: Codable, Equatable {
    public struct Statement: Codable, Equatable {
        public enum Basis: String, Codable { case man, apple, system, observed, research, reported }
        /// The words of the source. scripts/check_notes.py looks them up there.
        public var quote: String
        /// The same in plain words, if the quote needs that. This part is the project's own reading.
        public var plain: String?
        public var basis: Basis
        public var source: String
        /// When the source was written, "2016-01", "2016" or "undated", and the macOS it is about. Required for `reported` and `research`.
        public var date: String?
        public var macOS: String?
        /// For lists: the plain words if there are any, else the quote.
        public var line: String { plain ?? "“\(quote)”" }
    }
    public var program: String
    public var statements: [Statement]
    public var unknown: [String]?
}

public enum Notes {
    /// notes/ next to the source tree, or share/daemondex/notes next to an installed binary.
    public static let directory: String? = {
        guard var dir = Foundation.Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent() else { return nil }
        for _ in 0..<6 {
            for candidate in ["share/daemondex/notes", "notes"] {
                let path = dir.appendingPathComponent(candidate).path
                if FileManager.default.fileExists(atPath: path + "/mediaanalysisd.json") { return path }
            }
            dir.deleteLastPathComponent()
        }
        return nil
    }()

    public static func note(for name: String) -> Note? {
        guard let directory, !name.contains("/"), let data = FileManager.default.contents(atPath: "\(directory)/\(name).json") else { return nil }
        return try? JSONDecoder().decode(Note.self, from: data)
    }
}

/// How old a source is, in words.
public enum Age {
    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    /// "2016-01" is "January 2016"; anything else is returned as it is.
    public static func text(_ date: String) -> String {
        let parts = date.split(separator: "-")
        guard parts.count == 2, let m = Int(parts[1]), (1...12).contains(m) else { return date }
        return "\(months[m - 1]) \(parts[0])"
    }
    /// "11 to 12" is old on macOS 27, "26 to 27" is not.
    public static func isOld(_ about: String, now: Int) -> Bool {
        guard let last = about.components(separatedBy: " to ").last?.split(separator: ".").first.flatMap({ Int($0) }) else { return false }
        return last < now
    }
}
