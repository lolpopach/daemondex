# daemondex

Every background program macOS ships with a launchd job: what it does, what starts it, and what it may access without asking you, read from the system itself.

![daemondex mediaanalysisd: what it does and the source of each statement, what starts it, what it may access, and whether it is running](docs/demo.svg)

You see `mediaanalysisd` in Activity Monitor and want to know what it is. Here every statement quotes its source, our explanation in plain words is marked as ours, and what nobody has documented is marked as unknown.

## Install

macOS 13 or later and Apple's Command Line Tools. No other dependencies. Only macOS 27.3.1 on Apple silicon has been tested.

```sh
git clone https://github.com/lolpopach/daemondex && cd daemondex
swift build -c release
.build/release/daemondex mediaanalysisd
```

With Homebrew, once version 0.1.0 is released (**these lines do not work before that**, and the formula has not been tried with a real release):

```sh
brew tap lolpopach/daemondex https://github.com/lolpopach/daemondex
brew install lolpopach/daemondex/daemondex
```

## Use

**What is this, and is it running now?** A name or a process id:

```sh
daemondex duetexpertd
daemondex 412
```

**Which programs may use my photos without asking me?**

```sh
daemondex access photos
```

`daemondex access` lists all the kinds, with counts.

**What changed between two macOS builds?** Every fact about a build, as sorted JSON:

```sh
daemondex extract > before.json      # update macOS, then:
daemondex extract > after.json
daemondex diff before.json after.json
```

`--json` works everywhere and is described in [docs/json.md](docs/json.md). `daemondex man <name>` opens Apple's manual page. Exit status: 0 found, 1 not found or not readable, 2 wrong usage.

**The website** shows all of them on one page, with a page for each:

```sh
python3 scripts/build_site.py && python3 -m http.server -d _site 8000
```

**The tests**, about a minute, with Python 3 and the Command Line Tools:

```sh
scripts/test.sh
```

## How it works

launchd starts background programs from job files in `/System/Library`. daemondex reads those files, then each program's code signature. A signature by Apple can carry the entitlement `com.apple.private.tcc.allow` with a list of data types; `tccd`, the program behind macOS's permission prompts, then grants them without a prompt. This was [described by Adam Chester](https://blog.xpnsec.com/bypassing-macos-privacy-controls/), and `tccd` contains the log message for it.

Only the sealed system volume is read, so nothing about your Mac enters the data, and a test enforces it. There is no network code. The tool changes nothing and needs no password.

What a program *does* cannot be read from a file. That part is 162 short notes in [notes/](notes), chosen from the names people mention in 9,701 questions on Ask Different ([data/asked.json](data/asked.json)). Each statement is a short quote, marked as what the system says, what Apple says, what a named researcher found, or what somebody reported and when. A line "In plain words (our reading)" explains it where that helps.

## In macOS 27.3.1 (26C91)

| | |
|---|---|
| program files named by launchd job files | 857 (854 names), from 923 job files |
| of these, turned off in every job file | 30 |
| on or off by a feature flag / not on the disk | 13 / 5 |
| XPC services and app extensions, listed apart | 1,118 |
| launchd programs with a manual page | 511 |
| pre-approved for at least one kind of protected data or ability | 301, of which 2 are turned off |
| for contacts / photos / Full Disk Access | 110 / 41 / 62 |

Abilities are things like sending input or using Bluetooth. Some of these entitlements are in a form that macOS [can override](site/method.html); the lists mark them. Programs that also carry an entitlement named after a prompt, such as `photoanalysisd` for contacts, are named but not counted, because macOS may ask. `python3 scripts/check_data.py` prints the numbers in the table. `python3 scripts/crosscheck.py` compares all 1,975 programs with the output of Apple's `codesign` and `plutil`: 0 differ. `python3 scripts/check_notes.py --links` looks up all 219 quotes in their sources: 219 found word for word. The 137 lines in plain words cannot be checked that way; [what this proves and what not](docs/accuracy.md).

## Limits

- Allowed is not the same as does. Entitlements say nothing about whether a program uses the data or sends it anywhere.
- An empty access list is not proof of no access. Programs also ask other programs, run as root, or hold permissions not covered here, such as location.
- 86 of the 120 names most often mentioned on Ask Different have a note; among the missing are `netbiosd` and `launchservicesd`.
- One build so far. `diff` is tested with made-up data, not yet with two real builds.
- `/Library/Apple`, where macOS keeps parts it updates separately (some XProtect scanners, `usbmuxd`), is on the writable volume and not included.
- `cupsd` can only be read by root, so its access is unknown.
- 704 of the 857 have no note. They show the extracted facts, and Apple's one-line description if there is one.
- CPU and memory come from `ps` and differ from Activity Monitor.

## Compared with

- **[entdb](https://chichou.github.io/entdb/)** and **[J's Entitlement Database](https://newosxbook.com/ent.jl)** cover the entitlements of every binary, entdb over many iOS and macOS versions. Better for research into entitlements. They do not explain programs or what starts them.
- **[The Eclectic Light Company](https://eclecticlight.co/)** explains far more, in articles. Several notes here rest on it.
- **[The Apple Wiki](https://theapplewiki.com/wiki/Services)** has a partial table of launchd services.
- **[mac-os-debloat](https://github.com/OleksandrKrupko/mac-os-debloat)** turns services off. daemondex does not, and gives no advice to do so.
- **`man`, `launchctl print` and `codesign -d --entitlements -`** are where most of this comes from. Use them to check it.

## Contributing

Pick a program that has no explanation, and quote one sentence from a source: [CONTRIBUTING.md](CONTRIBUTING.md). It takes about ten minutes.

Built with AI help (Claude). Not affiliated with Apple. The MIT license covers the code, our own words in the notes, and the compilation. Program names, entitlements and lines quoted from macOS in `data/` and `notes/` remain Apple's, and other quotes remain their authors'. The website's font, Archivo, is under the [OFL](site/archivo-OFL.txt).
