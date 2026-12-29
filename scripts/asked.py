#!/usr/bin/env python3
"""Count how often people mention each program, so notes go to the programs people ask about.

Sources: Ask Different (Stack Exchange API, questions with process/CPU/launchd tags, title and body)
and Hacker News (Algolia search, exact name). Writes data/asked.json. Needs network; not part of the build.
"""
import concurrent.futures, gzip, json, os, pathlib, re, sys, time, urllib.parse, urllib.request

# python.org builds of Python ship without root certificates; macOS has them here.
if os.path.exists("/etc/ssl/cert.pem"):
    os.environ.setdefault("SSL_CERT_FILE", "/etc/ssl/cert.pem")
ROOT = pathlib.Path(__file__).resolve().parent.parent
TAGS = ["process", "activity-monitor", "cpu", "launchd", "performance", "memory", "daemon", "spotlight",
        "battery", "icloud", "logs", "security", "privacy", "network", "photos", "bluetooth", "audio"]


def get(url):
    req = urllib.request.Request(url, headers={"Accept-Encoding": "gzip", "User-Agent": "daemondex-survey"})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                raw = r.read()
                return json.loads(gzip.decompress(raw) if r.headers.get("Content-Encoding") == "gzip" else raw)
        except Exception as e:
            if attempt == 2:
                print("failed", url, e, file=sys.stderr)
                return {}
            time.sleep(2)


def ask_different(tag):
    items = {}
    for page in range(1, 9):
        q = urllib.parse.urlencode(dict(site="apple", tagged=tag, sort="votes", order="desc", pagesize=100, page=page, filter="withbody"))
        d = get("https://api.stackexchange.com/2.3/questions?" + q)
        for i in d.get("items", []):
            items[i["question_id"]] = (i["title"], i["body"], i["view_count"])
        if not d.get("has_more"):
            break
        time.sleep(d.get("backoff", 0.1))
    return items


def hacker_news(name):
    q = urllib.parse.urlencode({"query": f'"{name}"', "advancedSyntax": "true", "typoTolerance": "false", "hitsPerPage": 0})
    return name, get("https://hn.algolia.com/api/v1/search?" + q).get("nbHits")


def main():
    names = json.loads(pathlib.Path(sys.argv[1]).read_text())
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        questions = {}
        for d in pool.map(ask_different, TAGS):
            questions.update(d)
        hn = dict(pool.map(hacker_news, names))
    out = {}
    for n in names:
        rx = re.compile(r"(?<![\w.-])" + re.escape(n) + r"(?![\w-])")
        titles = [q for q, (t, b, v) in questions.items() if rx.search(t)]
        bodies = [q for q, (t, b, v) in questions.items() if rx.search(b)]
        views = sum(questions[q][2] for q in titles)
        if titles or bodies or hn.get(n):
            out[n] = {"ask_different_titles": len(titles), "ask_different_title_views": views,
                      "ask_different_questions": len(set(titles + bodies)), "hacker_news_items": hn.get(n)}
    result = {"questions_read": len(questions), "tags": TAGS, "date": time.strftime("%Y-%m-%d"), "programs": out}
    (ROOT / "data/asked.json").write_text(json.dumps(result, indent=1, sort_keys=True) + "\n")
    print(len(questions), "questions;", len(out), "programs mentioned")


if __name__ == "__main__":
    main()
