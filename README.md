# Chord Reader

A MIDI FX plug-in for Logic Pro that shows the name of the chord being played, large and in real time.

<p align="center"><img src="assets/chord-reader.png" width="420" alt="Chord Reader showing B♭maj9 in amber on a dark glass display"></p>

- Works with live playing and with recorded regions. MIDI passes through unchanged.
- Reads single notes, triads, sevenths, tensions, inversions and slash chords.
- Stays steady when fingers land or lift at slightly different times, and keeps the last chord on screen when your hands leave the keys.
- The chord name scales with the window.

## Install

Requires an Apple silicon Mac with macOS 14 or later, and Apple's Command Line Tools (`xcode-select --install`). There is no prebuilt download; build it from source:

```sh
git clone https://github.com/nearfield/ChordReader.git
cd ChordReader
./build.sh
./install.sh
```

This installs the plug-in for the current user, in `~/Library/Audio/Plug-Ins/Components`. Restart Logic Pro afterwards. Developed and tested with Logic Pro 13.

## Use

On a software instrument track, click the MIDI FX slot and choose **Audio Units > Sage Street > Chord Reader**.

To resize the window, drag the right or bottom edge of the metal frame, or its lower right corner. The size is saved with the project.

Only keys that are held down count. Notes ringing on the sustain pedal are ignored.

## Development

```sh
./tests/run.sh                    # chord naming, flicker, MIDI pass-through, view lifetime
auval -strict -v aumi ChRd SgSt   # Apple's validation of the installed plug-in
```

| File | Role |
| --- | --- |
| `src/Chord.h` | Names a set of keys. Every possible root gets a cost, and the plainest name wins. |
| `src/Settle.h` | Evens out uneven key presses and releases, using deadlines instead of a timer. |
| `src/ChordReader.mm` | The Audio Unit: MIDI pass-through (MIDI 1.0 and 2.0) and saved state. |
| `src/ChordView.mm` | The display. It redraws only when the chord or the size changes. |
| `tests/render.mm` | Draws the real view to PNG files. |
| `tests/play.mm` | A virtual MIDI keyboard that plays chords with human timing, for trying things in Logic. |

Keep the Audio Unit identifiers (`aumi ChRd SgSt`) as they are, or saved projects will no longer find the plug-in. Builds are signed ad hoc for local use; distributing a binary requires Developer ID signing and notarization.

## License

The code is released under the [MIT License](LICENSE), with two exceptions:

- The Sage Street name and logo, including `assets/Sage-Street-CI.svg` and the logo in the image above, are not covered. All rights reserved. Remove or replace them if you distribute a modified version.
- `vendor/AudioUnitSDK` is Apple's code, under the [Apache License 2.0](vendor/AudioUnitSDK/LICENSE.txt).
