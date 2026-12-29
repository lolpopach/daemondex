import Foundation

/// Turns one launchd job file into facts. Pure: takes the parsed plist, touches nothing.
/// Key meanings follow launchd.plist(5). Keys that page does not document are shown as they are written.
public enum LaunchdJob {
    public static func program(in plist: [String: Any]) -> String? {
        plist["Program"] as? String ?? (plist["ProgramArguments"] as? [Any])?.first as? String ?? plist["BundleProgram"] as? String
    }

    public static func parse(_ plist: [String: Any], file: String, domain: Job.Domain) -> Job {
        let users = expand(plist["UserName"])
        let sessions = expand(plist["LimitLoadToSessionType"]).flatMap { v, when in list(v).map { annotate($0, when) } }
        return Job(
            label: plist["Label"] as? String ?? "", file: file, domain: domain,
            arguments: Array(list(plist["ProgramArguments"]).dropFirst()),
            user: users.compactMap { v, when in (v as? String).map { annotate($0, when) } }.first,
            sessions: sessions.sorted(),
            processType: plist["ProcessType"] as? String ?? plist["POSIXSpawnType"] as? String,
            disabled: disabled(plist["Disabled"]),
            limits: limits(plist),
            machServices: machServices(plist).map(\.name).sorted(),
            starts: starts(plist))
    }

    // MARK: Conditional values

    /// Apple's job files can wrap any value as {#IfFeatureFlagEnabled: flag, #Then: a, #Else: b}. Returns each branch with its condition.
    static func expand(_ value: Any?) -> [(value: Any, when: String?)] {
        guard let value else { return [] }
        guard let d = value as? [String: Any], let key = d.keys.sorted().first(where: { $0.hasPrefix("#If") }) else { return [(value, nil)] }
        let name = String(describing: d[key]!)
        let (yes, no): (String, String)
        switch key {
        case "#IfFeatureFlagEnabled": (yes, no) = ("feature flag \(name) is on", "feature flag \(name) is off")
        case "#IfFeatureFlagDisabled": (yes, no) = ("feature flag \(name) is off", "feature flag \(name) is on")
        default: (yes, no) = ("\(key.dropFirst()) \(name)", "not \(key.dropFirst()) \(name)")
        }
        func branch(_ v: Any?, _ condition: String) -> [(value: Any, when: String?)] {
            expand(v).map { ($0.value, $0.when.map { "\(condition) and \($0)" } ?? condition) }
        }
        return branch(d["#Then"], yes) + branch(d["#Else"], no)
    }

    private static func annotate(_ s: String, _ when: String?) -> String { when.map { "\(s) (if \($0))" } ?? s }

    /// The entries of a dictionary whose value, or whose entries, may be conditional.
    private static func entries(_ value: Any?) -> [(key: String, value: Any, when: String?)] {
        expand(value).flatMap { v, outer -> [(key: String, value: Any, when: String?)] in
            guard let d = v as? [String: Any] else { return [] }
            return d.keys.sorted().flatMap { k in
                expand(d[k]).map { (k, $0.value, [outer, $0.when].compactMap { $0 }.joined(separator: " and ").nonEmpty) }
            }
        }
    }

    private static func list(_ v: Any?) -> [String] {
        if let s = v as? String { return [s] }
        return (v as? [Any])?.map { String(describing: $0) } ?? []
    }

    private static func isTrue(_ v: Any?) -> Bool { (v as? NSNumber)?.boolValue ?? false }

    // MARK: Limits

    private static func disabled(_ v: Any?) -> String? {
        let on = expand(v).filter { isTrue($0.value) }
        guard let first = on.first else { return nil }
        return first.when.map { "if \($0)" } ?? "yes"
    }

    private static func limits(_ p: [String: Any]) -> [String] {
        ["LimitLoadToHardware", "LimitLoadFromHardware", "LimitLoadToDeveloperMode", "LimitLoadToVariant", "_LimitLoadToVariant",
         "_LimitLoadFromVariant", "_LimitLoadToBootMode", "_LimitLoadFromBootMode", "_ManagedBy"].compactMap { key in
            guard let v = p[key] else { return nil }
            return "\(key): \(plain(v))"
        }
    }

    private static func plain(_ v: Any) -> String {
        if let d = v as? [String: Any] { return d.keys.sorted().map { "\($0) = \(plain(d[$0]!))" }.joined(separator: ", ") }
        if let a = v as? [Any] { return a.map(plain).joined(separator: ", ") }
        if let n = v as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
        return String(describing: v)
    }

    // MARK: What starts it

    private static func machServices(_ p: [String: Any]) -> [(name: String, launches: Bool, when: String?)] {
        entries(p["MachServices"]).compactMap { name, v, when in
            if let n = v as? NSNumber, !n.boolValue { return nil }
            return (name, !isTrue((v as? [String: Any])?["_ExperimentalNonLaunching"]), when)
        }
    }

    static func starts(_ p: [String: Any]) -> [Start] {
        var out: [Start] = []
        func add(_ kind: Start.Kind, _ key: String, _ detail: String, _ when: String? = nil) {
            out.append(Start(kind: kind, key: key, detail: detail, when: when))
        }

        for (v, when) in expand(p["KeepAlive"]) {
            if isTrue(v) { add(.kept, "KeepAlive", "launchd keeps it running all the time.", when) }
            for (key, value, w) in entries(v) { for d in keepAlive(key, value) { add(.conditional, "KeepAlive", d, [when, w].compactMap { $0 }.joined(separator: " and ").nonEmpty) } }
        }
        if let v = p["OnDemand"] as? NSNumber, !v.boolValue { add(.kept, "OnDemand", "launchd keeps it running all the time.") }
        for (v, when) in expand(p["RunAtLoad"]) where isTrue(v) {
            add(.load, "RunAtLoad", "Started once as soon as launchd loads the job.", when)
        }

        for (v, when) in expand(p["StartInterval"]) { if let n = v as? NSNumber { add(.schedule, "StartInterval", "Every \(duration(n.intValue)).", when) } }
        for (v, when) in expand(p["StartCalendarInterval"]) {
            for d in (v as? [[String: Any]]) ?? (v as? [String: Any]).map({ [$0] }) ?? [] { add(.schedule, "StartCalendarInterval", calendar(d), when) }
        }

        for (stream, value, when) in entries(p["LaunchEvents"]) {
            let named = entries(value)
            if named.isEmpty { add(.event, "LaunchEvents", "An event from \(stream).", when) }
            for (name, descriptor, w) in named {
                let both = [when, w].compactMap { $0 }.joined(separator: " and ").nonEmpty
                let d = descriptor as? [String: Any] ?? [:]
                if stream == "com.apple.xpc.activity" || stream == "com.apple.bg.system.task" {
                    add(.schedule, "LaunchEvents", activity(name, d), both)
                } else {
                    add(.event, "LaunchEvents", event(stream, name, d), both)
                }
            }
        }

        for (v, when) in expand(p["WatchPaths"]) { for path in list(v) { add(.event, "WatchPaths", "\(path) changes.", when) } }
        for (v, when) in expand(p["QueueDirectories"]) { for path in list(v) { add(.event, "QueueDirectories", "\(path) is not empty.", when) } }
        if isTrue(p["StartOnMount"]) { add(.event, "StartOnMount", "A file system is mounted.") }

        for (name, value, when) in entries(p["Sockets"]) {
            for d in (value as? [[String: Any]]) ?? [value as? [String: Any] ?? [:]] { add(.message, "Sockets", socket(name, d), when) }
        }
        let services = machServices(p).filter(\.launches)
        if !services.isEmpty {
            let conditions = Set(services.map(\.when))
            add(.message, "MachServices", services.count == 1 ? "Another program contacts its Mach service."
                : "Another program contacts one of its \(services.count) Mach services.", conditions.count == 1 ? conditions.first! : nil)
        }
        return out
    }

    private static func keepAlive(_ key: String, _ value: Any) -> [String] {
        let on = isTrue(value)
        switch key {
        case "PathState": return entries(value).map { "Kept running while \($0.key) \(isTrue($0.value) ? "exists" : "does not exist")." }
        case "OtherJobEnabled": return entries(value).map { "Kept running while the job \($0.key) is \(isTrue($0.value) ? "" : "not ")loaded." }
        case "Crashed": return [on ? "Restarted if it crashes." : "Restarted unless it crashed."]
        case "SuccessfulExit": return [on ? "Restarted each time it exits successfully." : "Restarted if it exits with an error."]
        default: return ["KeepAlive condition \(key) = \(plain(value))."]
        }
    }

    private static func activity(_ name: String, _ d: [String: Any]) -> String {
        let interval = (d["Interval"] as? NSNumber ?? (d["RepeatingTask"] as? [String: Any])?["Interval"] as? NSNumber)?.intValue
        var text = "\(name): "
        if let interval, interval > 0 { text += "about every \(duration(interval))" }
        else if d["NonRepeatingTask"] != nil { text += "one-off task" }
        else { text += "scheduled background activity, no interval in the job file" }
        var only: [String] = []
        if isTrue(d["RequiresExternalPower"]) { only.append("on external power") }
        if isTrue(d["RequiresUserInactivity"]) { only.append("while nobody is using the Mac") }
        return text + (only.isEmpty ? "." : ", only " + only.joined(separator: " and ") + ".")
    }

    private static func event(_ stream: String, _ name: String, _ d: [String: Any]) -> String {
        switch stream {
        case "com.apple.notifyd.matching": return "The notification \(d["Notification"] as? String ?? name) is posted."
        case "com.apple.distnoted.matching", "com.apple.distnoted.matching.trusted":
            return "The distributed notification \(d["Name"] as? String ?? name) is posted."
        case "com.apple.iokit.matching":
            if let c = d["IOProviderClass"] as? String { return "A matching \(c) device or driver appears." }
        case "com.apple.fsevents.matching":
            let paths = list(d["Path"])
            if !paths.isEmpty { return "Something changes in \(paths.joined(separator: " or "))." }
        default: break
        }
        return "The event \(name) from \(stream)."
    }

    private static func socket(_ name: String, _ d: [String: Any]) -> String {
        if let path = d["SockPathName"] as? String { return "Something connects to the socket \(path)." }
        if let service = d["SockServiceName"].map(plain) {
            return "A network connection arrives on port \(service)\((d["SockNodeName"] as? String).map { " (\($0))" } ?? "")."
        }
        if let env = d["SecureSocketWithKey"] as? String { return "Something connects to the private socket named in \(env)." }
        return "Something connects to its socket \(name)."
    }

    static func duration(_ s: Int) -> String {
        for (unit, name) in [(604800, "week"), (86400, "day"), (3600, "hour"), (60, "minute")] where s >= unit && s % unit == 0 {
            return s == unit ? name : "\(s / unit) \(name)s"
        }
        if s > 7200 { return String(format: "%.1f hours", Double(s) / 3600) }
        return s == 1 ? "second" : "\(s) seconds"
    }

    static func calendar(_ d: [String: Any]) -> String {
        func n(_ k: String) -> Int? { (d[k] as? NSNumber)?.intValue }
        let days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
        var parts: [String] = []
        switch (n("Hour"), n("Minute")) {
        case let (h?, m): parts.append(m == nil ? "every minute from \(String(format: "%02d", h)):00 to \(String(format: "%02d", h)):59" : String(format: "at %02d:%02d", h, m!))
        case let (nil, m?): parts.append("at \(m) minutes past every hour")
        case (nil, nil): parts.append("every minute")
        }
        // launchd.plist(5): with both Day and Weekday, either one matching starts the job.
        let on = [n("Weekday").flatMap { days.indices.contains($0) ? "on \(days[$0])s" : nil }, n("Day").map { "on day \($0) of the month" }]
        if on.contains(where: { $0 != nil }) { parts.append(on.compactMap { $0 }.joined(separator: " or ")) }
        if let m = n("Month") { parts.append("in month \(m)") }
        let s = parts.joined(separator: " ")
        return s.prefix(1).uppercased() + s.dropFirst() + "."
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
