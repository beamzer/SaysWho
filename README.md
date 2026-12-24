# SaysWho

**Put real names on `SPEAKER_00`, `SPEAKER_01` … in your VoxScriber transcripts.**

[VoxScriber](https://github.com/dparedesi/voxscriber) transcribes recordings on your Mac and tells the speakers
apart, but it calls them `SPEAKER_00`, `SPEAKER_01` and so on. SaysWho is a small native macOS app that lets you
*listen* to each speaker and type who it is. It then writes those names into every transcript file of that
recording.

It does one thing only: renaming speakers. The spoken text itself is never changed.

![SaysWho with a fictional team meeting: speaker cards on the left, the turns in the middle and the colour-coded timeline on the right](docs/screenshot.jpg)

## Features

- **Listen per speaker.** Each speaker card plays a characteristic fragment (long, clear turns first). Click
  again for another fragment.
- **Every turn is playable.** Double-click a turn, or click its play button, to hear exactly that piece of the
  recording.
- **Listen on and read along.** The play button at the bottom left (or Space) plays on through the recording, while
  the list follows and highlights the turn you hear.
- **Expand All** shows the full text of every turn at once.
- **Timeline bar.** A strip next to the list shows one coloured stripe per turn. Hover to see the time, speaker
  and first words; click to jump there.
- **Merge speakers.** Diarization sometimes splits one person in two. Give both labels the same name and
  they are merged; you can undo it later.
- **All formats at once.** Saving updates the `.json`, `.txt`, `.srt`, `.vtt` and `.md` files of the recording
  together. The untouched VoxScriber output is kept as `<file>.original`, so you can always rename again.
- **Exact timestamps when available.** JSON, SRT and VTT give exact start and end times; TXT has whole seconds;
  Markdown has none (positions are then estimated). SaysWho picks the best one present and can run VoxScriber
  again to add JSON.
- **Remembers names** you used before, so the same people are quick to assign in the next meeting.
- **English and Dutch** interface, following your macOS language settings.

## Requirements

- macOS 13 Ventura or later on Apple Silicon
- [VoxScriber](https://github.com/dparedesi/voxscriber) for the transcripts (and for the optional
  “Create exact timestamps” feature, which runs `voxscriber` from your login shell)

## Install

1. Download the zip from the [latest release](https://github.com/beamzer/SaysWho/releases/latest), unzip it and move
   `SaysWho.app` to your Applications folder.
2. Open it. The app is not notarized by Apple, so macOS blocks a downloaded copy the first time. Go to
   **System Settings → Privacy & Security**, scroll down and click **Open Anyway** (on macOS 13 and 14 you can also
   right-click the app and choose **Open**).

## Build it yourself

You need Xcode **or** just the Command Line Tools (`xcode-select --install`). An app you build locally is not blocked.

```bash
git clone https://github.com/beamzer/SaysWho.git
cd SaysWho
./build.sh --install
```

`build.sh` runs the tests, checks the translations, compiles the app with `swiftc`, draws the icon and signs the
app ad hoc. Without `--install` the app is left in `build/SaysWho.app`.

## Usage

1. Transcribe a recording with VoxScriber. JSON gives the most exact fragments:

   ```bash
   voxscriber meeting.m4a --formats txt,json
   ```

2. Open the transcript (or the audio file) in SaysWho, or drop it on the window. The app finds the matching
   transcript files and the recording in the same folder.
3. Click **Listen** on a speaker card, type the name, press Return to go to the next speaker.
4. Press **⌘S**. All transcript files of the recording now contain the names.

### Files SaysWho writes

| File | Purpose |
| --- | --- |
| `<name>.<ext>` | the transcript with the speaker names filled in |
| `<name>.<ext>.original` | the untouched VoxScriber output, created on first save |
| `<name>.speakers.json` | which label got which name, and the audio file used |

Transcribing again (to add JSON) first moves the current files into a subfolder `<name> (old version …)`.

## Translations

The source language is English: the English text in the code is the key. Each translation lives in
`Resources/<language>.lproj/Localizable.strings`. To add a language:

1. Copy `Resources/nl.lproj` to `Resources/<code>.lproj` and translate the right-hand side of every line.
2. Add the language code to `CFBundleLocalizations` in `Resources/Info.plist`.
3. Run `scripts/check-localizations.py`; it lists missing, unused and mismatched strings.

## Releasing

GitHub Actions builds and publishes a release when a version tag is pushed:

1. Set the new version in `CFBundleShortVersionString` in `Resources/Info.plist`.
2. Add a `## <version>` section to `CHANGELOG.md`; it becomes the release notes.
3. Commit, then push the commit and a matching tag:

   ```bash
   git tag v1.2.3 && git push origin main v1.2.3
   ```

The workflow stops if the tag and the version differ, or if the changelog section is missing.

## Project layout

```
Sources/Core/   transcript parsing, renaming and project files (no UI; also used by the tests)
Sources/App/    SwiftUI app: views, audio playback, timeline, re-transcription
Tests/          test runner for the core (plain Swift, no XCTest needed)
Resources/      Info.plist, translations, icon drawing script
scripts/        localization check
```

## Nederlands

SaysWho vervangt `SPEAKER_00`, `SPEAKER_01` … in VoxScriber-transcripten door de echte namen. Je beluistert per
spreker een fragment, typt de naam en slaat op; alle transcriptbestanden van de opname worden dan bijgewerkt en
het origineel blijft bewaard. De app volgt de taal van macOS (Nederlands of Engels).

## License

[MIT](LICENSE). SaysWho is an independent project and is not affiliated with VoxScriber.
