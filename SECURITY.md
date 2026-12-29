# Security

daemondex reads files on the sealed system volume and runs `/bin/ps`. It has no network code, writes no files, and asks for no permission. `daemondex man` runs `/usr/bin/man`.

If you find a way to make it do more than that, or crash it with a crafted file given to `daemondex diff`, please use "Report a vulnerability" under the Security tab of the repository instead of a public issue.

A vulnerability in macOS itself belongs with Apple: https://security.apple.com
