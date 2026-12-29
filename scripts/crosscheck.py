#!/usr/bin/env python3
"""Compare the newest dataset with what Apple's own tools say on this Mac. Needs the same macOS build.

  python3 scripts/crosscheck.py                 every program (about 20 seconds)
  python3 scripts/crosscheck.py --sample 40 --seed 7     that many random programs, listed one by one

This shares no code with the extractor: `codesign` reads the entitlements, `plutil` reads the job files, `man` finds the
manual pages, and the start conditions are worked out again here.
"""
import argparse, base64, concurrent.futures, glob, json, os, plistlib, random, subprocess, sys
from common import datasets

PRIVATE = "com.apple.private.tcc.allow"
DIRECTORIES = ["/System/Library/LaunchDaemons", "/System/Library/LaunchAgents", "/System/Library/LaunchAngels",
               "/System/Cryptexes/App/System/Library/LaunchDaemons", "/System/Cryptexes/App/System/Library/LaunchAgents",
               "/System/Cryptexes/OS/System/Library/LaunchDaemons", "/System/Cryptexes/OS/System/Library/LaunchAgents"]

PAGES = {os.path.basename(f)[:-2].lower() for f in glob.glob("/usr/share/man/man[1578]/*.[1578]")}


def run(*command):
    return subprocess.run(command, capture_output=True).stdout


def plain(v):
    if isinstance(v, bytes):
        return "base64:" + base64.b64encode(v).decode()
    if isinstance(v, dict):
        return {k: plain(x) for k, x in v.items()}
    return [plain(x) for x in v] if isinstance(v, list) else v


def branches(v):
    """Every value a {#If…, #Then, #Else} can take."""
    if isinstance(v, dict) and any(k.startswith("#If") for k in v):
        return [b for k in ("#Then", "#Else") if k in v for b in branches(v[k])]
    return [] if v is None else [v]


def leaves(v):
    return [x for b in branches(v) if isinstance(b, dict) for entry in b.values() for x in branches(entry)]


def kinds(job):
    """The kinds of start condition in a job file, by the meanings in launchd.plist(5)."""
    out = set()
    for keep in branches(job.get("KeepAlive")):
        out |= {"kept"} if keep is True else {"conditional"} if isinstance(keep, dict) and keep else set()
    if job.get("OnDemand") is False:
        out.add("kept")
    if True in branches(job.get("RunAtLoad")):
        out.add("load")
    if branches(job.get("StartInterval")) or branches(job.get("StartCalendarInterval")):
        out.add("schedule")
    for events in branches(job.get("LaunchEvents")):
        for stream in events:
            timed = stream in ("com.apple.xpc.activity", "com.apple.bg.system.task") and any(b for b in branches(events[stream]))
            out.add("schedule" if timed else "event")
    if any(branches(job.get(k)) for k in ("WatchPaths", "QueueDirectories")) or job.get("StartOnMount") is True:
        out.add("event")
    if leaves(job.get("Sockets")) or any(x is not False and not (isinstance(x, dict) and x.get("_ExperimentalNonLaunching")) for x in leaves(job.get("MachServices"))):
        out.add("message")
    return out


def compare(p):
    """What Apple's tools say that differs from the dataset."""
    out = []
    if p["state"] == "read":
        xml = run("codesign", "-d", "--entitlements", "-", "--xml", p["path"])
        theirs = plain(plistlib.loads(xml)) if xml.strip() else {}
        if theirs != p["entitlements"]:
            out.append(f"entitlements differ: {sorted(set(theirs) ^ set(p['entitlements'])) or 'values'}")
        allowed = set()
        asks = {str(s).lower() for k, v in theirs.items() if k.startswith(PRIVATE + "-") and "prompt" in k for s in ([v] if isinstance(v, str) else v)}
        for key, how in ((PRIVATE, "allow"), (PRIVATE + ".overridable", "overridable")):
            value = theirs.get(key, [])
            allowed |= {(s, how) for s in ([value] if isinstance(value, str) else value if isinstance(value, list) else [])}
        allowed = {(s, "prompt" if s.lower() in asks or "ktccserviceall" in asks else how) for s, how in allowed}
        listed = {a["service"] for a in p["access"]} | set(p["unrecognisedAccess"])
        if {s for s, _ in allowed} != listed or not {(a["service"], a["how"]) for a in p["access"]} <= allowed:
            out.append("access differs")
    elif p["state"] == "missing" and os.path.exists(p["path"]):
        out.append("is called missing but exists")
    for j in p["jobs"]:
        job = plistlib.loads(run("plutil", "-convert", "xml1", "-o", "-", j["file"]))
        program = job.get("Program") or job["ProgramArguments"][0]
        if job["Label"] != j["label"] or os.path.basename(os.path.realpath(program)) != p["name"]:
            out.append(f"{j['file']}: label or program differs")
        if kinds(job) != {s["kind"] for s in j["starts"]}:
            out.append(f"{j['file']}: start conditions differ: {kinds(job)} and {({s['kind'] for s in j['starts']})}")
        names = {k for b in branches(job.get("MachServices")) for k, v in b.items() if any(x is not False for x in branches(v))}
        if names != set(j["machServices"]):
            out.append(f"{j['file']}: Mach services differ")
    if p["kind"] == "launchd":
        page = p["name"].lower() in PAGES
        if page != ("manPage" in p):
            out.append("manual page differs")
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--sample", type=int)
    ap.add_argument("--seed", type=int, default=1)
    args = ap.parse_args()
    d = datasets()[-1]
    here = run("sw_vers", "-buildVersion").decode().strip()
    if here != d["macOS"]["build"]:
        sys.exit(f"This Mac runs build {here}, the newest dataset is {d['macOS']['build']}. Nothing to compare.")
    programs = d["programs"]
    if args.sample:
        programs = random.Random(args.seed).sample(programs, args.sample)
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        results = list(zip(programs, pool.map(compare, programs)))
    bad = [r for r in results if r[1]]
    for p, found in results if args.sample else bad:
        print(f"{'differs' if found else 'same   '}  {p['path']}" + "".join(f"\n         {f}" for f in found))
    if not args.sample:
        named = {j["file"] for p in d["programs"] for j in p["jobs"]}
        files = {os.path.realpath(f).replace("/System/Volumes/Preboot/Cryptexes/", "/System/Cryptexes/") for directory in DIRECTORIES for f in glob.glob(directory + "/*.plist")}
        starting = {f for f in files if {"Program", "ProgramArguments"} & set(plistlib.loads(run("plutil", "-convert", "xml1", "-o", "-", f)))}
        for f in sorted(starting ^ named):
            bad.append(f)
            print(f"differs  {f}: {'not in the dataset' if f in starting else 'in the dataset only'}")
    print(f"{len(programs)} programs, {sum(len(p['jobs']) for p in programs)} job files compared with Apple's tools: {len(bad)} differ.")
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()
