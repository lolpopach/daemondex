# Decisions

- **"Background program" means a program with a launchd job.** XPC services and app extensions are extracted too, but listed and counted apart. Otherwise "every" would be open to argument.
- **One record per file, not per job.** 923 jobs start 857 programs.
- **Only services with a public meaning are counted** as protected data (`Sources/DaemondexCore/services.json`, each with its source). Others, such as `kTCCServiceLiverpool`, are shown raw.
- **Full Disk Access is counted apart.** A program that has it can reach more, but saying "may use your photos" of all of them would stretch the entitlement.
- **Names `tccd` does not know are reported, not interpreted.** `audioaccessoryd` lists `kTTCServiceBluetoothPeripheral`. It looks like a slip, but whether it has an effect is unknown.
- **Start conditions behind a feature flag are shown with the flag.** The file does not say which way it is set.
- **Manual pages are cited, not copied.** Notes are in new words, and a check refuses eight equal words in a row. For programs without a note, Apple's one-line description is quoted, at most 140 characters, with its source. `daemondex man` opens the page on your Mac.
- **The site is plain files.** A Python script with no packages writes it. There is no tracker, and search runs in the page.
- **How the notes were chosen.** `scripts/asked.py` counted names in 9,701 questions on Ask Different and in Hacker News search. The most mentioned came first, then others with a usable source, which were our own choice. 133 of the 162 are mentioned on Ask Different at least once. Ask Different was read in order of votes, which favours older questions, and counts for names that are ordinary words mean little.
- **Name.** `daemondex` was free on GitHub, npm and Homebrew on 2026-12-30.
