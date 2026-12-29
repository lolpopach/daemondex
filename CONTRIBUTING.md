# Contributing

## Your first change: explain one program

You need Python 3.9 or later. A Mac helps, because the check can then look at the manual page.

1. Find a name without a note. `arkitd` and `sirittsd` have none, and neither do about 700 others.
2. Start the file. This also prints what is already known:

   ```sh
   python3 scripts/new_note.py sirittsd
   ```

3. Fill in one statement, in your own words:

   ```json
   {
     "program": "sirittsd",
     "statements": [
       { "text": "Prepares the voices that Siri speaks with.", "basis": "apple", "source": "https://support.apple.com/…" }
     ],
     "unknown": ["What it does when Siri is off."]
   }
   ```

   The first statement is the summary shown in lists. (This one is an example of the format, not a checked fact.)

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
| `reported` | people say so in a forum | `https://…` |

Rules that a script cannot check fully, so reviewers do:

- Say no more than the source says. Open it, and compare word by word.
- The name of a program is not a source. Neither is your memory, an AI, or a site that sells a cleaning app.
- Permission is not use. "May read contacts", never "reads your contacts", unless someone showed it.
- Do not copy. The check refuses eight or more words in a row from the manual page.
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
