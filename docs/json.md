# JSON output

`schema` is 1. New fields may appear without a new number. A field is only removed or changed together with a new number. Fields without a value are left out.

## A program: `daemondex <name | pid> --json`

| field | meaning |
|---|---|
| `schema` | 1 |
| `macOS` | `version`, `build`, `architecture` (the code-signature slice that was read) |
| `program` | the facts, see below. Missing for names without a file, such as `kernel_task` |
| `note` | the file from `notes/`: `program`, `statements`, `unknown`. A statement has `quote`, the exact words of its `source`, and `basis`; often `plain`, this project's reading of it in plain words; for forum posts and research also `date` (`2016-01`, `2016` or `undated`) and, if known, `macOS`, the version it is about. Missing if there is none |
| `running` | one entry per process: `pid`, `user`, `cpuPercent` and `residentBytes` from `ps`, `elapsed`, `path` |

### `program`

| field | meaning |
|---|---|
| `id` | lower-case, unique within a dataset; empty in this command |
| `name`, `path` | the file, with symbolic links resolved. Cryptex files are under `/System/Cryptexes/` |
| `kind` | `launchd`, `xpc` or `extension` |
| `cryptex` | true if it is in the separately updated sealed image with Safari and WebKit |
| `state` | `read`, `missing` (the job file names a file that is not there), `unreadable` (root only), `unsigned` (a script), `unsealed` (on the writable volume, not opened) |
| `signingIdentifier`, `bundle` | from the signature and Info.plist |
| `manPage` | `section`, and `line`, Apple's own one-line description if it is 140 characters or shorter. `file` only if `man <name>` does not find the page |
| `access` | `service`, a name that `tccd` knows, and `how`: `allow`, `overridable`, or `prompt` (allowed, but an entitlement named after a prompt covers it too, so macOS may ask; never counted) |
| `unrecognisedAccess` | values in the same entitlements that `tccd` does not contain |
| `entitlements` | all of them, as signed. Binary data is `base64:…` |
| `jobs` | one per job file: `label`, `file`, `domain` (`daemon`, `agent`, `angel`), `arguments`, `user`, `sessions`, `processType`, `disabled`, `limits`, `machServices`, `starts` |

`starts` has one entry per declared reason to start: `kind`, the job file `key` it comes from, `detail` in English, and `when`, the feature flag it depends on. Kinds: `kept`, `conditional`, `load`, `schedule`, `event`, `message`.

## A kind of data: `daemondex access <kind> --json`

`schema`, `macOS`, `service` (`key`, `service`, `title`, `phrase`, `source`), `programsRead`, and `programs` with `name`, `path`, `kind`, `how`.

Without a kind: `schema`, `macOS`, `programs` (how many were read), and `kinds` with `key`, `service`, `title`, and the numbers of programs `allowed`, `overridable` and `prompt`. The text output adds the first two.

## A build: `daemondex extract`

`schema`, `macOS`, `tccdServices` (every service name found in `tccd`), and `programs`, sorted by `id`. This is the format of the files in `data/`.

## A comparison: `daemondex diff <old> <new> --json`

A list of lines, the same as without `--json`. `+` added, `-` removed, `~` changed.
