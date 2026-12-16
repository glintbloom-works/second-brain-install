# Second Brain installer

This repository holds only the bootstrap scripts of Second Brain, one folder per version. Second Brain itself lives in a private repository: the script asks whether you received a key file, or signs you in with the GitHub account you were invited with.

## Install v0.2.9

**Windows (PowerShell, a standard account is enough):**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((irm https://raw.githubusercontent.com/glintbloom-works/second-brain-install/main/v0.2.9/bootstrap.ps1)))"
```

**macOS / Linux (Terminal):**

```bash
curl -fsSL https://raw.githubusercontent.com/glintbloom-works/second-brain-install/main/v0.2.9/bootstrap.sh | bash
```

## Two ways in, both read-only

- **A key file you received:** answer « o » (yes), then give the path of the file. Keep it private; delete the copy you received once the installation is done.
- **Your GitHub account, invited:** accept the invitation first (e-mail, or the invitations page of the repository), answer « n » (no), then sign in with that account. On macOS and Linux, GitHub shows a code to type on https://github.com/login/device.

Your updates go through the same access. Older versions stay in their folders; a published folder never changes.
