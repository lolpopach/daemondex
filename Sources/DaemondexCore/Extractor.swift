import Foundation

/// Reads the local system. Everything it returns comes from files on the sealed system volume.
public enum Extractor {
    public static let jobDirectories: [(path: String, domain: Job.Domain)] = [
        ("/System/Library/LaunchDaemons", .daemon), ("/System/Library/LaunchAgents", .agent), ("/System/Library/LaunchAngels", .angel),
        ("/System/Cryptexes/App/System/Library/LaunchDaemons", .daemon), ("/System/Cryptexes/App/System/Library/LaunchAgents", .agent),
    ]
    static let bundleRoots = ["/System/Library", "/System/Applications", "/System/iOSSupport", "/System/Cryptexes/App", "/System/Cryptexes/OS", "/usr/libexec"]
    static let tccd = "/System/Library/PrivateFrameworks/TCC.framework/Support/tccd"

    public struct Failure: Error, CustomStringConvertible { public var description: String }

    public static func build() throws -> Build {
        let path = "/System/Library/CoreServices/SystemVersion.plist"
        guard let d = NSDictionary(contentsOfFile: path), let v = d["ProductVersion"] as? String, let b = d["ProductBuildVersion"] as? String
        else { throw Failure(description: "cannot read \(path)") }
        #if arch(arm64)
        return Build(version: v, build: b, architecture: "arm64e")
        #else
        return Build(version: v, build: b, architecture: "x86_64")
        #endif
    }

    /// The kTCCService… names compiled into this build's tccd.
    public static func tccdServices() throws -> [String] {
        guard let data = FileManager.default.contents(atPath: tccd) else { throw Failure(description: "cannot read \(tccd)") }
        var found = Set<String>()
        let needle = Data("kTCCService".utf8)
        var at = data.startIndex
        while let r = data.range(of: needle, in: at..<data.endIndex) {
            let name = data[r.lowerBound...].prefix { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }
            if name.count > needle.count { found.insert(String(decoding: name, as: UTF8.self)) }
            at = r.lowerBound + name.count
        }
        return found.sorted()
    }

    /// Every launchd job file: (canonical file path, job domain, parsed plist).
    static func jobFiles() throws -> [(file: String, domain: Job.Domain, plist: [String: Any])] {
        var seen = Set<String>()
        var out: [(String, Job.Domain, [String: Any])] = []
        for (dir, domain) in jobDirectories {
            // A cryptex directory may not exist; the main two must.
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else {
                if dir.hasPrefix("/System/Library/LaunchDaemons") || dir.hasPrefix("/System/Library/LaunchAgents") { throw Failure(description: "cannot read \(dir)") }
                continue
            }
            for name in names.sorted() where name.hasSuffix(".plist") {
                let file = Sealed.canonical(dir + "/" + name)
                guard seen.insert(file).inserted else { continue } // Safari's job files are linked from two places
                guard Sealed.allows(file), Sealed.isOnSealedVolume(file) else { throw Failure(description: "\(file) is not on the sealed system volume") }
                guard let data = FileManager.default.contents(atPath: file),
                      let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
                else { throw Failure(description: "cannot parse \(file)") }
                out.append((file, domain, plist))
            }
        }
        return out
    }

    /// Jobs by the canonical path of the program they start.
    public static func launchdJobs() throws -> [String: [Job]] {
        var jobs: [String: [Job]] = [:]
        for (file, domain, plist) in try jobFiles() {
            // com.apple.jetsamproperties.Mac.plist holds memory limits, not a job.
            guard let program = LaunchdJob.program(in: plist) else { continue }
            jobs[Sealed.canonical(program), default: []].append(LaunchdJob.parse(plist, file: file, domain: domain))
        }
        return jobs.mapValues { $0.sorted { $0.file < $1.file } }
    }

    public static func launchdProgram(at path: String, jobs: [Job], services: Set<String>) -> Program {
        program(path: path, name: (path as NSString).lastPathComponent, kind: .launchd, jobs: jobs, bundle: nil, services: services)
    }

    /// Programs that launchd starts from Apple's own job files.
    public static func launchdPrograms(services: Set<String>) throws -> [Program] {
        let jobs = try launchdJobs()
        return parallel(jobs.keys.sorted()) { launchdProgram(at: $0, jobs: jobs[$0]!, services: services) }
    }

    /// XPC services and app extensions inside Apple's frameworks and apps.
    public static func bundlePrograms(services: Set<String>, excluding launchd: Set<String> = []) -> [Program] {
        var bundles = Set<String>()
        for root in bundleRoots {
            let base = (Sealed.isCryptex(root + "/") ? Sealed.cryptexReal + root.dropFirst(Sealed.cryptexPublic.count) : root)
            for path in bundleDirectories(under: base) { bundles.insert(Sealed.canonical(path)) }
        }
        return parallel(bundles.filter(Sealed.allows).sorted()) { path in bundleProgram(at: path, services: services) }
            .compactMap { $0 }.filter { !launchd.contains($0.path) }
    }

    /// fts, because FileManager's enumerator takes about 14 seconds on these trees and this takes about 3.
    private static func bundleDirectories(under root: String) -> [String] {
        var out: [String] = []
        let start = strdup(root)
        defer { free(start) }
        var argv = [start, nil]
        guard let walk = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR | FTS_NOSTAT, nil) else { return [] }
        defer { fts_close(walk) }
        while let entry = fts_read(walk) {
            guard Int32(entry.pointee.fts_info) == FTS_D else { continue }
            let path = String(cString: entry.pointee.fts_path)
            if Sealed.firmlinks.contains(path) { fts_set(walk, entry, FTS_SKIP) }
            else if path.hasSuffix(".xpc") || path.hasSuffix(".appex") { out.append(path) }
        }
        return out
    }

    /// The program for an XPC service or extension, given its bundle or any path inside it. nil when it is neither.
    public static func bundleProgram(containing path: String, services: Set<String>) -> Program? {
        var p = Sealed.canonical(path)
        while p.count > 1 {
            if p.hasSuffix(".xpc") || p.hasSuffix(".appex") { return Sealed.allows(p) ? bundleProgram(at: p, services: services) : nil }
            p = (p as NSString).deletingLastPathComponent
        }
        return nil
    }

    static func bundleProgram(at path: String, services: Set<String>) -> Program? {
        let info = ["Contents/Info.plist", "Info.plist"].lazy.compactMap { NSDictionary(contentsOfFile: path + "/" + $0) as? [String: Any] }.first
        guard let info, let executable = info["CFBundleExecutable"] as? String else { return nil }
        let file = ["Contents/MacOS/", ""].map { path + "/" + $0 + executable }.first(where: FileManager.default.fileExists) ?? path + "/Contents/MacOS/" + executable
        let identifier = info["CFBundleIdentifier"] as? String
        let isExtension = path.hasSuffix(".appex")
        let extensionPoint = (info["NSExtension"] as? [String: Any])?["NSExtensionPointIdentifier"] as? String
            ?? (info["EXAppExtensionAttributes"] as? [String: Any])?["EXExtensionPointIdentifier"] as? String
        return program(path: Sealed.canonical(file), name: executable, kind: isExtension ? .extension : .xpc, jobs: [],
                       bundle: Bundle(identifier: identifier, serviceType: (info["XPCService"] as? [String: Any])?["ServiceType"] as? String, extensionPoint: extensionPoint),
                       services: services)
    }

    /// Undocumented, and named after a prompt. A service that is also listed here is not called "without asking you".
    static let promptEntitlements = ["com.apple.private.tcc.allow-prompting", "com.apple.private.tcc.allow-or-regional-prompt", "com.apple.private.tcc.allow-or-regional-prompt.overridable"]

    static func program(path: String, name: String, kind: Program.Kind, jobs: [Job], bundle: Bundle?, services: Set<String>) -> Program {
        let allowed = Sealed.allows(path)
        let signature = allowed ? Signature(path: path) : nil
        let raw = signature?.entitlements ?? [:]
        var access = Set<Access>(), unknown = Set<String>()
        for (key, how) in [("com.apple.private.tcc.allow", Access.How.allow), ("com.apple.private.tcc.allow.overridable", .overridable)] {
            for service in raw[key].map(JSONValue.init(plist:))?.strings ?? [] {
                if services.contains(service) { access.insert(Access(service: service, how: how)) } else { unknown.insert(service) }
            }
        }
        // Listed under both keys: the plain one already allows it.
        access = access.filter { $0.how == .allow || !access.contains(Access(service: $0.service, how: .allow)) }
        let prompts = promptEntitlements.flatMap { raw[$0].map(JSONValue.init(plist:))?.strings ?? [] }.map { $0.lowercased() }
        access = Set(access.map { prompts.contains($0.service.lowercased()) || prompts.contains("ktccserviceall") ? Access(service: $0.service, how: .prompt) : $0 })
        return Program(id: name.lowercased(), name: name, path: path, kind: kind, cryptex: Sealed.isCryptex(path),
                       state: signature?.state ?? .unsealed, signingIdentifier: signature?.identifier, bundle: bundle,
                       manPage: ManPages.page(for: name, anyCase: kind == .launchd), access: access.sorted { $0.service < $1.service },
                       unrecognisedAccess: unknown.sorted(), jobs: jobs, entitlements: raw.mapValues(JSONValue.init(plist:)))
    }

    public static func dataset() throws -> Dataset {
        let services = try tccdServices()
        let launchd = try launchdPrograms(services: Set(services))
        let bundled = bundlePrograms(services: Set(services), excluding: Set(launchd.map(\.path)))
        let programs = assignIDs(launchd + bundled)
        if let bad = programs.first(where: { ($0.state != .unsealed && !Sealed.allows($0.path)) || $0.jobs.contains { !Sealed.allows($0.file) } }) {
            throw Failure(description: "\(bad.path) is not on the sealed system volume")
        }
        return Dataset(macOS: try build(), tccdServices: services, programs: programs)
    }

    /// Ids are the lower-case name. When several programs share a name, the only launchd program among them keeps it, or else the
    /// only one outside /System/iOSSupport. Every other gets "--" and the framework, app or folder it lives in, then a number.
    public static func assignIDs(_ programs: [Program]) -> [Program] {
        func slug(_ s: String) -> String {
            s.lowercased().replacingOccurrences(of: #"[^a-z0-9._+-]+"#, with: "-", options: .regularExpression)
        }
        func home(_ p: Program) -> String {
            if p.path.hasPrefix("/System/iOSSupport/") { return "iossupport" }
            let folders = p.path.split(separator: "/").dropLast().map(String.init)
            let containers = [".framework", ".app", ".bundle", ".plugin"]
            let folder = folders.last { f in containers.contains(where: f.hasSuffix) } ?? folders.last ?? ""
            return slug((folder as NSString).deletingPathExtension)
        }
        var out: [Program] = []
        for (base, unsorted) in Dictionary(grouping: programs, by: { slug($0.name) }) {
            let group = unsorted.sorted { $0.path < $1.path }
            let launchd = group.filter { $0.kind == .launchd }, native = group.filter { !$0.path.hasPrefix("/System/iOSSupport/") }
            let keeper = group.count == 1 ? group[0].path : launchd.count == 1 ? launchd[0].path : launchd.isEmpty && native.count == 1 ? native[0].path : nil
            var used: Set<String> = [base]
            for var p in group {
                if p.path == keeper { p.id = base } else {
                    let stem = base + "--" + home(p)
                    p.id = stem
                    var n = 2
                    while !used.insert(p.id).inserted { p.id = "\(stem)-\(n)"; n += 1 }
                }
                out.append(p)
            }
        }
        return out.sorted { $0.id < $1.id }
    }

    static func parallel<T, R>(_ items: [T], _ work: @escaping (T) -> R) -> [R] {
        var results = [R?](repeating: nil, count: items.count)
        results.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let slots = buffer
            DispatchQueue.concurrentPerform(iterations: items.count) { slots[$0] = work(items[$0]) }
        }
        return results.map { $0! }
    }
}
