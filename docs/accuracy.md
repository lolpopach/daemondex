# Accuracy record

Dataset 26C91, checked 2026-12-30 by the same AI that wrote it. An independent check is still missing.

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

What this cannot show: whether both readings share a misunderstanding of a job file key. The meanings follow `launchd.plist(5)`; keys it does not document are shown as written.

## Notes

**Independent check, 2026-12-30.** A different AI model compared all 219 statements of the first version with their sources: 155 supported, 61 said more than the source, 2 were wrong, 1 was not in its source. That is 64 of 219, or 29%. The author's own rereading before that had found far fewer. Three "not known" entries were also wrong, because a manual page existed.

What caused them, and what stops them now:

- **Old forum posts written as present facts** (27 of the 64). Every forum, news and research source now has a date, shown on the page and in the command. The check refuses a report without its year in the sentence.
- **Explanations added from general knowledge**, true or not, under a source that does not contain them. A statement can now cite a second source; what was found to have no source was taken out.
- **Manual pages overlooked.** The check fails if macOS has a manual page for a program and its note does not cite it.

**New sample after the corrections.** 60 of the 213 statements, chosen at random and compared with their reopened sources by the AI that wrote them:

| statements | false | more than the source |
|---|---|---|
| 60 | 1 | 7 |

That is 8 of 60, or 13%. False: the order of two log lines in the `spotlightknowledged` note. More than the source, for example: "clicks and keys" in the `WindowServer` note, where the manual page says events. All eight were corrected, but the rest of the notes were not sampled, so expect a similar share there. Please report what you find.

`python3 scripts/check_notes.py --links` opens all cited addresses. On 2026-12-30: 0 broken.
