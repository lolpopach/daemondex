#!/usr/bin/env python3
"""Check every file in notes/. Exits 1 and says what to fix if something is wrong.

  python3 scripts/check_notes.py            format, sources, names, wording
  python3 scripts/check_notes.py --links    also open every web address (needs a network)

On a Mac that runs a build in data/ it also checks that manual pages and files named as sources
exist, and that no statement repeats eight or more words in a row from the manual page it cites.
"""
import concurrent.futures, gzip, json, os, pathlib, re, subprocess, sys, urllib.request
from common import ROOT, datasets, man_reference

BASES = {"man", "apple", "system", "observed", "research", "reported"}
APPLE = re.compile(r"https://([\w-]+\.)*apple\.com/")
# Words that a source can rarely support, or that turn a permission into an accusation.
AVOID = re.compile(r"\b(spy|spies|spying|spyware|bloatware|secretly|probably|presumably|simply disable|you should disable|safe to disable)\b", re.I)
DATE = re.compile(r"(19|20)\d\d(-(0[1-9]|1[0-2]))?")
VERSION = re.compile(r"\d+(\.\d+)*( to \d+(\.\d+)*)?")
NO_FILE = {"kernel_task", "launchd", "usbmuxd"}  # real programs without a job file on the sealed volume


def source_problems(s, dated):
    """What is wrong with one source: {"basis", "source", "date"?, "macOS"?}."""
    if any(not isinstance(v, str) or not v.strip() for v in s.values()):
        return ["empty field"]
    basis, source, date = s["basis"], s["source"], s.get("date")
    if basis not in BASES:
        return [f"basis must be one of {', '.join(sorted(BASES))}"]
    out = []
    if not {"man": bool(man_reference(source)), "apple": bool(APPLE.match(source)), "system": source.startswith("cmd:"), "observed": source.startswith("cmd:"),
            "research": source.startswith("https://"), "reported": source.startswith("https://")}[basis]:
        out.append(f'"{source}" does not fit the basis "{basis}" (see CONTRIBUTING.md)')
    if basis in dated and not date:
        out.append(f'a "{basis}" source needs "date", when it was written: "2016-01" or "2016"' + (', or "undated"' if basis == "research" else ""))
    if date and not DATE.fullmatch(date) and not (date == "undated" and basis != "reported"):
        out.append(f'"date" must look like "2016-01" or "2016", not "{date}"')
    if "macOS" in s and not VERSION.fullmatch(s["macOS"]):
        out.append(f'"macOS" must look like "10.11" or "11 to 12", not "{s["macOS"]}"')
    return out


def problems(path, names, here, pages=frozenset()):
    try:
        note = json.loads(path.read_text())
    except ValueError as error:
        return [f"is not valid JSON: {error}"]
    if not isinstance(note, dict):
        return ["must be one JSON object"]
    out = []
    if extra := set(note) - {"program", "statements", "unknown"}:
        out.append(f"has unknown fields: {', '.join(sorted(extra))}")
    if note.get("program") != path.stem:
        out.append(f'"program" must be "{path.stem}", the same as the file name')
    if path.stem not in names | NO_FILE:
        out.append("names a program that is in no build under data/")
    statements = note.get("statements")
    if not isinstance(statements, list) or not statements:
        return out + ['"statements" must be a list with at least one statement']
    if isinstance(statements[0], dict) and statements[0].get("basis") == "reported":
        out.append("the first statement is the summary, so it cannot be something people report")
    unknown = note.get("unknown", [])
    if not isinstance(unknown, list) or not all(isinstance(u, str) and u.strip() for u in unknown):
        out.append('"unknown" must be a list of sentences')
    for i, s in enumerate(statements, 1):
        also = s.get("also") if isinstance(s, dict) else None
        if (not isinstance(s, dict) or not {"text", "basis", "source"} <= set(s) <= {"text", "basis", "source", "date", "macOS", "also"} or not isinstance(s["text"], str)
                or (also is not None and not (isinstance(also, dict) and {"basis", "source"} <= set(also) <= {"basis", "source", "date", "macOS"}))):
            out.append(f'statement {i} needs "text", "basis" and "source", and may have "date", "macOS" and a second source under "also"')
            continue
        text, sources = s["text"], [{k: v for k, v in s.items() if k not in ("text", "also")}] + ([also] if also else [])
        found = [f"statement {i}: {p}" for x in sources for p in source_problems(x, ("reported", "research"))]
        if s["basis"] == "reported" and not found:
            if s["date"][:4] not in text:
                found.append(f'statement {i}: say in the text when it was reported ("One person asked in {s["date"][:4]} ..."), because an old post is not a fact about today')
            if re.match(r"(People|Users|Many)\b", text):
                found.append(f'statement {i}: say who reported it, for example "one person", not "{text.split()[0]}"')
        out += found
        if not 10 <= len(text) <= 320:
            out.append(f"statement {i}: text must be 10 to 320 characters, it is {len(text)}")
        if bad := AVOID.search(text):
            out.append(f'statement {i}: avoid "{bad[0]}"; say what the source shows')
        if here and not found:
            out += [f"statement {i}: {p}" for x in sources for p in local(text, x["source"])]
    if path.stem in pages and f"man:{path.stem.lower()}(" not in json.dumps(statements).lower():
        out.append(f"macOS has a manual page {path.stem}, which no statement cites. Read it: daemondex man {path.stem}")
    return out


def words(text):
    return re.findall(r"[a-z0-9]+", text.lower())


def local(text, source):
    if reference := man_reference(source):
        name, section = reference
        file = next(pathlib.Path("/usr/share/man").glob(f"man*/{name}.{section}"), None)  # Apple files a few under the wrong section
        if not file:
            return [f"this Mac has no manual page {name}({section})"]
        raw = subprocess.run(["mandoc", "-T", "ascii", file], capture_output=True, text=True).stdout
        page, mine = words(re.sub(r".\x08|(?<=\w)-\n\s*", "", raw)), words(text)
        runs = {tuple(page[i:i + 8]) for i in range(len(page) - 7)}
        for i in range(len(mine) - 7):
            if tuple(mine[i:i + 8]) in runs:
                return [f'repeats the manual page: "{" ".join(mine[i:i + 8])}". Use your own words']
    for file in re.findall(r"/System/Library/\S+", source if source.startswith("cmd:") else ""):
        if not pathlib.Path(file).exists():
            return [f"{file} does not exist on this Mac"]
    return []


def gunzip(data):
    return gzip.decompress(data) if data[:2] == b"\x1f\x8b" else data


def fetch(url):
    request = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (daemondex source check)"})
    with urllib.request.urlopen(request, timeout=20) as answer:
        return answer.read()


def link_state(url):
    """None if the page opens, otherwise why not."""
    for _ in range(2):
        try:
            fetch(url)
            return None
        except Exception as error:
            state = str(error)
    return state


QUESTION = re.compile(r"https://apple\.stackexchange\.com/q/(\d+)")


def missing_questions(urls):
    """Stack Exchange turns scripts away from its pages, so ask its API, once for all: {address: why it is broken}."""
    ids = {QUESTION.fullmatch(u)[1]: u for u in urls if QUESTION.fullmatch(u)}
    out = {}
    for chunk in (list(ids)[i:i + 100] for i in range(0, len(ids), 100)):
        answer = json.loads(gunzip(fetch(f"https://api.stackexchange.com/2.3/questions/{';'.join(chunk)}?site=apple&pagesize=100")))
        found = {str(q["question_id"]) for q in answer["items"]}
        out.update({ids[i]: "no such question" for i in chunk if i not in found})
    return out


def this_build():
    """The build of this Mac, or None. DAEMONDEX_BUILD stands in for it in tests."""
    if sys.platform != "darwin":
        return None
    return os.environ.get("DAEMONDEX_BUILD") or subprocess.run(["sw_vers", "-buildVersion"], capture_output=True, text=True).stdout.strip()


def main():
    here = this_build() in {d["macOS"]["build"] for d in datasets()}
    if not here:
        print("This computer does not run a macOS build in data/, so manual pages and system files were not compared.")
    names = {p["name"] for d in datasets() for p in d["programs"]}
    pages = {p["name"] for p in datasets()[-1]["programs"] if "manPage" in p}
    files = sorted((ROOT / "notes").glob("*.json"))
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        found = [(f.name, p) for f, ps in zip(files, pool.map(lambda f: problems(f, names, here, pages), files)) for p in ps]
        print("\n".join(f"notes/{name}: {p}" for name, p in found) or f"{len(files)} notes, no problems.")
        if "--links" in sys.argv:
            urls = {}
            for f in files:
                for s in json.loads(f.read_text()).get("statements", []):
                    for source in (s["source"], s.get("also", {}).get("source", "")):
                        if source.startswith("http"):
                            urls.setdefault(source, []).append(f.stem)
            services = json.loads((ROOT / "Sources/DaemondexCore/services.json").read_text())["services"]
            for s in services:
                if s["source"].startswith("http"):
                    urls.setdefault(s["source"], []).append("services.json")
            pages = [u for u in urls if not QUESTION.fullmatch(u)]
            bad = [(u, state) for u, state in zip(pages, pool.map(link_state, pages)) if state] + list(missing_questions(urls).items())
            # A site that refuses scripts is not a dead link; a person has to look.
            refused = [b for b in bad if re.search(r"\b(403|429)\b", b[1])]
            dead = [b for b in bad if b not in refused]
            for url, state in refused:
                print(f"look by hand: {url} ({state})")
            for url, state in dead:
                print(f"broken: {url} ({state}), used by {', '.join(urls[url])}")
            print(f"{len(urls)} addresses, {len(dead)} broken, {len(refused)} refused the check.")
            found += dead
    sys.exit(bool(found))


if __name__ == "__main__":
    main()
