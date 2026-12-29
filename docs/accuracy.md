# Accuracy record

Dataset 26C91, checked 2026-12-30 by the AI that wrote it. A second AI model also counted programs and access entries itself, from the job files and `codesign`, and got the same numbers. No person has checked it yet.

## Extracted facts

`python3 scripts/crosscheck.py` compares every program with `codesign`, `plutil` and the manual page folders. It shares no code with the extractor, and works out the start conditions a second time in a different language.

| run | compared | different |
|---|---|---|
| first comparison with `codesign` | 1,961 signed programs | 254 (13%) |
| after the fix | 1,975 programs, 923 job files | 0 |
| random 40, `--sample 40 --seed 20261230` | 40 programs, 19 job files | 0 |

What was wrong:

- **254 programs had one or two entitlements too many.** The Security framework's ready-made dictionary adds `com.apple.application-identifier` and `com.apple.developer.aps-environment`, copies of two keys in the file. daemondex now parses the signed data itself. No access entry was affected.
- **7 manual pages were missed**, because Apple files a few section 8 pages in the folder for section 1. One page was wrongly assigned: the app extension `Sharing` is not `sharing(8)`.
- **2 programs quoted template text** as their description. `remindd(8)` and `arkitd(8)` are blank templates.

- **Turned-off programs were listed as running.** 30 programs are turned off in every job file, and 13 depend on a feature flag. They now have their own groups.
- **Some access was not certain.** A few entries are also covered by an entitlement named after a prompt. They are named, but no longer counted: contacts went from 112 to 110, photos from 42 to 41.

What this cannot show: whether both readings share a misunderstanding of a job file key. The meanings follow `launchd.plist(5)`; keys it does not document are shown as written.

## Notes

Every statement is a quote: the exact words of its source, or the exact line of a system file. A script looks each one up. It also requires that the source names the program, and for forum posts that the quoted post was written in the month given.

| on 2026-12-30, macOS 27.3.1 (26C91) | quotes | found word for word |
|---|---|---|
| manual pages and system files on this Mac | 157 | 157 |
| web pages | 63 | 63 |
| not checked by the script | 0 | |

`python3 scripts/check_notes.py --links` repeats this. Without `--links`, or on a Mac with another build, it says which quotes it skipped. Quotation marks, dashes and line breaks are treated as equal, and "…" marks words left out.

**What this does not prove.** A quote can be exact and its source wrong or out of date. 133 statements also have a line "In plain words (our reading)". It explains terms and may rest on general knowledge, and no script can check it. If the two disagree, trust the quote, and please report it.

**Why it is built this way.** The first version said everything in its own words. Two independent checks by another AI model found that 64 of 219 statements, and after rewording 74 of 213, said more than their source or were wrong. Many were helpful explanations that the source did not contain. So the words of the source and our explanation are now kept apart. A third outside review then read every plain line and the context of every quote. It objected to 8 of 137 lines and 2 of 219 quotes; these were corrected, or removed where the line was no plainer than the quote.
