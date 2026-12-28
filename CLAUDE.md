# Atmos Tester

tvOS app for the two Apple TVs: tests Dolby Atmos speaker by speaker, plays every sound format, and can hand
raw bitstreams to the soundbar. SwiftUI, tvOS 26+, sideloaded, so private APIs are fine.

## Build and deploy
There is no Mac here: GitHub builds branch `atmos-tester` of the **public** fork `TiborJaszi/CloudNow`.
```bash
git push                                             # jobs: app (IPA), media (test sounds + check), screenshots
gh run download <run> -R TiborJaszi/CloudNow -D build/ci
tools/fetch-media.sh build/ci/media/streams FILM.mkv SECONDS   # only when the streams changed; needs ffmpeg ≥ 7
tools/deploy.py build/ci                             # adds the media, installs on both TVs via atvloadly
```
- **Never push or publish** `build/`: Dolby's clips and a cut from an own film are in there. No GitHub release and no
  `/local/dl` copy of the full IPA either.
- A push cancels the running build, so wait for the `media` job when `signals/` changed (its result is cached).
- Mac runners: `macos-26-intel`. Homebrew compiles from source there, so tools come as static binaries.

## How it works
| Part | What |
|---|---|
| `Audio/SoundEngine` | Plays one sound at a time; every screen reads its state |
| `Audio/AtmosSwitch` | Silent Dolby stream next to our own APAC 7.1.4 sound; without it the soundbar stays in PCM |
| `Audio/BitstreamOutput` | Passthrough: IEC 61937 bursts as 16-bit PCM through Remote IO |
| `Audio/HDMIOutput` | Private `audioFormat`: `mat+` = Dolby MAT, `lpcm` = PCM |
| `Model/SoundTest` | The list of formats: files, what the soundbar should show, why something isn't possible |
| `signals/` | Makes the test sounds on macOS (`say`, ffmpeg, APAC); `verify.swift` checks each voice's speaker |

## Passthrough facts
- `AVAudioContentSource.passthrough` (tvOS 26) is a tag for encoders, not an HDMI mode.
- DD, DD+ and DTS go over 2 channels; TrueHD and DTS-HD need 8 channels at 192 kHz.
- Any mixing breaks it: Navigation Clicks and Continuous Audio Connection must be off, and nothing on screen may take
  focus while it plays.
- Remote IO property 2024 puts the mix on the HDMI clock; on the other clock the soundbar plays static.
- Others' results over 8 channels: HW-Q990F (living room) works, HW-Q990C (bedroom) gave static for two owners.
- The scripts live in `signals/`, not `media/`: macOS ignores case, so that would be the app's `Media/` folder.

## TV light tab (`App/Light/`)
Plays films of known pictures ("reels") so that a server at home can measure what the camera behind a TV light reads. The app asks the server
which reel to play, reports what it's doing (`LightLink.swift`), and keeps the screen saver away. New reels need no new build.
The server's address isn't in the source: `build/private/light-server.txt` (never pushed). Version 1.0.11 is only on the living room Apple TV.
