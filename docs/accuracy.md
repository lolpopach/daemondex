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

Each statement was read next to its source again. "More than the source" means a detail that is plausible but not in the source.

| sample | statements | false | more than the source, or source incomplete |
|---|---|---|---|
| 40 notes, seed 20261230 | 54 | 1 | 7 (2 were only seen in the last read) |
| other 40 notes, after correcting the first set | 56 | 1 | 2 |
| last read: all 162 notes, after all corrections | 219 | 1 | 5 (including those 2) |

- False: that the description in `Dock(8)` consists only of "Dock dock goose" (it goes on), and that most tasks of `spotlightknowledged` wait for external power (3 of 8 do), and that `VTDecoderXPCService` is reported busy while a video plays (the person asking said that no video was loaded).
- More than the source, for example: sync tools in the `fseventsd` note, passphrases in the `ssh-agent` note, print jobs in the `cupsd` note, app extensions in the `pkd` note, a firm wording for `chronod` and `triald` where the researcher wrote "appears".

All were corrected, and 10 others between the samples and the last read. The last read printed every statement beside its manual page, job file or cited passage. It still found errors, so expect that a few remain, and please report them.

`python3 scripts/check_notes.py --links` opens all cited addresses. On 2026-12-30: 0 broken.
