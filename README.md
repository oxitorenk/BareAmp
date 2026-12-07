<p align="center">
  <img src="BareAmp/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="112" height="112" alt="BareAmp app icon">
</p>

<h1 align="center">BareAmp</h1>

<p align="center">
  <a href="#features">Features</a> ·
  <a href="#built-in-rigs">Rigs</a> ·
  <a href="#set-up-a-rig">Setup</a> ·
  <a href="#build-for-ipad">Build for iPad</a> ·
  <a href="#develop-your-own-rig">Develop a rig</a> ·
  <a href="#contributing">Contributing</a> ·
  <a href="#license">License</a>
</p>

<p align="center"><strong>Plug in. Your iPad is the amp.</strong></p>

BareAmp is a guitar and bass practice amp for iPad. Connect a USB audio interface and play through headphones alongside a backing track from another app.

## Features

<img src="Design/Screenshots/bareamp-demo.gif" width="760" alt="BareAmp’s input and output meters respond to a plucked riff as the drive changes, the tuner reads low E and the rig switches from Twin to 5150 to SVT.">

An 18-second iPad simulator recording. A synthesized guitar and bass part feeds the meters and tuner as BareAmp switches rigs.

| Dial in a rig | Tune silently |
| --- | --- |
| <img src="Design/Screenshots/drive-detail.jpg" width="330" alt="Twin’s TS-9 drive switch and Drive and Level knobs"> | <img src="Design/Screenshots/tuner-detail.jpg" width="330" alt="Chromatic tuner showing low E and the mute control"> |
| Set the drive, EQ or reverb where the rig offers it. Switch amps and come back to the settings you left. | Read the note and how far it is from pitch. Tap the speaker to mute your instrument while you tune. |

The top strip keeps the input trim, noise gate and output trim in the same place on every rig. Watch the two meters to check the signal going in and the level coming out.

## Built-in rigs

Choose a rig below and add its capture during [setup](#set-up-a-rig).

### ’65 Twin Reverb

<img src="Design/Screenshots/twin-reverb.jpg" width="560" alt="Twin panel with TS-9 drive, three-band EQ and spring reverb">

Bright, clean Fender tone from a Twin Reverb 2×12 miked with an SM57. Leave the drive off for country rhythm, or switch on the TS-9 for a blues lead.

[TONE3000 capture by Auto Guitar Rig][twin] · [Fender ’65 Twin Reverb](https://www.fender.com/products/65-twin-reverb)

### 5150 Lead

<img src="Design/Screenshots/5150-lead.jpg" width="560" alt="5150 Lead panel with low, mid, high and reverb controls">

Tight, high-gain rhythm guitar. The capture pairs the Peavey 5150’s red channel with an MXR overdrive and a Mesa 4×12, miked with an SM58. Try it on a palm-muted metal riff.

[TONE3000 capture by jpisoutoftune][lead] · [Peavey 5150 manual](https://assets.peavey.com/literature/manuals/80302108.pdf)

### SVT Classic

<img src="Design/Screenshots/svt-classic.jpg" width="560" alt="SVT Classic bass panel with volume, bass, mid and treble controls">

A full low end and a little growl from an Ampeg SVT-CL bass rig. Bring up the mids to hear the attack of a picked bass line against the drums.

[Ampeg SVT capture on TONE3000][svt] · [Ampeg SVT history](https://ampeg.com/history/)

## Set up a rig

The repository includes all three amp panels and their signal chains. To hear a rig, supply its Neural Amp Modeler (NAM) capture when you build the app. Each capture includes the speaker cabinet, so one file is enough to start playing.

On the Mac, open the TONE3000 page for the rig you want and review the creator’s terms. Select **A2 Default**, download the individual model listed below, then rename it and place it at the matching path. Paths start in the BareAmp checkout, next to `project.yml`. Create the folders if needed.

| Rig and capture source | Individual model | Path on your Mac |
| --- | --- | --- |
| [’65 Twin Reverb · Auto Guitar Rig][twin] | CLEAN SM57 (756222) | `LocalAssets/Twin/twin-clean.nam` |
| [5150 Lead · jpisoutoftune][lead] | Full Rig Peavey 5150 MXR Mesa OS SM58 - jp_is_out_of_tune (418391) | `LocalAssets/5150/5150-mxr-mesa-sm58.nam` |
| [SVT Classic · TONE3000][svt] | Ampeg SVT - SM75 (379984) | `LocalAssets/SVT/svt-sm75.nam` |

## Build for iPad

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

## Develop your own rig

Start with [British Crunch](BareAmp/Amps/british-crunch). This Debug example pairs a synthetic amp head with a separate cabinet impulse response. Its [Swift definition](BareAmp/Amps/british-crunch/BritishCrunch.swift) shows how the Gain, Tone, Presence and Volume knobs connect to the signal chain.

1. Create a folder in `BareAmp/Amps` named after your rig ID. Define the blocks in signal order and bind the panel controls to their parameters.
2. Put your shareable NAM model in `PreviewAssets/`. For a head-only capture, add a mono cabinet WAV and a cabinet block after the amp. Record the asset sources and permissions in `SOURCE.md` and `LICENSE`.
3. Add the definition to the controls catalog in [TopStripFixture.swift](BareAmp/UI/TopStripFixture.swift). Set `BAREAMP_TOP_STRIP_FIXTURE=controls` in the Debug scheme’s Run environment, launch the app and select your rig to preview its panel.

The [amp authoring guide](CONTRIBUTING.md#add-an-amp) includes working definitions for both capture types and the steps for adding a rig to the production catalog.

## Contributing

For a bug or feature request, start with the [issue tracker](https://github.com/oxitorenk/BareAmp/issues). For audio bugs, include your iPad model, iPadOS version, USB interface and input channel. See the [contributor guide](CONTRIBUTING.md) for local tests and pull requests.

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
