import Foundation

/// One macOS build. Written as stable, sorted JSON so two builds can be compared with `diff`.
public struct Dataset: Codable {
    public var schema = 1
    public var macOS: Build
    /// Every kTCCService… name found in this build's tccd. Anything else in an entitlement is reported as unrecognised.
    public var tccdServices: [String]
    public var programs: [Program]
}

public struct Build: Codable, Equatable {
    public var version: String
    public var build: String
    /// The code-signature slice the entitlements were read from.
    public var architecture: String
}

public struct Program: Codable, Equatable {
    public enum Kind: String, Codable { case launchd, xpc, `extension` }
    /// `missing` and `unreadable` are facts about the build, never skipped silently.
    /// `unsealed`: the job file names a program on the writable data volume (for example /usr/libexec/cups), so it was not opened.
    public enum State: String, Codable { case read, missing, unreadable, unsigned, unsealed }

    /// Lower-case, unique in the dataset, used in URLs.
    public var id: String
    public var name: String
    public var path: String
    public var kind: Kind
    /// True when the file is in a cryptex, the separately updated sealed image that carries Safari and WebKit.
    public var cryptex: Bool
    public var state: State
    public var signingIdentifier: String?
    public var bundle: Bundle?
    public var manPage: ManPage?
    public var access: [Access]
    /// Values of the TCC allow entitlements that this build's tccd has no such name for.
    public var unrecognisedAccess: [String]
    public var jobs: [Job]
    public var entitlements: [String: JSONValue]
}

public struct Bundle: Codable, Equatable {
    public var identifier: String?
    /// XPCService → ServiceType
    public var serviceType: String?
    /// NSExtensionPointIdentifier or EXExtensionPointIdentifier
    public var extensionPoint: String?
}

public struct ManPage: Codable, Equatable {
    public var section: String
    /// The page's own one-line description (its NAME line), quoted.
    public var line: String?
}

public struct Access: Codable, Equatable, Hashable {
    /// `allow` = com.apple.private.tcc.allow, `overridable` = com.apple.private.tcc.allow.overridable
    public enum How: String, Codable { case allow, overridable }
    public var service: String
    public var how: How
    public init(service: String, how: How) { self.service = service; self.how = how }
}

public struct Job: Codable, Equatable {
    public enum Domain: String, Codable { case daemon, agent, angel }
    public var label: String
    public var file: String
    public var domain: Domain
    /// Arguments after the program itself.
    public var arguments: [String]
    /// UserName as declared. launchd ignores it for agents.
    public var user: String?
    public var sessions: [String]
    public var processType: String?
    /// Present when the job file itself says Disabled, with the condition if it has one.
    public var disabled: String?
    public var limits: [String]
    public var machServices: [String]
    public var starts: [Start]
}

/// One declared reason for launchd to start the job.
public struct Start: Codable, Equatable {
    public enum Kind: String, Codable, CaseIterable { case kept, conditional, load, schedule, event, message }
    public var kind: Kind
    /// The launchd.plist key this comes from.
    public var key: String
    public var detail: String
    /// The feature flag or variant this entry depends on.
    public var when: String?
}

extension Program {
    /// The group the program is filed under: the first kind, in this order, that any of its jobs declares unconditionally,
    /// or else conditionally. nil when nothing in the job file starts it.
    public var mainStart: Start.Kind? {
        let kinds = Set(jobs.flatMap(\.starts).map(\.kind))
        return Start.Kind.allCases.first(where: kinds.contains)
    }
}

extension Dataset {
    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try e.encode(self) + Data("\n".utf8)
    }
}
