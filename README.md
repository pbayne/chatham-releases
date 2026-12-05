# Chatham

Meeting notes that stay on your Mac. Chatham records your calls, transcribes them on your Mac, and writes the notes: decisions, owners and follow-ups. No meeting bot joins the call.

**Website:** https://pbayne.github.io/chatham-releases/

## Install

[**Download Chatham.dmg**](https://github.com/pbayne/chatham-releases/releases/latest/download/Chatham.dmg) (Apple Silicon, macOS 13 or later). Open it and drag Chatham to Applications. It's signed with a Developer ID and notarized by Apple, so it opens normally with no right-click step.

Or install from Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/pbayne/chatham-releases/main/install.sh | bash
```

The script checks that the download is signed by Developer ID `PATRICK BAYNE (ZC82BDKRZF)` and notarized by Apple before installing, and it won't interrupt a recording. Options go before `bash`: `VERSION=0.98.0`, `WHISPER=0` (skip the 600 MB speech model), `OLLAMA=1` (local summaries), `LAUNCH=0`, `DRY_RUN=1`.

Installed copies update themselves (Chatham → Check for Updates…). Release notes are on the [Releases](https://github.com/pbayne/chatham-releases/releases) page.

Copyright © 2026 Gilded Phoenix LLC. The app's source is private; open-source notices are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and in the app under Settings → About.
