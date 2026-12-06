# BareAmp

BareAmp turns an iPad and a USB audio interface into a practice amp for guitar or bass. Plug your headphones into the interface and play along with a backing track from another app.

| ’65 Twin Reverb | 5150 Lead | SVT Classic |
| --- | --- | --- |
| [![Twin panel with drive, amp and reverb controls](Design/Screenshots/twin-reverb.jpg)](Design/Screenshots/twin-reverb.jpg) | [![5150 panel with low, mid, high and reverb controls](Design/Screenshots/5150-lead.jpg)](Design/Screenshots/5150-lead.jpg) | [![SVT bass panel with volume and three EQ knobs](Design/Screenshots/svt-classic.jpg)](Design/Screenshots/svt-classic.jpg) |

Tap the amp name or use the arrows to switch rigs. Each amp remembers its knob settings. The input and output levels, noise gate and tuner sit above the amp panel. Open the tuner and tap its speaker button to tune silently.

## The amps

**’65 Twin Reverb.** Pick two strings together on a country lick and you can hear why players like the Twin clean. Auto Guitar Rig captured the Fender reissue and its two 12-inch speakers with an SM57. Try a little spring reverb, or kick on the TS-9 for a blues lead. [Fender’s country guitar guide](https://www.fender.com/articles/techniques/how-to-play-classic-country-on-guitar) · [TONE3000 capture][twin]

**5150 Lead.** Peavey developed the original 5150 with Eddie Van Halen. For this rig, jpisoutoftune ran an MXR overdrive into the red channel and miked a Mesa 4×12 with an SM58. The boost is part of the capture. Try a low, palm-muted riff with the reverb at zero. [Peavey’s original 5150 manual](https://assets.peavey.com/literature/manuals/80302108.pdf) · [TONE3000 capture][lead]

**SVT Classic.** The original Ampeg SVT made its stage debut on the Rolling Stones’ 1969 US tour. BareAmp uses a capture of the later SVT Classic bass rig. Play an eighth-note line against a kick drum, then bring up Mid until you can hear the attack of each note. [Ampeg’s SVT history](https://ampeg.com/news/Ampeg-Celebrates-the-50th-Anniversary-of-the-Legendary-SVT-Bass-Amplifier.html) · [TONE3000 capture][svt]

## Set up a rig

The repository includes all three amp panels and their signal chains. To hear a rig, supply its Neural Amp Modeler (NAM) capture when you build the app. Each capture includes the speaker cabinet, so one file is enough to start playing.

On the Mac, open the TONE3000 page for the rig you want and review the creator’s terms. Select **A2 Default**, download the individual model listed below, then rename it and place it at the matching path. Paths start in the BareAmp checkout, next to `project.yml`. Create the folders if needed.

| Rig and capture source | Individual model | Path on your Mac |
| --- | --- | --- |
| [’65 Twin Reverb · Auto Guitar Rig][twin] | CLEAN SM57 (756222) | `LocalAssets/Twin/twin-clean.nam` |
| [5150 Lead · jpisoutoftune][lead] | Full Rig Peavey 5150 MXR Mesa OS SM58 - jp_is_out_of_tune (418391) | `LocalAssets/5150/5150-mxr-mesa-sm58.nam` |
| [SVT Classic · TONE3000][svt] | Ampeg SVT - SM75 (379984) | `LocalAssets/SVT/svt-sm75.nam` |

## Run on iPad

1. On a Mac with Xcode 27.2, XcodeGen and Python 3, run these commands from the repository root.

   ```sh
   xcodegen generate
   open BareAmp.xcodeproj
   ```

2. In Xcode, choose your signing team for the BareAmp app target. Select the **BareAmp** scheme and your connected iPad (iPadOS 17 or later), then press **Run**. A normal Debug build picks up the local captures automatically. Run again after adding or replacing a file.
3. Plug your instrument into the USB interface and connect the interface to the iPad. Allow microphone access when prompted. Plug headphones or monitors into the interface and select your instrument’s input channel at the top of the screen.
4. Select the amp whose capture you installed. Strum a chord or play a bass note and check the input meter. If the app asks you to select an audio output, choose the USB interface in Control Center.

### If a rig is silent

If BareAmp reports a missing model, check the path on the Mac and run the Debug build again. The app can build with any of the three files missing. If Xcode reports a SHA-256 mismatch, it has found a file at the right path with different contents. Check the model ID and A2 variant before downloading it again.

<details>
<summary>Expected SHA-256 for each capture</summary>

Run `shasum -a 256` followed by the file path from the setup table.

| Rig | SHA-256 |
| --- | --- |
| ’65 Twin Reverb | `72f5bbb3c92ded38f2306c4888f1d4128ac391d7f4cc1dab24f3ccad8310ba7a` |
| 5150 Lead | `bc965b2350377f9b9fd7478432dfba36b1d3763130be75f0fc4071ff86dc6c43` |
| SVT Classic | `3e75726944b2db1cce0edbb7a9c1119e7e5dce77db9fc0e6c194b8b4fa791166` |

</details>

## Development

The [contributor guide](CONTRIBUTING.md) covers simulator tests, Release builds and adding an amp. [British Crunch](BareAmp/Amps/british-crunch/SOURCE.md) is a Debug example for amp authors. It pairs a synthetic head with a separate cabinet impulse response.

## License

The third-party captures have separate terms. BareAmp has no written permission to redistribute them. A personal Debug build embeds your local copies. Release builds and archives exclude all three captures. Get separate permission from the rights holder before uploading a capture or sharing an app that contains it.

BareAmp's own source code, documentation, and repository-licensed test fixtures
are available under the [BareAmp License 1.0](LICENSE)
(`LicenseRef-BareAmp-1.0`). Free distribution and professional use are
permitted. Charging to obtain or run an unchanged or cosmetically modified
BareAmp executable requires prior written permission. Send permission requests
to [akbulutoguzhan@outlook.com.tr](mailto:akbulutoguzhan@outlook.com.tr).

Third-party components and separately licensed assets retain their own terms.
See [ThirdPartyNotices](ThirdPartyNotices) and
[DistributionAssets.json](Config/DistributionAssets.json).

[twin]: https://www.tone3000.com/tones/fender-65-twin-reverb-reissue-2x12-combo-89797

[lead]: https://www.tone3000.com/tones/full-rig-peavey-5150-mesa-4x12-32868

[svt]: https://www.tone3000.com/tones/ampeg-svt-classic-with-6x10-28202
