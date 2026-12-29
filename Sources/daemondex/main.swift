import DaemondexCore
import Foundation

let version = "0.1.0"
let help = """
daemondex \(version)
The background programs macOS ships: what each does, what starts it, and what it may access without asking you.

usage:
  daemondex <name | pid>       explain one program, and whether it is running now
  daemondex access             the kinds of protected data and abilities, and how many programs may use each
  daemondex access <kind>      which programs may use it (for example: photos, contacts, microphone)
  daemondex man <name>         open Apple's manual page for it, if there is one
  daemondex extract            write every fact about this macOS build as JSON to standard output
  daemondex diff <old> <new>   compare two files written by extract

options:
  --json                       machine-readable output, documented in docs/json.md
  --all                        with access: also XPC services and app extensions (takes longer)
  --help, --version

Reads the system in place. Uses no network, changes nothing, needs no password.
exit codes: 0 found, 1 not found or cannot read, 2 wrong usage
"""

struct Exit: Error { var code: Int32; var message: String }

let arguments = Array(CommandLine.arguments.dropFirst())
let flags = Set(arguments.filter { $0.hasPrefix("-") })
let words = arguments.filter { !$0.hasPrefix("-") && !$0.isEmpty }
let noNotes = "The notes were not found next to this program, so explanations are missing here. Facts are still read from the system.\n"
let json = flags.contains("--json")
let bold = isatty(STDOUT_FILENO) != 0 && (ProcessInfo.processInfo.environment["NO_COLOR"] ?? "").isEmpty && ProcessInfo.processInfo.environment["TERM"] != "dumb"

func strong(_ s: String) -> String { bold ? "\u{1B}[1m\(s)\u{1B}[0m" : s }
func faint(_ s: String) -> String { bold ? "\u{1B}[2m\(s)\u{1B}[0m" : s }
/// Pipes such as `| head` may close early; that is not an error worth a crash.
func say(_ s: String = "") { FileHandle.standardOutput.write(Data((s + "\n").utf8)) }
func warn(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }

func sayJSON<T: Encodable>(_ value: T) throws {
    let e = JSONEncoder()
    e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    say(String(decoding: try e.encode(value), as: UTF8.self))
}

let width: Int = {
    var w = winsize()
    return ioctl(STDOUT_FILENO, TIOCGWINSZ, &w) == 0 && w.ws_col >= 40 ? min(Int(w.ws_col), 100) : 90
}()

func wrap(_ text: String, indent: String) -> String {
    let hanging = text.hasPrefix("- ") ? indent + "  " : indent
    var lines: [String] = [], line = ""
    for word in text.split(separator: " ") {
        if !line.isEmpty, indent.count + line.count + 1 + word.count > width { lines.append(line); line = "" }
        line += (line.isEmpty ? "" : " ") + word
    }
    return (lines + [line]).enumerated().map { ($0 == 0 ? indent : hanging) + $1 }.joined(separator: "\n")
}

/// An address or file, then its age: "https://…, January 2016, about macOS 10.11, an older version".
func readable(_ source: String, _ date: String?, _ about: String?) -> String {
    var s = source.hasPrefix("man:") ? "manual page \(source.dropFirst(4))" : source.hasPrefix("cmd:") ? "seen with: \(source.dropFirst(4))" : source
    if let date { s += ", " + Age.text(date) }
    if let about { s += ", about macOS \(about)" + (Age.isOld(about, now: ProcessInfo.processInfo.operatingSystemVersion.majorVersion) ? ", an older version" : "") }
    return s
}

/// What the user typed, without control characters that could steer their terminal.
func clean(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })) }

// MARK: Explain

struct Explanation: Encodable {
    var schema = 1
    var macOS: Build
    var program: Program?
    var note: Note?
    var running: [RunningProcess]
}

func find(_ query: String, _ services: Set<String>) throws -> (Program, [RunningProcess])? {
    let processes = Processes.running()
    func instances(_ path: String) -> [RunningProcess] { processes.filter { $0.path == path || Sealed.canonical($0.path) == path } }
    let jobs = try Extractor.launchdJobs()

    if let pid = Int32(query), pid != 0 {
        guard let raw = Processes.path(of: pid) ?? processes.first(where: { $0.pid == pid })?.path else { throw Exit(code: 1, message: "No process has the id \(pid).") }
        let path = Sealed.canonical(raw)
        let own = processes.filter { $0.pid == pid }
        if let j = jobs[path] { return (Extractor.launchdProgram(at: path, jobs: j, services: services), own) }
        if let p = Extractor.bundleProgram(containing: path, services: services) { return (p, own) }
        guard Sealed.allows(path) else { throw Exit(code: 1, message: "Process \(pid) is \(path)\nThat file is not part of macOS as Apple ships it, so daemondex knows nothing about it.") }
        return (Extractor.launchdProgram(at: path, jobs: [], services: services), own)
    }

    let q = query.lowercased()
    let paths = jobs.keys.sorted()
    let matches = paths.filter { ($0 as NSString).lastPathComponent.lowercased() == q || $0.lowercased() == q || jobs[$0]!.contains { $0.label.lowercased() == q } }
    if matches.count > 1 { warn("\(matches.count) programs are called \(clean(query)). Showing the first. All of them:\n" + matches.map { "  " + $0 }.joined(separator: "\n") + "\n") }
    if let path = matches.first { return (Extractor.launchdProgram(at: path, jobs: jobs[path]!, services: services), instances(path)) }

    if let raw = processes.map(\.path).first(where: { ($0 as NSString).lastPathComponent.lowercased() == q }) {
        let path = Sealed.canonical(raw)
        if let p = Extractor.bundleProgram(containing: path, services: services) { return (p, instances(p.path)) }
        if Sealed.allows(path) { return (Extractor.launchdProgram(at: path, jobs: [], services: services), instances(path)) }
    }
    if isatty(STDERR_FILENO) != 0 { warn(faint("Not a launchd program. Looking through XPC services and app extensions…")) }
    let bundled = Extractor.bundlePrograms(services: services).first { p in
        p.name.lowercased() == q || p.bundle?.identifier?.lowercased() == q
    }
    if let p = bundled { return (p, instances(p.path)) }

    if q == "0" { return nil }
    let near = paths.map { ($0 as NSString).lastPathComponent }.filter { let n = $0.lowercased(); return q.count > 2 && (n.contains(q) || (n.count > 4 && q.contains(n)) || n.hasPrefix(q.prefix(max(4, q.count - 3)))) }
    if Notes.note(for: q) == nil {
        throw Exit(code: 1, message: "macOS ships no background program called \(clean(query))." + (near.isEmpty ? "" : "\nClose: " + Set(near).sorted().prefix(8).joined(separator: ", ")))
    }
    return nil
}

func say(statements: [Note.Statement]) {
    for s in statements {
        if let plain = s.plain {
            say(wrap(plain, indent: "  "))
            say(faint("    In plain words (our reading). The source says:"))
        }
        say(wrap(s.basis == .system ? s.quote : "“\(s.quote)”", indent: s.plain == nil ? "  " : "    "))
        say(faint(wrap(readable(s.source, s.date, s.macOS), indent: "    ")))
    }
}

func explain(_ query: String) throws {
    let services = Set(try Extractor.tccdServices())
    guard let (p, running) = try find(query, services) else {
        // Only a note exists: kernel_task has no file to read.
        let note = Notes.note(for: query == "0" ? "kernel_task" : query.lowercased())!
        if json { try sayJSON(Explanation(macOS: Extractor.build(), program: nil, note: note, running: [])) } else { say(strong(note.program)); say(statements: note.statements) }
        return
    }
    let note = Notes.note(for: p.name)
    if json { return try sayJSON(Explanation(macOS: Extractor.build(), program: p, note: note, running: running)) }

    say(strong(p.name))
    say(faint(p.path))

    say("\n" + strong("What it does"))
    if let told = note?.statements.filter({ $0.basis != .reported }), !told.isEmpty { say(statements: told) }
    else if let line = p.manPage?.line { say("  Apple's manual page says: “\(line)”." + (Notes.directory == nil ? "" : " No fuller sourced note yet.")) }
    else { say(Notes.directory == nil ? "  Not shown: the notes that come with daemondex were not found." : "  Unknown. Nobody has written a sourced note for it yet.") }
    if let reported = note?.statements.filter({ $0.basis == .reported }), !reported.isEmpty {
        say("\n" + strong("Reported by people, not verified"))
        say(statements: reported)
    }
    if let unknown = note?.unknown, !unknown.isEmpty {
        say("\n" + strong("Not known"))
        for u in unknown { say(wrap(u, indent: "  ")) }
    }

    if p.kind == .launchd {
        for job in p.jobs {
            say("\n" + strong("What starts it") + faint("  \(job.domain == .agent ? "launch agent" : job.domain == .angel ? "launch angel" : "launch daemon") \(job.label)"))
            if !job.arguments.isEmpty { say(wrap("Runs with: " + job.arguments.joined(separator: " "), indent: "  ")) }
            if let d = job.disabled { say("  Turned off in its job file\(d == "yes" ? "" : " \(d)").") }
            if job.starts.isEmpty { say("  Its job file names no start condition.") }
            for s in job.starts.prefix(8) { say(wrap("- " + s.detail + (s.when.map { " (Only if \($0).)" } ?? ""), indent: "  ")) }
            if job.starts.count > 8 { say(faint("  and \(job.starts.count - 8) more: --json shows all")) }
        }
        if p.jobs.isEmpty { say("\n" + strong("What starts it") + "\n  No job file names it.") }
    } else {
        say("\n" + strong("What starts it"))
        say(wrap(p.kind == .xpc ? "It is an XPC service: launchd starts it when the app or framework it belongs to connects to it."
                 : "It is an app extension\(p.bundle?.extensionPoint.map { " for \($0)" } ?? ""): the system starts it when something uses that kind of extension.", indent: "  "))
    }

    say("\n" + strong("What it may access without asking you"))
    let known = p.access.compactMap { a in Services.byName[a.service].map { ($0, a.how) } }
    let raw = p.access.filter { Services.byName[$0.service] == nil }.map(\.service)
    switch p.state {
    case .missing: say("  The job file names a program that is not on this Mac.")
    case .unreadable: say("  Unknown: only root can read this file.")
    case .unsealed: say("  Not read: the file is on the writable volume, not part of the sealed system.")
    case .unsigned: say("  Nothing of its own: it is a script with no code signature.")
    case .read:
        if known.isEmpty && raw.isEmpty { say("  Nothing listed. It can still reach data through other programs or other permissions.") }
        for s in Services.all { if let (_, how) = known.first(where: { $0.0.service == s.service }) {
            say(wrap("- \(s.title): \(s.phrase)" + (how == .overridable ? " (macOS can override this)" : how == .prompt ? " (macOS may ask you: it is also listed for a prompt)" : ""), indent: "  ")) } }
        if !raw.isEmpty { say(wrap("- With no public explanation: " + raw.joined(separator: ", "), indent: "  ")) }
        if !known.isEmpty { say(faint("  Pre-approved in its code signature. Permission, not proof that it does so.")) }
    }

    say("\n" + strong("Right now"))
    if running.isEmpty { say("  Not running.") }
    for r in running.prefix(5) {
        say("  Running as \(r.user == NSUserName() ? "you" : r.user), process \(r.pid), up \(r.elapsed), \(String(format: "%.1f", r.cpuPercent))% CPU, \(r.residentBytes / 1_048_576) MB resident memory")
    }
    if running.count > 5 { say("  and \(running.count - 5) more copies") }
    if let m = p.manPage { say("\nFull manual page: daemondex man \(p.name)" + faint("  (section \(m.section))")) }
}

// MARK: Access

struct AccessRow: Encodable { var key: String, service: String, title: String, allowed: Int, overridable: Int, prompt: Int }
struct AccessTable: Encodable { var schema = 1; var macOS: Build; var programs: Int; var kinds: [AccessRow] }
struct AccessList: Encodable {
    struct Item: Encodable { var name: String, path: String, kind: Program.Kind, how: Access.How }
    var schema = 1; var macOS: Build; var service: Service; var programsRead: Int; var programs: [Item]
}

func access(_ kind: String?) throws {
    let names = Set(try Extractor.tccdServices())
    if let kind, Services.all.first(where: { [$0.key, $0.service.lowercased(), $0.title.lowercased()].contains(kind.lowercased()) }) == nil {
        throw Exit(code: 2, message: "Unknown kind \(clean(kind)). One of: " + Services.all.map(\.key).joined(separator: ", "))
    }
    var programs = try Extractor.launchdPrograms(services: names)
    if flags.contains("--all") { programs += Extractor.bundlePrograms(services: names, excluding: Set(programs.map(\.path))) }
    let group = flags.contains("--all") ? "background programs, XPC services and extensions" : "background programs"

    guard let kind, let s = Services.all.first(where: { [$0.key, $0.service.lowercased(), $0.title.lowercased()].contains(kind.lowercased()) }) else {
        let rows = Services.all.map { s in
            AccessRow(key: s.key, service: s.service, title: s.title,
                      allowed: programs.filter { $0.access.contains(Access(service: s.service, how: .allow)) }.count,
                      overridable: programs.filter { $0.access.contains(Access(service: s.service, how: .overridable)) }.count,
                      prompt: programs.filter { $0.access.contains(Access(service: s.service, how: .prompt)) }.count)
        }.filter { $0.allowed + $0.overridable + $0.prompt > 0 }
        if json { return try sayJSON(AccessTable(macOS: Extractor.build(), programs: programs.count, kinds: rows)) }
        say("Of \(programs.count) \(group), how many are pre-approved for each kind of protected data or ability:\n")
        for r in rows.sorted(by: { ($0.allowed + $0.overridable, $1.key) > ($1.allowed + $1.overridable, $0.key) }) {
            say(String(format: "%5d  ", r.allowed + r.overridable) + r.key.padding(toLength: 17, withPad: " ", startingAt: 0) + r.title)
        }
        say("\nPermission, not proof of use. Includes approvals that macOS can override; the lists mark them.\nSee which programs: daemondex access <kind>")
        return
    }

    let listed = programs.compactMap { p in p.access.first { $0.service == s.service }.map { (p, $0.how) } }.sorted { $0.0.name.lowercased() < $1.0.name.lowercased() }
    let hits = listed.filter { $0.1 != .prompt }, asks = listed.filter { $0.1 == .prompt }
    if json {
        return try sayJSON(AccessList(macOS: Extractor.build(), service: s, programsRead: programs.count,
                                      programs: listed.map { .init(name: $0.0.name, path: $0.0.path, kind: $0.0.kind, how: $0.1) }))
    }
    say(strong(s.title) + ": \(hits.count) of \(programs.count) \(group) may use \(s.phrase) without asking you.")
    say(faint("Pre-approved in their code signatures. Permission, not proof of use.") + "\n")
    let column = min(34, (hits.map(\.0.name.count).max() ?? 0) + 2)
    for (p, how) in hits {
        let about = Notes.note(for: p.name)?.statements.first?.line ?? p.manPage?.line.map { "“\($0)”" } ?? ""
        let line = about.isEmpty && how == .allow ? p.name : p.name.padding(toLength: max(column, p.name.count + 2), withPad: " ", startingAt: 0) + (how == .overridable ? "[can be overridden] " : "") + about
        say(line.count > width && isatty(STDOUT_FILENO) != 0 ? line.prefix(width - 1) + "…" : line)
    }
    if !asks.isEmpty { say("\nNot counted, because a second entitlement speaks of a prompt, so macOS may ask you: " + asks.map(\.0.name).joined(separator: ", ")) }
    if s.key != "full-disk" {
        let full = programs.filter { p in p.access.contains { $0.service == "kTCCServiceSystemPolicyAllFiles" } }.count
        say("\nNot counted here: \(full) programs with Full Disk Access (daemondex access full-disk), and programs that reach\nthis data through another program or a different kind of permission.")
    }
}

// MARK: Run

func run() throws {
    let known: Set<String> = ["--json", "--all", "--help", "-h", "--version"]
    if let bad = flags.subtracting(known).sorted().first { throw Exit(code: 2, message: "Unknown option \(clean(bad)). Try: daemondex --help") }
    if flags.contains("--version") { return say(version) }
    if flags.contains("--help") || flags.contains("-h") || words == ["help"] { return say(help) }
    switch (words.first, words.count) {
    case (nil, _): warn(help); throw Exit(code: 2, message: "")
    case ("access", 1...2): if Notes.directory == nil { warn(noNotes) }; try access(words.dropFirst().first)
    case ("man", 2):
        guard let page = ManPages.pathIgnoringCase(for: words[1]) else { throw Exit(code: 1, message: "macOS has no manual page for \(clean(words[1])).") }
        execv("/usr/bin/man", [strdup("man"), strdup(page.path), nil])
        throw Exit(code: 1, message: "cannot run /usr/bin/man")
    case ("extract", 1): FileHandle.standardOutput.write(try Extractor.dataset().encoded())
    case ("diff", 3):
        let sets = try words.dropFirst().map { path -> Dataset in
            guard let data = FileManager.default.contents(atPath: path) else { throw Exit(code: 1, message: "cannot read \(clean(path))") }
            do { return try JSONDecoder().decode(Dataset.self, from: data) } catch { throw Exit(code: 1, message: "\(clean(path)) is not a file written by daemondex extract") }
        }
        let lines = Compare.lines(sets[0], sets[1])
        if json { return try sayJSON(lines) }
        say("macOS \(sets[0].macOS.version) (\(sets[0].macOS.build)) to \(sets[1].macOS.version) (\(sets[1].macOS.build)): \(lines.count) changes")
        lines.forEach { say($0) }
    case (let name?, 1): if Notes.directory == nil { warn(noNotes) }; try explain(name)
    default: throw Exit(code: 2, message: "Too many words. Try: daemondex --help")
    }
}

signal(SIGPIPE, SIG_DFL)
do { try run() } catch let e as Exit {
    if !e.message.isEmpty { warn(e.message) }
    exit(e.code)
} catch { warn("daemondex: \(error)"); exit(1) }
