import Foundation
import Testing
@testable import DaemondexCore

func fixture(_ name: String) throws -> [String: Any] {
    let url = try #require(Foundation.Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: "plist"))
    return try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
}

@Suite struct JobFiles {
    @Test func readsEveryKeyItExplains() throws {
        let job = LaunchdJob.parse(try fixture("everything"), file: "/System/Library/LaunchDaemons/x.plist", domain: .daemon)
        #expect(job.label == "com.example.everything")
        #expect(job.arguments == ["--quiet"])
        #expect(job.user == "_example")
        #expect(job.sessions == ["Aqua", "LoginWindow"])
        #expect(job.machServices == ["com.example.a", "com.example.b"])
        #expect(Set(job.starts.map(\.detail)) == [
            "Kept running while /etc/example exists.", "Kept running while /etc/absent does not exist.", "Restarted if it exits with an error.",
            "KeepAlive condition Undocumented = true.", "Started once as soon as launchd loads the job.", "Every 90 seconds.", "At 03:05 on Sundays.",
            "/Library/Example changes.", "/var/example is not empty.", "A file system is mounted.", "A network connection arrives on port 631.",
            "Another program contacts one of its 2 Mach services.", "The notification com.example.changed is posted.",
            "com.example.daily: about every day, only on external power.",
        ])
        #expect(job.starts.first { $0.key == "RunAtLoad" }?.when == "feature flag Example/early is on")
    }

    @Test func acceptsTheBrokenHeaderAppleShips() throws {
        // com.apple.familycircled.plist on 26C91 has a header without quotation marks.
        #expect(LaunchdJob.program(in: try fixture("broken-header")) == "/usr/libexec/exampled")
    }

    @Test func survivesWrongTypes() throws {
        let plist = try fixture("hostile")
        #expect(LaunchdJob.program(in: plist) == nil)
        let job = LaunchdJob.parse(plist, file: "x", domain: .agent)
        #expect(job.label == "" && job.user == nil && job.machServices.isEmpty)
        #expect(!job.starts.contains { $0.kind == .kept || $0.kind == .load })
        #expect(LaunchdJob.parse([:], file: "", domain: .agent).starts.isEmpty)
    }

    @Test func bothBranchesOfAConditionAreShown() {
        let value: [String: Any] = ["#IfFeatureFlagDisabled": "A/b", "#Then": 60, "#Else": 3600]
        let starts = LaunchdJob.starts(["StartInterval": value])
        #expect(starts.map(\.detail) == ["Every minute.", "Every hour."])
        #expect(starts.map(\.when) == ["feature flag A/b is off", "feature flag A/b is on"])
    }

    @Test(arguments: [(1, "second"), (59, "59 seconds"), (7200, "2 hours"), (90000, "25 hours"), (604800, "week"), (9000, "150 minutes")])
    func durations(_ seconds: Int, _ text: String) { #expect(LaunchdJob.duration(seconds) == text) }

    @Test func calendarDays() {
        #expect(LaunchdJob.calendar(["Minute": 5]) == "At 5 minutes past every hour.")
        #expect(LaunchdJob.calendar(["Hour": 1, "Minute": 0, "Day": 3, "Weekday": 1]) == "At 01:00 on Mondays or on day 3 of the month.")
    }
}

@Suite struct ManualPages {
    @Test func oneLineOrNothing() {
        #expect(ManPages.oneLine(".Sh NAME\n.Nm exampled\n.Nd keeps examples.\n") == "keeps examples")
        #expect(ManPages.oneLine(".SH NAME\nexampled \\- keeps examples\n.SH SYNOPSIS\n") == "keeps examples")
        #expect(ManPages.oneLine(".Nd This line parsed for whatis database.") == nil)
        #expect(ManPages.oneLine(".Nd " + String(repeating: "long ", count: 40)) == nil)
        #expect(ManPages.oneLine("") == nil)
    }
}

@Suite struct Sources {
    @Test func ageOfASource() {
        #expect(Age.text("2016-01") == "January 2016" && Age.text("2016") == "2016" && Age.text("undated") == "undated" && Age.text("2016-13") == "2016-13")
        #expect(Age.isOld("10.11", now: 27) && Age.isOld("11 to 12", now: 27))
        #expect(!Age.isOld("26 to 27", now: 27) && !Age.isOld("27.0", now: 27) && !Age.isOld("", now: 27))
    }
}

@Suite struct Listing {
    @Test func parsesPs() {
        let r = Processes.parse("  12 root   0,5 10 01:02 /usr/libexec/bad\n  34 _user  1.5  2048 03-04:05:06 /System/A B.app/Contents/MacOS/A B\ngarbage\n")
        #expect(r.count == 1)
        #expect(r.first?.path == "/System/A B.app/Contents/MacOS/A B")
        #expect(r.first?.residentBytes == 2_097_152)
    }
    @Test func seesItself() { #expect(Processes.running().contains { $0.pid == ProcessInfo.processInfo.processIdentifier }) }
}

@Suite struct SealedVolume {
    @Test(arguments: ["/usr/local/bin/x", "/usr/libexec/cups/daemon/cups-lpd", "/Library/Apple/System/x", "/Applications/A.app/A", "/System/Volumes/Data/x", "/System/../Users/x", "/Users/x", "/opt/x", "usr/bin/x", "/usrx/bin", "/System/Library/Caches/x"])
    func refuses(_ path: String) { #expect(!Sealed.allows(path)) }
    @Test(arguments: ["/usr/libexec/dasd", "/bin/sh", "/sbin/launchd", "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder", "/System/Cryptexes/App/x"])
    func accepts(_ path: String) { #expect(Sealed.allows(path)) }
    @Test func asksTheKernel() {
        #expect(Sealed.isOnSealedVolume("/usr/libexec/dasd"))
        #expect(!Sealed.isOnSealedVolume(NSTemporaryDirectory()))
        #expect(!Sealed.isOnSealedVolume("/no/such/file"))
    }
}

@Suite struct Datasets {
    @Test func idsStayUniqueAndReadable() {
        let ids = Extractor.assignIDs([sample("Agent", "/System/A.framework/Agent"), sample("agent", "/System/A.framework/B/agent"), sample("My Tool", "/usr/libexec/My Tool")]).map(\.id)
        #expect(Set(ids).count == 3)
        #expect(ids.contains("my-tool"))
        #expect(ids.allSatisfy { $0.range(of: #"^[a-z0-9._+-]+$"#, options: .regularExpression) != nil })
    }

    @Test func diffNamesEveryChange() {
        var before = sample("a", "/usr/libexec/a"), after = before
        before.access = [Access(service: "kTCCServicePhotos", how: .allow)]
        after.access = [Access(service: "kTCCServiceCamera", how: .overridable)]
        after.jobs = [LaunchdJob.parse(["StartOnMount": true], file: "", domain: .daemon)]
        after.entitlements = ["com.example.new": .bool(true)]
        let build = Build(version: "1", build: "1A1", architecture: "arm64e")
        let old = Dataset(macOS: build, tccdServices: [], programs: [before, sample("gone", "/usr/libexec/gone"), before])
        let new = Dataset(macOS: build, tccdServices: [], programs: [after, sample("new", "/usr/libexec/new")])
        #expect(Compare.lines(old, new) == [
            "~ a  may now use Camera (overridable)", "~ a  no longer lists Photos", "~ a  new start condition: A file system is mounted.", "~ a  new entitlement com.example.new",
            "- gone  /usr/libexec/gone", "+ new  /usr/libexec/new",
        ])
        #expect(Compare.lines(old, old).isEmpty)
    }

    @Test func jsonKeepsTypes() throws {
        let value = JSONValue(plist: ["b": true, "i": 1, "d": 1.5, "s": "x", "a": ["y"], "data": Data([1, 2])] as [String: Any])
        #expect(value == .object(["b": .bool(true), "i": .int(1), "d": .double(1.5), "s": .string("x"), "a": .array([.string("y")]), "data": .string("base64:AQI=")]))
        #expect(try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value)) == value)
    }
}

/// Reads the Mac the tests run on. Checks rules, not counts, so it holds on every macOS build.
@Suite struct ThisMac {
    @Test func everyProgramObeysTheRules() throws {
        let services = Set(try Extractor.tccdServices())
        let programs = try Extractor.launchdPrograms(services: services)
        #expect(services.contains("kTCCServicePhotos") && services.count > 50)
        #expect(programs.count > 400)
        for p in programs {
            #expect(Sealed.allows(p.path) || p.state == .unsealed || p.state == .missing, "\(p.path)")
            #expect(p.jobs.allSatisfy { Sealed.allows($0.file) })
            #expect(p.state == .read || p.entitlements.isEmpty)
            #expect(p.access.allSatisfy { services.contains($0.service) } && p.unrecognisedAccess.allSatisfy { !services.contains($0) })
        }
    }

    @Test func aPromptEntitlementIsNotSilentAccess() throws {
        let services = Set(try Extractor.tccdServices())
        for p in try Extractor.launchdPrograms(services: services) {
            let prompts = Extractor.promptEntitlements.flatMap { p.entitlements[$0]?.strings ?? [] }
            #expect(p.access.allSatisfy { $0.how == .prompt || !(prompts.contains($0.service) || prompts.contains("kTCCServiceAll")) }, "\(p.path)")
        }
    }

    @Test func agreesWithCodesign() throws {
        // The same file read by Apple's own tool, not by this package.
        let path = "/usr/libexec/dasd", tool = Process(), pipe = Pipe()
        tool.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        tool.arguments = ["-d", "--entitlements", "-", "--xml", path]
        tool.standardOutput = pipe
        tool.standardError = FileHandle.nullDevice
        try tool.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let theirs = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(JSONValue(plist: theirs) == .object(Extractor.launchdProgram(at: path, jobs: [], services: []).entitlements))
    }
}

func sample(_ name: String, _ path: String) -> Program {
    Program(id: "", name: name, path: path, kind: .launchd, cryptex: false, state: .read, access: [], unrecognisedAccess: [], jobs: [], entitlements: [:])
}
