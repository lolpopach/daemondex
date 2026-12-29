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

/// The human part: one file per program in notes/. Every statement names its source.
public struct Note: Codable, Equatable {
    public struct Statement: Codable, Equatable {
        public enum Basis: String, Codable { case man, apple, system, observed, research, reported }
        public var text: String
        public var basis: Basis
        public var source: String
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
