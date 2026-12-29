# Contributing

## Your first change: explain one program

You need Python 3.9 or later. A Mac helps, because the check can then look at the manual page.

1. Find a name without a note. `arkitd` and `sirittsd` have none, and neither do about 700 others.
2. Start the file. This also prints what is already known:

   ```sh
   python3 scripts/new_note.py sirittsd
   ```

3. Fill in one statement: the exact words of a source, and if they are technical, the same in plain words. This is `notes/pboard.json`:

   ```json
   {
     "program": "pboard",
     "statements": [
       { "quote": "pboard provides pasteboard services.",
         "plain": "Provides the pasteboard, also called the clipboard, which holds what you copy.",
         "basis": "man", "source": "man:pboard(8)" }
     ]
   }
   ```

   The first statement is the summary shown in lists. If something important is not documented, say so in a list called `unknown`.

4. Check it, and open a pull request:

   ```sh
   python3 scripts/check_notes.py
   ```

## What counts as a source

| basis | use it for | source |
|---|---|---|
| `man` | Apple's manual page says so | `man:name(8)` |
| `apple` | Apple's documentation, support pages, security guide | `https://….apple.com/…` |
| `system` | a file on the system shows it | `cmd:plutil -p /System/…` |
| `observed` | you watched it, and the command lets others repeat it | `cmd:…` |
| `research` | a named author examined it and published how | `https://…` |
| `reported` | somebody says so in a forum or the news | `https://…` |

`research` and `reported` also need a `date`, and `macOS` if the source says which version it is about:

```json
{ "quote": "In my case it seemed to be the Wacom tablet driver.", "basis": "reported",
  "source": "https://apple.stackexchange.com/q/221091", "date": "2016-03" }
```

The check looks up every quote in its source (`--links` for web pages), and the source must name the program. Use "…" where you leave words out. Keep quotes short: one sentence, at most 220 characters.

Rules that a script cannot check, so reviewers do:

- `plain` explains the quote. It may explain terms, but it may not add a fact about what the program does. Leave it out if the quote is plain enough.
- Do not cut a quote so that it says something else.
- The name of a program is not a source. Neither is your memory, an AI, or a site that sells a cleaning app.
- Permission is not use. "May read contacts", never "reads your contacts", unless someone showed it.
- No advice to turn things off.
- If nobody knows, write what is missing under `unknown`. That is a useful contribution.

Correcting a wrong note is as welcome as a new one.

## Add a macOS build

On a Mac running that build:

```sh
scripts/add_build.sh
```

It writes `data/<build>.json`, checks it, compares it with Apple's own tools, and prints what changed since the last build.

## Change the code

`scripts/test.sh` runs every check in about 20 seconds after the first build. `Sources/DaemondexCore/Launchd.swift` turns job files into facts and touches nothing, so a fixture in `Tests/` is enough to test it. No new dependencies, please.
