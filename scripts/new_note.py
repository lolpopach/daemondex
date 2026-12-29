#!/usr/bin/env python3
"""Start a note for one program: writes notes/<name>.json for you to fill in, and prints what is already known.

  python3 scripts/new_note.py remindd
"""
import json, sys
from common import ROOT, access, datasets


def main():
    if len(sys.argv) != 2 or sys.argv[1].startswith("-"):
        sys.exit(__doc__.strip())
    wanted = sys.argv[1].lower()
    program = next((p for p in datasets()[-1]["programs"] if p["name"].lower() == wanted or p["id"] == wanted), None)
    if not program:
        sys.exit(f"No program called {sys.argv[1]} in {datasets()[-1]['macOS']['build']}.json. Names are listed on the front page of the site.")
    name = program["name"]
    path = ROOT / "notes" / f"{name}.json"
    if path.exists():
        sys.exit(f"notes/{name}.json exists already. Edit that file.")
    page = program.get("manPage")
    statement = ({"text": "", "basis": "man", "source": f"man:{name}({page['section']})"} if page
                 else {"text": "", "basis": "apple", "source": "https://"})
    path.write_text(json.dumps({"program": name, "statements": [statement], "unknown": [""]}, indent=2, ensure_ascii=False) + "\n")
    print(f"Wrote notes/{name}.json. Fill in \"text\" with your own words, and delete \"unknown\" if nothing is missing.\n\nWhat is known already:")
    print(f"  file       {program['path']}")
    for j in program["jobs"]:
        print(f"  job        {j['file']}")
        for s in j["starts"][:5]:
            print(f"  started    {s['detail']}")
    print(f"  may use    {', '.join(s['title'] for s, _ in access(program)) or 'nothing listed'}")
    print(f"  manual     {'man ' + name if page else 'none'}")
    print("\nThen run: python3 scripts/check_notes.py")


if __name__ == "__main__":
    main()
