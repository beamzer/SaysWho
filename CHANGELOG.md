# Changelog

Versions follow [Semantic Versioning](https://semver.org). The section of a version becomes its release notes.

## 1.1.0

- The play button at the bottom left and the space bar now play on through the recording, and the list follows the turn you hear. The play button of a single turn still stops at the end of that turn.
- New **Expand All** switch above the list shows the full text of all turns.
- Fixed: a fragment started while something else was playing could fail to play or stop at the wrong moment.
- Fixed: the play button now returns to "play" at the end of the recording.

## 1.0.1

- The downloadable app now has the current macOS look (buttons, toolbar and search field) on recent macOS versions. It is built with the macOS 27 SDK; nothing else changed.

## 1.0.0

First release.

- Listen to a fragment of each speaker and replace `SPEAKER_00`, `SPEAKER_01` … with real names
- Saves the names in all VoxScriber files of the recording (`.json`, `.txt`, `.srt`, `.vtt`, `.md`) and keeps the originals, so you can always change or undo a name
- Merge two labels that turn out to be the same person
- Timeline bar with a preview on hover and click to jump
- Can run VoxScriber again to get exact timestamps
- English and Dutch interface
