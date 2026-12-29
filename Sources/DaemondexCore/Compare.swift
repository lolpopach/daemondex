import Foundation

/// What changed between two datasets, one line per change, sorted. Programs are matched by path.
public enum Compare {
    public static func lines(_ old: Dataset, _ new: Dataset) -> [String] {
        let a = Dictionary(old.programs.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        let b = Dictionary(new.programs.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [String] = []
        for path in Set(a.keys).union(b.keys).sorted() {
            switch (a[path], b[path]) {
            case let (nil, p?): out.append("+ \(p.name)  \(path)")
            case let (p?, nil): out.append("- \(p.name)  \(path)")
            case let (p?, q?):
                for x in q.access where !p.access.contains(x) { out.append("~ \(p.name)  may now use \(title(x))") }
                for x in p.access where !q.access.contains(x) { out.append("~ \(p.name)  no longer lists \(title(x))") }
                let s = Set(p.jobs.flatMap(\.starts).map(\.detail)), t = Set(q.jobs.flatMap(\.starts).map(\.detail))
                for d in t.subtracting(s).sorted() { out.append("~ \(p.name)  new start condition: \(d)") }
                for d in s.subtracting(t).sorted() { out.append("~ \(p.name)  start condition gone: \(d)") }
                let e = Set(p.entitlements.keys), f = Set(q.entitlements.keys)
                for k in f.subtracting(e).sorted() { out.append("~ \(p.name)  new entitlement \(k)") }
                for k in e.subtracting(f).sorted() { out.append("~ \(p.name)  entitlement gone \(k)") }
            default: break
            }
        }
        return out
    }

    private static func title(_ a: Access) -> String {
        (Services.byName[a.service]?.title ?? a.service) + (a.how == .overridable ? " (overridable)" : a.how == .prompt ? " (macOS may ask)" : "")
    }
}
