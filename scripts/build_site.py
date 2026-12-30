#!/usr/bin/env python3
"""Build the static site from data/ and notes/ into a folder.

  python3 scripts/build_site.py                          writes _site/
  python3 scripts/build_site.py --base https://example.org/daemondex

--base is only used where a full address is required: canonical links, the sitemap and the share image.
"""
import argparse, html, json, re, shutil, urllib.parse
from common import ROOT, SERVICES, access, datasets, main_start, man_reference, may_be_asked, notes

e = lambda s: html.escape(str(s), quote=True)
REPO = "https://github.com/lolpopach/daemondex"
GROUPS = [
    ("kept", "Set to run all the time", "The job file tells launchd to keep it alive."),
    ("conditional", "Kept running on a condition", "For example restarted after a crash, or kept alive while a file exists."),
    ("load", "Started at startup or login", "Started once, as soon as launchd loads its job."),
    ("schedule", "On a schedule", "Timers and scheduled background activities."),
    ("event", "When something happens", "A notification, a device, a changed file."),
    ("message", "When another program asks", "Started when something contacts its Mach service or socket."),
    ("flag", "Depends on a feature flag", "An internal switch of macOS turns the job on or off. The file does not say which way it is set."),
    ("off", "Turned off unless enabled", "The job file says not to load it. It runs only if something on the Mac turns it on, such as a setting."),
    (None, "No start condition", "The job file does not say what starts it."),
]
BASIS = {"man": "The system says", "apple": "Apple says", "system": "Read from the system", "observed": "Observed", "research": "Research", "reported": "Reported"}
MONTHS = "January February March April May June July August September October November December".split()
MARKED = "photos"  # the kind that is marked when the page opens


def page(path, title, description, body, base, *, index=True, script=False, marked=False):
    up = "../" * path.count("/")
    url = f"{base}/{urllib.parse.quote(path)}"
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{e(title)}</title>
<meta name="description" content="{e(description)}">
{'' if index else '<meta name="robots" content="noindex">' + chr(10)}<link rel="canonical" href="{e(url)}">
<meta property="og:type" content="website">
<meta property="og:title" content="{e(title)}">
<meta property="og:description" content="{e(description)}">
<meta property="og:url" content="{e(url)}">
<meta property="og:image" content="{e(base)}/og.png">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta property="og:image:alt" content="A page of small names, the background programs of macOS, with the ones that may use your photo library marked in yellow.">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" href="{up}icon.svg" type="image/svg+xml">
<link rel="preload" href="{up}archivo.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="{up}style.css">
{"<script>document.documentElement.className = 'js'</script>" + chr(10) if script else ""}</head>
<body{' class="filtering"' if marked else ''}>
<a class="skip" href="#main">Skip to content</a>
<header class="top"><a class="home" href="{up or './'}">daemondex</a><nav aria-label="Site"><a href="{up}method/">How it is known</a> <a href="{REPO}">Source</a></nav></header>
{body}
<footer>{FOOT}</footer>
{f'<script src="{up}app.js" type="module"></script>' if script else ''}
</body>
</html>
"""


def age(s):
    """", January 2016, about macOS 10.11, an older version" for a source with a date."""
    out = ""
    if date := s.get("date"):
        out += ", " + (f"{MONTHS[int(date[5:]) - 1]} {date[:4]}" if re.fullmatch(r"\d{4}-\d\d", date) else date)
    if about := s.get("macOS"):
        out += f", about macOS {about}" + (", an older version" if old(s) else "")
    return e(out)


def man_command(name):
    """`man name`, or with the path for the few pages that Apple filed where man does not look."""
    return "man " + FILED.get(name, name)


def source_html(source, up):
    man = man_reference(source)
    if man:
        return f"Apple's manual page <code>{e(man[0])}({man[1]})</code>. Read it with <code>{e(man_command(man[0]))}</code>"
    if source.startswith("cmd:"):
        return f"<code>{e(source[4:])}</code>"
    host = urllib.parse.urlparse(source).netloc.removeprefix("www.")
    return f'<a href="{e(source)}" rel="noopener">{e(host)}</a>'


def old(s):
    """Whether a source is about an earlier macOS than this one."""
    return "macOS" in s and int(s["macOS"].split(" to ")[-1].split(".")[0]) < NOW


def line_of(s):
    """A statement for lists: the plain words if there are any, else the quote."""
    return s.get("plain", f'“{s["quote"]}”') + (f' (Seen in macOS {s["macOS"]}.)' if old(s) else "")


def about(program, note):
    """One line on what it does, and never a guess."""
    if note:
        return line_of(note["statements"][0])
    line = program.get("manPage", {}).get("line")
    return f"Apple's manual page: “{line}”." if line else ""


def kinds_nav(counts, up, current=None):
    items = "".join(
        f'<li><a href="{up}access/{s["key"]}/" data-k="{s["key"]}" data-t="{e(s["title"])}" data-p="{e(s["phrase"])}"'
        f'{" class=on aria-current=page" if s["key"] == current else ""}>{e(s["title"])} <small>{counts[s["key"]]}</small></a></li>'
        for s in sorted(SERVICES, key=lambda s: -counts[s["key"]]) if counts[s["key"]])
    return f'<ul class="kinds" aria-label="Kinds of protected data and abilities">{items}</ul>'


def more_words(p, note):
    """Words the search should find a program by, beyond its name and first line: the quotes and the other statements."""
    said = [t for i, s in enumerate((note or {}).get("statements", [])) for t in (s["quote"] if "plain" in s or i else "", s.get("plain", "") if i else "") if t]
    if any(s["basis"] == "reported" and re.search(r"CPU|\d%", s["quote"]) for s in (note or {}).get("statements", [])):
        said.append("high cpu usage")
    return " ".join(said)


def name_link(p, note, up, describe):
    keys = [s["key"] for s, _ in access(p)]
    n = len(keys)
    weight = 0 if n == 0 else 1 if n == 1 else 2 if n <= 3 else 3 if n <= 6 else 4
    attrs = (f' class="w{weight}"' if weight else "") + (f' data-a="{" ".join(keys)}"' if keys else "")
    if describe and MARKED in keys:
        attrs = attrs.replace(' class="', ' class="hit ')
    text, more = (about(p, note), more_words(p, note)) if describe else ("", "")
    return (f'<a href="{up}p/{urllib.parse.quote(p["id"])}/"{attrs}' + (f' data-d="{e(text)}"' if text else "") + (f' data-s="{e(more)}"' if more else "")
            + f'>{e(p["name"])}{"<span class=vh>, marked</span>" if describe and MARKED in keys else ""}</a>')


def front(d, N, counts, base):
    launchd = [p for p in d["programs"] if p["kind"] == "launchd"]
    helpers = [p for p in d["programs"] if p["kind"] != "launchd"]
    by_name = lambda p: p["name"].lower()
    groups = ""
    for key, title, text in GROUPS:
        members = sorted((p for p in launchd if main_start(p) == key), key=by_name)
        if members:
            groups += (f'<section class="group"><div><h2>{title}</h2><p>{len(members)}. {text}</p></div><p class="names">'
                       + "\n".join(name_link(p, N.get(p["name"]), "", True) for p in members) + "</p></section>\n")
    extra = "\n".join(name_link(p, None, "", False) for p in sorted(helpers, key=by_name))
    nofile = [n for n in N if n not in {p["name"] for p in d["programs"]}]
    links = "\n".join(f'<a href="p/{n.lower()}/" data-d="{e(line_of(N[n]["statements"][0]))}">{e(n)}</a>' for n in nofile)
    assert sum(len([p for p in launchd if main_start(p) == key]) for key, _, _ in GROUPS) == len(launchd), "a program is in no group"
    off, flag = (sum(main_start(p) == k for p in launchd) for k in ("off", "flag"))
    plain = f"macOS has job files for {len(launchd)} background programs."
    also = f"{plain[:-1]}. {off} of them are turned off unless something enables them, and {flag} depend on a feature flag. The heavier the name, the more kinds of protected data or abilities it may use without asking you."
    mark = next(s for s in SERVICES if s["key"] == MARKED)
    title, note = f'{counts[MARKED]} of {len(launchd)} background programs may use {mark["phrase"]} without asking you.', "They are marked in yellow. Apple's signature on them already says yes, so macOS does not ask. That is permission, not proof that they use it. Pick another kind below, or search."
    data = {"@context": "https://schema.org", "@type": "Dataset", "name": "daemondex: the background programs of macOS", "url": base + "/", "license": "https://opensource.org/license/mit",
            "description": f"What starts each of {len(launchd)} background programs in macOS {d['macOS']['version']} ({d['macOS']['build']}), and which protected data its code signature lets it use.",
            "distribution": [{"@type": "DataDownload", "encodingFormat": "application/json", "contentUrl": f"{base}/data/{d['macOS']['build']}.json"}]}
    body = f"""<div class="lead"><h1 id="title" aria-live="polite" data-plain="{plain}">{title}</h1>
<p id="also" aria-live="polite">{note}</p></div>
<main id="main">
<div class="tools"><input id="q" type="search" placeholder="Find a name, or “photos”" aria-label="Find a program by name or by what it does" autocomplete="off" autocapitalize="off" spellcheck="false">
<div class="pick">{kinds_nav(counts, "", MARKED)}<button type="button" id="all" aria-expanded="false" hidden>All {sum(counts[s["key"]] > 0 for s in SERVICES)} kinds</button></div></div>
<p class="what">{also}</p>
{groups}<section class="group aside"><div><h2>Not started by a job file here</h2><p>Names you may see in Activity Monitor all the same.</p></div><p class="names">{links}</p></section>
<details class="group"><summary>And {len(helpers):,} XPC services and app extensions</summary><p class="names">{extra}</p></details>
</main>
<div class="reader" aria-hidden="true"><b></b><i></i><span></span></div>
<script type="application/ld+json">{json.dumps(data).replace("<", chr(92) + "u003c")}</script>"""
    return page("", f"The {len(launchd)} background programs of macOS, explained from the system itself",
                f"What each of the {len(launchd)} background programs in macOS {d['macOS']['version']} does, what starts it, and what it may access without asking you. Every statement quotes its source.",
                body, base, script=True, marked=True)


def statement_html(s, up, first=False):
    """The plain words, marked as ours, then the words of the source."""
    label = "" if s["basis"] == "reported" else BASIS[s["basis"]] + ": "
    big = ' class="say"' if first else ""
    quote = f'<code>{e(s["quote"])}</code>' if s["basis"] == "system" else f'“{e(s["quote"])}”'
    quote = f'<p{"" if "plain" in s else big}>{quote}<span class="src">{label}{source_html(s["source"], up)}{age(s)}</span></p>'
    ours = f'<p{big}>{e(s["plain"])}<span class="src">In plain words (our reading)</span></p>' if "plain" in s else ""
    return f'<div class="told">{ours}{quote}</div>'


def row(title, inner):
    return f'<section class="row"><h2>{title}</h2><div>{inner}</div></section>'


def said_and_unknown(note, up):
    said = [s for s in (note or {}).get("statements", []) if s["basis"] == "reported"]
    return ((row("Reported by people, not verified", "".join(statement_html(s, up) for s in said)) if said else "")
            + (row("Not known", "".join(f'<p class="unknown">{e(u)}</p>' for u in note["unknown"])) if (note or {}).get("unknown") else ""))


def told(note, up):
    return "".join(statement_html(s, up, i == 0) for i, s in enumerate(s for s in (note or {}).get("statements", []) if s["basis"] != "reported"))


def program_page(p, note, d, base):
    path, up = f"p/{p['id']}/", "../../"
    may = access(p)
    raw = [a["service"] for a in p["access"] if a["service"] not in {s["service"] for s in SERVICES}]
    out = [f'<main id="main" class="page"><h1>{e(p["name"])}</h1><p class="where"><code>{e(p["path"])}</code></p>']
    edit = f"{REPO}/edit/main/notes/{urllib.parse.quote(p['name'])}.json" if note else f"{REPO}/blob/main/CONTRIBUTING.md"
    if note:
        out.append(row("What it does", told(note, up)))
    else:
        line = p.get("manPage", {}).get("line")
        inner = (f'<p class="say">“{e(line)}”<span class="src">That is all its one-line description says. {source_html("man:%s(%s)" % (p["name"], p["manPage"]["section"]), up)}</span></p>' if line else "")
        out.append(row("What it does", inner + f'<p class="unknown">{"No fuller explanation with a source yet." if line else "Unknown. Nobody has written an explanation with a source yet."} <a href="{edit}">Add one</a>, it is one small text file.</p>'))
    if p["kind"] == "launchd":
        inner = ""
        for j in p["jobs"]:
            who = {"daemon": "launch daemon, one for the whole Mac", "agent": "launch agent, one for each logged-in session it applies to", "angel": "launch angel"}[j["domain"]]
            inner += f'<h3>{e(j["label"])}</h3><p class="soft">A {who}.'
            if j["domain"] == "daemon" and j.get("user"):
                inner += f' Runs as <code>{e(j["user"])}</code>.'
            if j["sessions"]:
                inner += f' Sessions: {e(", ".join(j["sessions"]))}.'
            if j.get("disabled"):
                inner += f' Turned off in its job file{"" if j["disabled"] == "yes" else " " + e(j["disabled"])}.'
            inner += "</p>"
            if j["arguments"]:
                inner += f'<p class="soft">Runs with <code>{e(" ".join(j["arguments"]))}</code></p>'
            items = [f'<li>{e(s["detail"])}{" <span class=soft>Only if " + e(s["when"]) + ".</span>" if s.get("when") else ""}</li>' for s in j["starts"]]
            inner += (f'<ul>{"".join(items[:12])}</ul>' if items else "<p>Its job file names no start condition.</p>")
            if len(items) > 12:
                inner += f'<details><summary>{len(items) - 12} more</summary><ul>{"".join(items[12:])}</ul></details>'
            if j["machServices"]:
                inner += f'<details><summary>{len(j["machServices"])} Mach service{"s" if len(j["machServices"]) > 1 else ""}</summary><ul>{"".join(f"<li><code>{e(m)}</code></li>" for m in j["machServices"])}</ul></details>'
            if j["limits"]:
                inner += f'<p class="soft">Limited by {e("; ".join(j["limits"]))}</p>'
            inner += f'<span class="src">Read from <code>{e(j["file"])}</code></span>'
        starts = row("What starts it", inner)
    else:
        b = p.get("bundle", {})
        text = ("It is an XPC service. launchd starts it when a program that is allowed to use it connects to it." if p["kind"] == "xpc"
                else "It is an app extension" + (f' for <code>{e(b["extensionPoint"])}</code>' if b.get("extensionPoint") else "") + ". The system starts it when something uses that kind of extension.")
        starts = row("What starts it", f'<p>{text}</p>' + (f'<span class="src">Bundle identifier <code>{e(b["identifier"])}</code></span>' if b.get("identifier") else ""))

    state = {"missing": "The job file names a program that this build does not contain.", "unreadable": "Unknown. Only the root user can read this file, and daemondex does not run as root.",
             "unsigned": "Nothing of its own. It is a script with no code signature of its own to carry permissions.",
             "unsealed": "Not read. The file is on the writable volume, outside the sealed system."}.get(p["state"])
    if state:
        inner = f"<p>{state}</p>"
    else:
        items = "".join(f'<li><a href="{up}access/{s["key"]}/"><mark>{e(s["title"])}</mark></a> {e(s["phrase"])}{" <span class=soft>(macOS can override this one)</span>" if how == "overridable" else ""}</li>' for s, how in may)
        items += "".join(f'<li>{e(s["title"])} <span class="soft">Not counted: a second entitlement covers it whose name speaks of a prompt, so macOS may ask you.</span></li>' for s in may_be_asked(p))
        items += "".join(f'<li><code>{e(r)}</code> <span class="soft">no public explanation found</span></li>' for r in raw)
        inner = f"<ul>{items}</ul><p>{'Its code signature pre-approves these, so macOS does not ask you first. That is permission, not proof that it uses them.' if may else 'Nothing here is certain to be used without a question.' if may_be_asked(p) else 'These are entries of its code signature.'}</p>" if items else "<p>Its code signature pre-approves no protected data or ability. It can still reach data through other programs, or through other kinds of permission.</p>"
        if p["unrecognisedAccess"]:
            inner += f'<p class="soft">It also lists <code>{e(", ".join(p["unrecognisedAccess"]))}</code>, a name that does not appear in this build\'s privacy system, <code>tccd</code>. What that does is unknown.</p>'
        inner += f'<span class="src">Read from its entitlements. <a href="{up}method/#entitlements">What that means</a></span>'
    out += [row("What it may access without asking you", inner), said_and_unknown(note, up), starts]

    if p["entitlements"]:
        out.append(row("Everything it is entitled to", f'<details><summary>{len(p["entitlements"])} entitlements</summary><pre>{e(json.dumps(p["entitlements"], indent=1, sort_keys=True))}</pre></details>'))
    q = re.sub(r"([ ()&'])", r"\\\1", p["path"])
    commands = f"daemondex {p['name'] if ' ' not in p['name'] else chr(39) + p['name'] + chr(39)}\ncodesign -d --entitlements - {q}"
    commands += "".join(f"\nplutil -p {j['file']}" for j in p["jobs"]) + (f"\n{man_command(p['name'])}" if "manPage" in p else "")
    out.append(row("Check it yourself", f"<pre>{e(commands)}</pre>"))
    if note:
        out.append(row("Wrong or incomplete?", f'<p><a href="{edit}">Edit this text</a>. It is one small file, and every statement needs the words of a source.</p>'))
    out.append("</main>")

    description = about(p, note) or f"{p['name']} is a background program in macOS."
    if may:
        description += f" May use without asking: {', '.join(s['title'] for s, _ in may)}."
    if len(description) > 300:
        description = description[:297].rsplit(" ", 1)[0] + "…"
    titles = f"{p['name']} on macOS: what it does and what it may access"
    return path, page(path, titles, description, "\n".join(out), base, index=p["kind"] == "launchd" or bool(note))


def access_page(s, d, N, counts, base):
    path, up = f"access/{s['key']}/", "../../"
    rows = {True: "", False: ""}
    hits = [(p, how) for p in sorted(d["programs"], key=lambda p: p["name"].lower()) for t, how in access(p) if t is s]
    for p, how in hits:
        rows[p["kind"] == "launchd"] += (f'<tr><td><a href="{up}p/{urllib.parse.quote(p["id"])}/">{e(p["name"])}</a></td><td>{e(about(p, N.get(p["name"]))) or "<span class=soft>No sourced description yet.</span>"}'
                                       + (" <span class=soft>macOS can override this one.</span>" if how == "overridable" else "") + "</td></tr>")
    asked = [p for p in d["programs"] if s in may_be_asked(p) and p["kind"] == "launchd"]
    asks = (f'<p class="where">Not counted, because a second entitlement speaks of a prompt, so macOS may ask you: ' + ", ".join(f'<a href="{up}p/{urllib.parse.quote(p["id"])}/">{e(p["name"])}</a>' for p in asked) + ".</p>") if asked else ""
    total, n = sum(p["kind"] == "launchd" for p in d["programs"]), counts[s["key"]]
    title = f"{n} of {total} background programs may use {s['phrase']} without asking you."
    source = f'<a href="{e(s["source"])}">Apple\'s documentation</a>' if s["source"].startswith("http") else e(s["source"])
    full = "" if s["key"] == "full-disk" else f' Programs with <a href="../full-disk/">Full Disk Access</a> are counted there, not here.'
    body = f"""<main id="main" class="page"><h1>{e(title)}</h1>
<p class="where">Their code signature pre-approves it. That is permission, not proof of use, and it is not the only way to reach this data. <a href="../../method/#entitlements">What this means exactly</a>.{full}</p>
{kinds_nav(counts, up, s["key"])}
<table class="list"><tbody>{rows[True]}</tbody></table>
{asks}{'<h2>XPC services and app extensions</h2><table class="list"><tbody>' + rows[False] + '</tbody></table>' if rows[False] else ''}
<p class="where">{e(s["title"])} is <code>{s["service"]}</code> inside macOS. Its meaning here comes from {source}. <a href="../../?access={s['key']}">See them on the full page</a>.</p></main>"""
    return path, page(path, f"Which macOS background programs may use {s['phrase']}?", f"{title} The list, from the entitlements in macOS {d['macOS']['version']}.", body, base)


def method_page(d, counts, N, base):
    launchd = [p for p in d["programs"] if p["kind"] == "launchd"]
    some = sum(bool(access(p)) for p in launchd)
    body = (ROOT / "site/method.html").read_text()
    values = dict(total=len(launchd), some=some, share=round(100 * some / len(launchd)), helpers=f"{len(d['programs']) - len(launchd):,}", notes=len(N),
                  man=sum("manPage" in p for p in launchd), jobs=sum(len(p["jobs"]) for p in launchd), version=d["macOS"]["version"], build=d["macOS"]["build"], repo=REPO,
                  unreadable=sum(p["state"] == "unreadable" for p in launchd), names=len({p["name"] for p in launchd}), missing=sum(p["state"] == "missing" for p in launchd),
                  off=sum(main_start(p) == "off" for p in launchd), flag=sum(main_start(p) == "flag" for p in launchd), asked=sum(bool(may_be_asked(p)) for p in launchd))
    values["found"] = sum(len(n["statements"]) for n in N.values())  # check_notes.py --links fails unless all are found
    body = re.sub(r"\{(\w+)\}", lambda m: str(values[m[1]]), body)
    return "method/", page("method/", "How daemondex knows what it says", "Where every fact comes from, what an entitlement does and does not prove, and what is still unknown.", body, base)


def main():
    global FOOT, NOW, FILED
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", default=str(ROOT / "_site"))
    ap.add_argument("--base", default="https://lolpopach.github.io/daemondex")
    args = ap.parse_args()
    base, out = args.base.rstrip("/"), ROOT / args.out
    d, N = datasets()[-1], notes()
    NOW = int(d["macOS"]["version"].split(".")[0])
    FILED = {p["name"]: p["manPage"]["file"] for p in d["programs"] if p.get("manPage", {}).get("file")}
    names = {p["name"] for p in d["programs"]}
    launchd = [p for p in d["programs"] if p["kind"] == "launchd"]
    counts = {s["key"]: sum(any(t is s for t, _ in access(p)) for p in launchd) for s in SERVICES}
    FOOT = (f'<p>Read from macOS {d["macOS"]["version"]} ({d["macOS"]["build"]}). Entitlements say what a program is allowed to do, not what it does. '
            f'Not affiliated with Apple. Its names, entitlements and quoted lines remain its own, other quotes their authors\'. No trackers, no cookies.</p><p><a href="{REPO}">Source, data and corrections</a></p>')

    if out.exists():
        if not (out / "style.css").exists() and any(out.iterdir()):
            raise SystemExit(f"{out} is not an earlier build of this site; not touching it")
        shutil.rmtree(out)
    out.mkdir(parents=True)
    pages = {"": front(d, N, counts, base)}
    for p in d["programs"]:
        path, text = program_page(p, N.get(p["name"]), d, base)
        assert path not in pages, path
        pages[path] = text
    for name, note in N.items():  # names people see that are not files, such as kernel_task
        if name not in names:
            path = f"p/{name.lower()}/"
            body = (f'<main id="main" class="page"><h1>{e(name)}</h1><p class="where">No job file on the sealed system volume names this program, so there are no extracted facts to show.</p>'
                    + row("What it does", told(note, "../../")) + said_and_unknown(note, "../../") + "</main>")
            pages[path] = page(path, f"{name} on macOS: what it is", line_of(note["statements"][0]), body, base)
    for s in SERVICES:
        if any(t is s for p in d["programs"] for t, _ in access(p)):  # also a kind that only an XPC service has: its page links here
            path, text = access_page(s, d, N, counts, base)
            pages[path] = text
    path, text = method_page(d, counts, N, base)
    pages[path] = text
    for path, text in pages.items():
        for link in re.findall(r'href="((?:\.\./)*(?:p|access|method)/[^"#?]*)', text):
            target = urllib.parse.unquote(urllib.parse.urljoin(path, link).lstrip("./"))
            assert target in pages, f"{path} links to {link}, which is not a page"
        (out / path).mkdir(parents=True, exist_ok=True)
        (out / path / "index.html").write_text(text)
    (out / "404.html").write_text(page("404.html", "Not found: daemondex", "No such page.", f'<main id="main" class="page"><h1>No program by that name here.</h1><p class="where"><a href="{e(base)}/">Search all of them</a></p></main>', base, index=False)
                                  .replace('href="', f'href="{base}/').replace(f'href="{base}/http', 'href="http').replace(f'href="{base}/#', 'href="#').replace(f'href="{base}/./"', f'href="{base}/"'))
    for f in ("style.css", "app.js", "archivo.woff2", "archivo-OFL.txt", "icon.svg", "og.png"):
        if (ROOT / "site" / f).exists():
            shutil.copy(ROOT / "site" / f, out / f)
    (out / "data").mkdir()
    shutil.copy(ROOT / f"data/{d['macOS']['build']}.json", out / "data")
    listed = [p for p, t in pages.items() if 'content="noindex"' not in t]
    (out / "sitemap.xml").write_text('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
                                     + "".join(f"<url><loc>{e(base)}/{e(urllib.parse.quote(p))}</loc></url>\n" for p in listed) + "</urlset>\n")
    (out / "robots.txt").write_text(f"User-agent: *\nAllow: /\nSitemap: {base}/sitemap.xml\n")
    print(f"{len(pages)} pages, {len(N)} with notes, in {out}")


if __name__ == "__main__":
    main()
