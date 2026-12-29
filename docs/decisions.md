# Decisions

- **"Background program" means a program with a launchd job.** XPC services and app extensions are extracted too, but listed and counted apart. Otherwise "every" would be open to argument.
- **One record per file, not per job.** 923 jobs start 857 programs.
- **Only services with a public meaning are counted** as protected data (`Sources/DaemondexCore/services.json`, each with its source). Others, such as `kTCCServiceLiverpool`, are shown raw.
- **"May be asked" is not counted.** `gamed`, `photoanalysisd`, `siriactionsd` and others list a service under `tcc.allow` and also under `tcc.allow-prompting` or `tcc.allow-or-regional-prompt`. Apple documents neither, so "without asking you" is not proven for them.
- **Turned-off jobs have their own group.** `Disabled` is the default, not the state on your Mac: something can enable the job. So the site says "turned off unless enabled", and "depends on a feature flag" where the key is conditional.
- **A statement is a quote, and our explanation stands apart.** Two rounds of rewording did not make our own sentences say exactly what their sources say, because a useful explanation adds something. Now the quote is checked by a script, and the plain words are marked as our reading.
- **The source must name the program.** A general guide about a framework says nothing certain about one program, so such sources were dropped.
- **Old reports carry their date.** One forum thread from 2016 must not read as a fact about today. The date must be the month of the quoted post.
- **A program with a manual page must have a note that cites it.** Three notes once said that a page was missing or silent when it was there.
- **The front page opens with Photos marked.** Unmarked, the first screen was a list of names, and the idea showed only after a click. With one kind marked, the headline, the yellow and the control explain each other at once. The address stays clean until the visitor picks a kind, and the marks are in the HTML, so they do not need JavaScript.
- **Full Disk Access is counted apart.** A program that has it can reach more, but saying "may use your photos" of all of them would stretch the entitlement.
- **Names `tccd` does not know are reported, not interpreted.** `audioaccessoryd` lists `kTTCServiceBluetoothPeripheral`. It looks like a slip, but whether it has an effect is unknown.
- **Start conditions behind a feature flag are shown with the flag.** The file does not say which way it is set.
- **Manual pages are quoted briefly, not copied.** A quote has at most 220 characters, one page gives at most three quotes and 340 characters, and the check enforces it. For programs without a note, Apple's one-line description is quoted, at most 140 characters, with its source. `daemondex man` opens the page on your Mac.
- **The site is plain files.** A Python script with no packages writes it. There is no tracker, and search runs in the page.
- **How the notes were chosen.** `scripts/asked.py` counted names in 9,701 questions on Ask Different and in Hacker News search. The most mentioned came first, then others with a usable source, which were our own choice. 133 of the 162 are mentioned on Ask Different at least once. Ask Different was read in order of votes, which favours older questions, and counts for names that are ordinary words mean little.
- **Name.** `daemondex` was free on GitHub, npm and Homebrew on 2026-12-30.
