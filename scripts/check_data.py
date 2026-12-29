#!/usr/bin/env python3
"""Check every dataset in data/: format, the sealed-volume rule, and that nothing about a particular Mac got in.

Works by reading the JSON only, so it runs anywhere, also on a build this computer does not have.
"""
import getpass, json, re, sys
from common import ROOT, SERVICES, main_start

ROOTS = ("/System/", "/usr/", "/bin/", "/sbin/")
WRITABLE = ("/usr/local", "/usr/libexec/cups", "/usr/share/snmp", "/System/Volumes", "/System/Library/Caches", "/System/Library/Assets", "/System/Library/AssetsV2",
            "/System/Library/PreinstalledAssets", "/System/Library/PreinstalledAssetsV2", "/System/Library/CoreServices/CoreTypes.bundle/Contents/Library", "/System/Library/Speech")
START = {"kept", "conditional", "load", "schedule", "event", "message"}
FIELDS = {"id", "name", "path", "kind", "cryptex", "state", "access", "unrecognisedAccess", "jobs", "entitlements"}
MAYBE = {"signingIdentifier", "bundle", "manPage"}
JOB = {"label", "file", "domain", "arguments", "sessions", "limits", "machServices", "starts"}
JOB_MAYBE = {"user", "processType", "disabled"}
# A home folder, a mail address, a serial number or hardware address would mean something personal got in.
PERSONAL = re.compile(r"/Users/(?!Shared\b)[^/\"\s]+|[\w.+-]+@[\w-]+\.(?!apple\b)[a-z]{2,}\b|\b(?:[0-9a-f]{2}:){5}[0-9a-f]{2}\b", re.I)

# In Apple's files: a key of the system configuration store, and a folder of an account called bot in the entitlements of SiriTTSTrainingAgent.
APPLES_OWN = {"/Users/ConsoleUser", "/Users/bot"}


def sealed(path):
    return path.startswith(ROOTS) and "/../" not in path and not any(path == w or path.startswith(w + "/") for w in WRITABLE)


def problems(name, text):
    d, out = json.loads(text), []
    say = out.append
    if d.get("schema") != 1 or name != d["macOS"]["build"] + ".json":
        say("schema must be 1 and the file must be named after its build")
    ps = d["programs"]
    for key in ("id", "path"):
        if len({p[key] for p in ps}) != len(ps):
            say(f"two programs share one {key}")
    if [p["id"] for p in ps] != sorted((p["id"] for p in ps), key=lambda s: s.encode()):
        say("programs are not sorted by id")
    services = set(d["tccdServices"])
    for p in ps:
        who = p.get("path", "?")
        if not FIELDS <= set(p) <= FIELDS | MAYBE:
            say(f"{who}: wrong fields {sorted(set(p) ^ FIELDS)}")
            continue
        if not sealed(p["path"]) and p["state"] not in ("unsealed", "missing"):
            say(f"{who}: is not on the sealed system volume")
        if p["state"] != "read" and (p["entitlements"] or p["access"]):
            say(f"{who}: has entitlements although it was not read")
        if bool(p["jobs"]) != (p["kind"] == "launchd"):
            say(f"{who}: launchd programs have jobs, others do not")
        for a in p["access"]:
            if a["service"] not in services or a["how"] not in ("allow", "overridable", "prompt"):
                say(f"{who}: unexpected access {a}")
        for j in p["jobs"]:
            if not JOB <= set(j) <= JOB | JOB_MAYBE or not sealed(j["file"]) or not all(s["kind"] in START and s["detail"] for s in j["starts"]):
                say(f"{who}: job {j.get('label')} is malformed or not on the sealed system volume")
        if len(p.get("manPage", {}).get("line", "")) > 140:
            say(f"{who}: quotes too much of a manual page")
    for m in sorted({m[0] for m in PERSONAL.finditer(text)} - APPLES_OWN):
        say(f"looks personal: {m}")
    user = getpass.getuser()
    if len(user) > 4 and user != "runner" and user in text:
        say("contains the name of the user running this check")
    return out


def counts(d):
    listed = {s["service"] for s in SERVICES}
    own = [p for p in d["programs"] if p["kind"] == "launchd"]
    may = [[a for a in p["access"] if a["service"] in listed and a["how"] != "prompt"] for p in own]
    kind = lambda name: sum(any(a["service"] == "kTCCService" + name for a in m) for m in may)
    return "\n  ".join([
        f"{len(own)} launchd programs from {sum(len(p['jobs']) for p in own)} job files, {len(d['programs']) - len(own)} XPC services and extensions",
        f"{sum(main_start(p) == 'off' for p in own)} of them turned off in every job file, {sum(main_start(p) == 'flag' for p in own)} on or off by a feature flag, {sum(p['state'] == 'missing' for p in own)} not on the disk",
        f"{sum('manPage' in p for p in own)} launchd programs with a manual page",
        f"{sum(map(bool, may))} launchd programs pre-approved for a kind in services.json ({sum(bool(m) and main_start(p) == 'off' for m, p in zip(may, own))} of these are turned off), {sum(bool(m) and all(a['how'] == 'overridable' for a in m) for m in may)} of them only in the form macOS can override",
        f"contacts {kind('AddressBook')}, photos {kind('Photos')}, Full Disk Access {kind('SystemPolicyAllFiles')}"])


def main():
    bad = 0
    files = [p for p in sorted((ROOT / "data").glob("*.json")) if p.name != "asked.json"]
    for f in files:
        found = problems(f.name, f.read_text())
        bad += len(found)
        for p in found[:40]:
            print(f"data/{f.name}: {p}")
        if not found:
            print(f"{f.stem}: {counts(json.loads(f.read_text()))}")
    print(f"{len(files)} dataset{'s' * (len(files) != 1)}, {bad or 'no'} problem{'s' * (bad != 1)}.")
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()
