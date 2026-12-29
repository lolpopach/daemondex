import Darwin
import Foundation

public struct RunningProcess: Codable, Equatable {
    public var pid: Int32
    public var user: String
    /// ps %cpu: a decaying average over up to a minute.
    public var cpuPercent: Double
    /// ps rss, in bytes. Activity Monitor's Memory column measures something else and usually differs.
    public var residentBytes: Int
    public var elapsed: String
    public var path: String
}

public enum Processes {
    /// /bin/ps, because it is setuid root and so can see every user's processes without a password.
    public static func running() -> [RunningProcess] {
        let ps = Process(), pipe = Pipe()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-axww", "-o", "pid=,user=,%cpu=,rss=,etime=,comm="]
        ps.environment = ["LC_ALL": "C"]
        ps.standardOutput = pipe
        guard (try? ps.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        ps.waitUntilExit()
        return parse(String(decoding: data, as: UTF8.self))
    }

    static func parse(_ text: String) -> [RunningProcess] {
        text.split(separator: "\n").compactMap { line in
            let f = line.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
            guard f.count == 6, let pid = Int32(f[0]), let cpu = Double(f[2]), let rss = Int(f[3]) else { return nil }
            return RunningProcess(pid: pid, user: String(f[1]), cpuPercent: cpu, residentBytes: rss * 1024, elapsed: String(f[4]),
                                  path: f[5].trimmingCharacters(in: .whitespaces))
        }
    }

    /// The program file of a process, or nil when there is no such process or the kernel will not say.
    public static func path(of pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }
}
