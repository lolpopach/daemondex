"""Shared by the scripts here. Python 3.9+, standard library only."""
import json, os, pathlib, re

# python.org builds of Python ship without root certificates; macOS has them here.
if os.path.exists("/etc/ssl/cert.pem"):
    os.environ.setdefault("SSL_CERT_FILE", "/etc/ssl/cert.pem")

ROOT = pathlib.Path(__file__).resolve().parent.parent
SERVICES = json.loads((ROOT / "Sources/DaemondexCore/services.json").read_text())["services"]
STARTS = ["kept", "conditional", "load", "schedule", "event", "message"]


def datasets():
    """All builds in data/, oldest first."""
    builds = [json.loads(p.read_text()) for p in ROOT.glob("data/*.json") if p.name != "asked.json"]
    return sorted(builds, key=lambda d: ([int(x) for x in d["macOS"]["version"].split(".")], d["macOS"]["build"]))


def notes():
    return {p.stem: json.loads(p.read_text()) for p in sorted(ROOT.glob("notes/*.json"))}


def main_start(program):
    """Where the front page files a program: "off" or "flag" if no job is simply on, else its first kind of start."""
    off = [j.get("disabled") for j in program["jobs"]]
    if off and all(off):
        return "off" if set(off) == {"yes"} else "flag"
    kinds = {s["kind"] for j in program["jobs"] for s in j["starts"]}
    return next((k for k in STARTS if k in kinds), None)


def access(program):
    """[(service entry, "allow" | "overridable")] in display order, only for data types with a stated meaning."""
    how = {a["service"]: a["how"] for a in program["access"] if a["how"] != "prompt"}
    return [(s, how[s["service"]]) for s in SERVICES if s["service"] in how]


def may_be_asked(program):
    """Service entries that are pre-approved, but also covered by an entitlement that speaks of a prompt. Never counted."""
    asked = {a["service"] for a in program["access"] if a["how"] == "prompt"}
    return [s for s in SERVICES if s["service"] in asked]


def man_reference(source):
    """("mediaanalysisd", "8") for "man:mediaanalysisd(8)", else None."""
    m = re.fullmatch(r"man:([\w.+-]+)\((\d)\)", source)
    return m and m.groups()
