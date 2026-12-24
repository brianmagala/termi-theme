# Security

## What termi-theme does on your machine

- It runs as your user and refuses to run changing commands under sudo. It
  never asks for a password.
- It makes no network connections. The install sequence only looks like a
  download: its `termi://` addresses are not real, and nothing is fetched.
- It writes only to files in your home folder:
  - terminal settings, with a backup of the originals in
    `~/.local/state/termi-theme`;
  - its own config in `~/.config/termi-theme`;
  - on request (`prompt on`, `splash on`, `auto`), a marked block in
    `~/.bashrc` and `~/.zshrc`. On Windows this goes in your PowerShell
    profile and the PROMPT user variable instead.
- `termi-theme reset` restores the backed-up settings.
- `termi-theme doctor` shows everything it found and changed.
- The prompt shows git branch names as plain text, so a branch name crafted
  to run commands cannot do so.

## Verifying a download

Each release has a `SHA256SUMS` file listing the checksum of every file. When
a signing key is set up, `SHA256SUMS.asc` is a GPG signature of that list.

    sha256sum -c SHA256SUMS --ignore-missing
    gpg --verify SHA256SUMS.asc SHA256SUMS

## Reporting a vulnerability

Please report it privately through
[GitHub's private vulnerability reporting](https://github.com/brianmagala/termi-theme/security/advisories/new)
instead of opening a public issue. Include the version (`termi-theme --version`),
your system and the steps to reproduce it. If that page is not available, open
an issue asking for a private contact, without any details of the problem.
