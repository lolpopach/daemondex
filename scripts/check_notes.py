#!/usr/bin/env python3
"""Check every file in notes/. Exits 1 and says what to fix if something is wrong.

  python3 scripts/check_notes.py            the format, and every quote from a manual page or a system file
  python3 scripts/check_notes.py --links    also every quote from the web, and all web addresses (needs a network)

Quotes from manual pages and system files are looked up on this Mac, if it runs a build in data/.
Every quote must be found in its source word for word, and the source must name the program.
"""
import collections, concurrent.futures, html, json, os, pathlib, re, shlex, subprocess, sys, time
from common import ROOT, datasets, man_reference

FORM = {"man": r"man:[\w.+-]+\(\d\)", "apple": r"https://([\w-]+\.)*apple\.com/.*", "system": r"cmd:(plutil -p|ls|ls -d) /System/[\w./+-]+",
        "research": r"https://.*", "reported": r"https://.*"}
# Words that a source can rarely support, or that turn a permission into an accusation.
AVOID = re.compile(r"\b(spy|spies|spying|spyware|bloatware|secretly|probably|presumably|simply disable|you should disable|safe to disable)\b", re.I)
DATE = re.compile(r"(19|20)\d\d(-(0[1-9]|1[0-2]))?")
VERSION = re.compile(r"\d+(\.\d+)*( to \d+(\.\d+)*)?")
NO_FILE = {"kernel_task", "launchd", "usbmuxd"}  # real programs without a job file on the sealed volume
LONGEST, PER_SOURCE, PER_PAGE = 220, 3, 340  # characters in a quote, quotes from one source, characters from one manual page


def plain(text):
    """One space between words, straight quotation marks and one kind of dash, so that only the words count."""
    for marks, one in (("“”„", '"'), ("‘’", "'"), ("–—−‐‑", "-")):
        text = re.sub(f"[{marks}]", one, text)
    return re.sub(r"\s+", " ", text).strip()


def contains(source, quote):
    """Whether the words of the quote are in the source. " … " marks words left out; the parts must follow in order."""
    source, at = plain(source), 0
    for part in quote.split("…"):
        at = source.find(plain(part), at)
        if at < 0:
            return False
        at += len(plain(part))
    return True


def names_it(source, program):
    """com.apple.WebKit.Networking also goes by its last word."""
    words = [program] + ([program.rsplit(".", 1)[1]] if program.startswith("com.apple.") else [])
    return any(w.lower() in source.lower() for w in words)


def verdict(source, s, program):
    if not contains(source, s["quote"]):
        return f'the quote is not in {s["source"]}: "{s["quote"]}"'
    if not names_it(source, program):
        return f'{s["source"]} does not name {program}'
    return None


def statement_problems(s):
    if not isinstance(s, dict) or not {"quote", "basis", "source"} <= set(s) <= {"quote", "plain", "basis", "source", "date", "macOS"} or any(not isinstance(v, str) or not v.strip() for v in s.values()):
        return ['needs "quote", "basis" and "source", and may have "plain", "date" and "macOS"']
    out = []
    if s["basis"] not in FORM:
        return [f"basis must be one of {', '.join(FORM)}"]
    if not re.fullmatch(FORM[s["basis"]], s["source"]):
        out.append(f'"{s["source"]}" does not fit the basis "{s["basis"]}" (see CONTRIBUTING.md)')
    if s["basis"] in ("reported", "research") and "date" not in s:
        out.append(f'a "{s["basis"]}" source needs "date", when it was written: "2016-01" or "2016"' + (', or "undated"' if s["basis"] == "research" else ""))
    if "date" in s and not DATE.fullmatch(s["date"]) and not (s["date"] == "undated" and s["basis"] != "reported"):
        out.append(f'"date" must look like "2016-01" or "2016", not "{s["date"]}"')
    if "macOS" in s and not VERSION.fullmatch(s["macOS"]):
        out.append(f'"macOS" must look like "10.11" or "11 to 12", not "{s["macOS"]}"')
    if len(s["quote"]) > LONGEST:
        out.append(f'the quote has {len(s["quote"])} characters, more than {LONGEST}. Quote one short sentence')
    if "plain" in s:
        if not 10 <= len(s["plain"]) <= LONGEST:
            out.append(f'"plain" must be 10 to {LONGEST} characters, it is {len(s["plain"])}')
        if plain(s["plain"]).lower().rstrip(".") in plain(s["quote"]).lower():
            out.append('"plain" says the same as the quote. Leave it out')
        if bad := AVOID.search(s["plain"]):
            out.append(f'avoid "{bad[0]}"')
    return out


def problems(path, names, here, pages=frozenset()):
    """(what is wrong, the statements whose quotes were found on this Mac)"""
    try:
        note = json.loads(path.read_text())
    except ValueError as error:
        return [f"is not valid JSON: {error}"], 0
    if not isinstance(note, dict):
        return ["must be one JSON object"], 0
    out, found = [], 0
    if extra := set(note) - {"program", "statements", "unknown"}:
        out.append(f"has unknown fields: {', '.join(sorted(extra))}")
    if note.get("program") != path.stem:
        out.append(f'"program" must be "{path.stem}", the same as the file name')
    if path.stem not in names | NO_FILE:
        out.append("names a program that is in no build under data/")
    statements = note.get("statements")
    if not isinstance(statements, list) or not statements:
        return out + ['"statements" must be a list with at least one statement'], 0
    unknown = note.get("unknown", [])
    if not isinstance(unknown, list) or not all(isinstance(u, str) and u.strip() for u in unknown):
        out.append('"unknown" must be a list of sentences')
    for i, s in enumerate(statements, 1):
        wrong = statement_problems(s)
        if here and not wrong and not s["source"].startswith("http"):
            text = local(s["source"])
            wrong = [f'this Mac has no {s["source"]}'] if text is None else [w] if (w := verdict(text, s, path.stem)) else []
            found += not wrong
        out += [f"statement {i}: {w}" for w in wrong]
    if any(": needs " in p for p in out):
        return out, found
    if statements[0]["basis"] == "reported":
        out.append("the first statement is the summary, so it cannot be something people report")
    for source, n in collections.Counter(s["source"] for s in statements).items():
        size = sum(len(s["quote"]) for s in statements if s["source"] == source)
        if n > PER_SOURCE or source.startswith("man:") and size > PER_PAGE:
            out.append(f"quotes too much of {source}: {n} quotes, {size} characters. Keep what is needed")
    if path.stem in pages and f"man:{path.stem.lower()}(" not in json.dumps(statements).lower():
        out.append(f"macOS has a manual page {path.stem}, which no statement cites. Read it: daemondex man {path.stem}")
    return out, found


def local(source):
    """The text of a manual page, or what a command prints with its own path before it. None if there is none here."""
    if reference := man_reference(source):
        file = next(pathlib.Path("/usr/share/man").glob("man*/{}.{}".format(*reference)), None)  # Apple files a few under the wrong section
        return file and re.sub(r".\x08", "", subprocess.run(["mandoc", "-T", "utf8", "-O", "width=1000", file], capture_output=True, text=True).stdout)
    command = shlex.split(source[4:])  # FORM lets only plutil -p and ls through
    if not pathlib.Path(command[-1]).exists():
        return None
    return command[-1] + "\n" + subprocess.run(command, capture_output=True, text=True).stdout


# The web

def fetch(url):
    """With curl, because Python from python.org has no certificates until its owner installs them."""
    for left in (1, 0):
        r = subprocess.run(["curl", "-fsSL", "--compressed", "-m", "25", "-A", "Mozilla/5.0 (daemondex source check)", url], capture_output=True)
        if r.returncode == 0:
            return r.stdout.decode("utf-8", "replace")
        time.sleep(left)
    raise OSError(r.stderr.decode().strip() or f"curl error {r.returncode}")


def words_of(page):
    page = re.sub(r"(?is)<(script|style|svg)\b.*?</\1>", "", page)
    return html.unescape(re.sub(r"<[^>]+>", "", re.sub(r"(?i)</?(p|li|br|h\d|div|td|tr|pre|ul|ol|blockquote)\b[^>]*>", " ", page)))


QUESTION = re.compile(r"https://apple\.stackexchange\.com/q/(\d+)")


def questions(urls):
    """Stack Exchange turns scripts away from its pages, so ask its API: {address: [(month, text) of the question and each answer]}."""
    ids, out = [QUESTION.fullmatch(u)[1] for u in urls], collections.defaultdict(list)
    for chunk in (";".join(ids[i:i + 100]) for i in range(0, len(ids), 100)):
        for kind in ("", "/answers"):
            page, more = 1, True
            while more:
                answer = json.loads(fetch(f"https://api.stackexchange.com/2.3/questions/{chunk}{kind}?site=apple&pagesize=100&filter=withbody&page={page}"))
                for x in answer["items"]:
                    text = html.unescape(x.get("title", "")) + " \n " + words_of(x["body"])
                    out[f"https://apple.stackexchange.com/q/{x['question_id']}"].append((time.strftime("%Y-%m", time.gmtime(x["creation_date"])), text))
                page, more = page + 1, answer["has_more"]
    return out


def web(files, pool):
    """Check the quotes from the web. (quotes found, what is wrong)"""
    uses = collections.defaultdict(list)
    for f in files:
        for i, s in enumerate(json.loads(f.read_text())["statements"], 1):
            if s["source"].startswith("http"):
                uses[s["source"]].append((f.stem, i, s))
    for s in json.loads((ROOT / "Sources/DaemondexCore/services.json").read_text())["services"]:
        if s["source"].startswith("http"):
            uses.setdefault(s["source"], [])

    def read(url):
        try:
            return url, fetch(re.sub(r"https://github\.com/([^/]+/[^/]+)/blob/", r"https://raw.githubusercontent.com/\1/", url)), None
        except OSError as error:
            return url, "", str(error)
    asked = [u for u in uses if QUESTION.fullmatch(u)]
    pages = {u: [(None, words_of(text))] if text else error for u, text, error in pool.map(read, [u for u in uses if u not in asked])}
    try:
        posts = questions(asked)
        pages.update({u: posts.get(u, "no such question") for u in asked})
    except (OSError, ValueError, KeyError) as error:
        pages.update({u: f"Stack Exchange did not answer: {error}" for u in asked})
    found, wrong = 0, []
    for url, uses_of_it in uses.items():
        if isinstance(pages[url], str):  # not read; a site that refuses scripts is not a dead link, but its quotes are not checked either
            wrong.append(f"not read: {url} ({pages[url]}), used by {', '.join(sorted({n for n, _, _ in uses_of_it})) or 'services.json'}")
            continue
        whole = " \n ".join(t for _, t in pages[url])
        for name, i, s in uses_of_it:
            problem = verdict(whole, s, name)
            months = [m for m, t in pages[url] if m and contains(t, s["quote"])]
            if not problem and months and s["date"] not in months:
                problem = f'those words were written in {months[0]}, not {s["date"]}'
            if not problem and len(pages[url]) > 1 and not months:
                problem = "the quote joins words of different people"
            if problem:
                wrong.append(f"notes/{name}.json: statement {i}: {problem}")
            else:
                found += 1
    print(f"{len(uses)} web addresses, {sum(isinstance(p, str) for p in pages.values())} could not be read.")
    return found, wrong


def this_build():
    """The build of this Mac, or None. DAEMONDEX_BUILD stands in for it in tests."""
    if sys.platform != "darwin":
        return None
    return os.environ.get("DAEMONDEX_BUILD") or subprocess.run(["sw_vers", "-buildVersion"], capture_output=True, text=True).stdout.strip()


def self_check():
    page = "NAME foo – Foo daemon\n  foo   manages “bars”  and their\nfriends."
    assert contains(page, 'foo manages "bars" and their friends') and contains(page, "Foo daemon … friends") and not contains(page, "friends … Foo daemon") and not contains(page, "foo manages all")
    assert names_it("the Networking process", "com.apple.WebKit.Networking") and not names_it("DAS decides", "dasd")
    good = {"quote": "a b c", "basis": "man", "source": "man:foo(8)"}
    assert not statement_problems(good) and statement_problems({**good, "plain": "A b c.  "}) and statement_problems({**good, "basis": "reported"})
    assert statement_problems({**good, "basis": "system", "source": "cmd:ls /System/x; rm -r y"}), "only plutil -p and ls may run"


def main():
    self_check()
    here = this_build() in {d["macOS"]["build"] for d in datasets()}
    names = {p["name"] for d in datasets() for p in d["programs"]}
    pages = {p["name"] for p in datasets()[-1]["programs"] if "manPage" in p}
    files = sorted((ROOT / "notes").glob("*.json"))
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        results = list(pool.map(lambda f: problems(f, names, here, pages), files))
        wrong = [f"notes/{f.name}: {p}" for f, (ps, _) in zip(files, results) for p in ps]
        if wrong:
            sys.exit("\n".join(wrong))
        sources = [s["source"] for f in files for s in json.loads(f.read_text())["statements"]]
        online = sum(s.startswith("http") for s in sources)
        print(f"{len(files)} notes, {len(sources)} quotes, no problems with the format.")
        print(f"{sum(n for _, n in results)} of {len(sources) - online} quotes from manual pages and system files found word for word on this Mac." if here else
              f"SKIPPED: {len(sources) - online} quotes from manual pages and system files. This computer does not run a macOS build in data/.")
        if "--links" in sys.argv:
            found, wrong = web(files, pool)
            print(f"{found} of {online} quotes from the web found word for word.")
        else:
            print(f"SKIPPED: {online} quotes from the web. Add --links to check them.")
    if wrong:
        sys.exit("\n".join(wrong))


if __name__ == "__main__":
    main()
