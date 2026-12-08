# Contributing to BareAmp

## Report a bug or propose a change

Search [existing issues](https://github.com/oxitorenk/BareAmp/issues) before opening one. For a bug, include the steps to reproduce it, what you expected, what happened, and the build or commit you tested. For audio bugs, include the iPad model, iPadOS version, audio interface, input channel, sample rate, and buffer size when available. For a feature, describe what you want to do in the app and where the current workflow gets in the way. Discuss changes to the audio graph or production amp catalog before starting a large patch.

## Build and test locally

Use a fresh checkout with Xcode 27.2, XcodeGen, Python 3, and an installed iPad simulator runtime. Run these commands from the repository root.

```sh
scripts/test-sim.sh
scripts/build-release.sh
```

The first script generates the Xcode project, prepares the pinned native sources, and runs the simulator tests. The second builds the public Release configuration. The simulator script excludes private captures, so tests that need the Twin, 5150 or SVT model skip. To run those tests for a rig you have, follow the [capture setup](README.md#set-up-a-rig) and run Product → Test in Xcode with the Debug configuration. For changes that depend on USB routing, latency, or listening, record what you verified on an iPad separately from the simulator results.

## Test a rig on an iPad

Choose a rig and put its capture in the matching folder under `LocalAssets/`. The [setup table](README.md#set-up-a-rig) lists the exact model and path for each rig. One verified capture is enough.

For a command-line install, set `DEVELOPMENT_TEAM` to your signing team ID in `Config/LocalSigning.xcconfig`. Connect the iPad to the Mac and copy its identifier from Xcode’s Devices and Simulators window. Replace `YOUR_IPAD_ID` with that identifier.

```sh
scripts/build-private-device.sh YOUR_IPAD_ID
```

The script builds and signs a personal Debug copy, verifies the bundled captures and installs it. Open BareAmp on the iPad, allow microphone access and select the rig you supplied. Connect your guitar or bass to the USB interface and monitor through its headphone output.

## Check distribution assets

Run `python3 scripts/check-distribution.py public-source .` to check the current tracked files. `scripts/build-release.sh` checks the built iPad app and writes `ReleaseInventory.json` under the build's DerivedData directory. To record the source inventory as well, pass `--inventory` with an output path outside the tracked files.

Record each asset's repository or bundle path, SHA-256, license, and approval in the corresponding section of [Config/DistributionAssets.json](Config/DistributionAssets.json). The two sections cover tracked source and the Release bundle. The test-only identity model and cabinet responses are generated fixtures. The British Crunch preview assets have their own [source and license](BareAmp/Amps/british-crunch).

[Dependencies.lock](Dependencies.lock) records the upstream commits and the files used by BareAmp. To update a dependency, review the new revision's license and used paths, update the pin and affected files, refresh [ThirdPartyNotices](ThirdPartyNotices), and rerun the simulator and Release commands above.

## Open a pull request

Start from current `main` and use a branch name in lowercase `snake_case`. Keep the change focused and use short English commit messages such as `fix: restore the selected input`.

Open the pull request against `main` with a short English title and a brief summary of the change and how you verified it. The repository owner handles the merge.

## Add an amp

Create one folder under `BareAmp/Amps` and add one catalog entry. Match the folder name to the amp ID. Amp and block IDs use lowercase ASCII letters, digits, hyphens, or underscores. Keep shipped IDs stable so saved settings still resolve by amp, block, and parameter.

```text
BareAmp/Amps/example/
  Example.swift
  PreviewAssets/
    head.nam
    cabinet/
      demo.wav
  SOURCE.md
  LICENSE
```

Put Debug-only assets in `PreviewAssets`. XcodeGen discovers the Swift file, and the build copies the NAM and WAV files into the bundle with their relative paths and notices. Use a mono WAV for a cabinet IR.

In `SOURCE.md`, list each asset, its creator, and how it was generated or obtained. Include the source revision or capture identifier when available. Put the applicable license or redistribution permission in `LICENSE`. Keep private captures outside the staged amp asset folders and out of Git.

### Head-only NAM with a separate cabinet IR

Put `head.nam` and `cabinet/demo.wav` in `BareAmp/Amps/example/PreviewAssets/`. The cabinet block applies the IR after NAM.

```swift
#if DEBUG
enum Example {
    static let definition = AmpDefinition(
        id: "example", name: "Example",
        blocks: [
            BlockDefinition(id: "head", kind: .nam, assetPath: "head.nam"),
            BlockDefinition(id: "cabinet", kind: .cabinetIR, assetPath: "cabinet/demo.wav"),
            BlockDefinition(id: "volume", kind: .ampVolume, initialValues: [.volume: .number(5)])
        ],
        panel: .standard([
            AmpControlGroup(label: "Amp", controls: [
                AmpControl(address: ParameterAddress(blockID: "volume", parameterID: .volume), label: "Volume")
            ])
        ])
    )
}
#endif
```

### NAM with the cabinet included

Put `amp-and-cab.nam` in `BareAmp/Amps/combo-example/PreviewAssets/` and save the definition as `ComboExample.swift` in the amp folder. The NAM block supplies the amp and cabinet response together.

```swift
#if DEBUG
enum ComboExample {
    static let definition = AmpDefinition(
        id: "combo-example", name: "Combo Example",
        blocks: [
            BlockDefinition(id: "amp", kind: .nam, assetPath: "amp-and-cab.nam"),
            BlockDefinition(id: "volume", kind: .ampVolume, initialValues: [.volume: .number(5)])
        ],
        panel: .standard([
            AmpControlGroup(label: "Amp", controls: [
                AmpControl(address: ParameterAddress(blockID: "volume", parameterID: .volume), label: "Volume")
            ])
        ])
    )
}
#endif
```

### Run the preview

Add the definition you want to try, such as `Example.definition` or `ComboExample.definition`, to the `default:` amp array in `BareAmp/UI/TopStripFixture.swift`. Set `BAREAMP_TOP_STRIP_FIXTURE=controls` in the Debug scheme's run environment and select the amp from the shared menu. The fixture uses a simulated USB route and its own settings suite. `PlayableRigTests` renders the packaged assets through the audio graph.

For a custom face, use `.custom` and get each control's binding through `AmpPanelBindings.parameter(address)`. Call `finishEdit()` at the end of a gesture to save the setting. The [British Crunch example](BareAmp/Amps/british-crunch) shows how its panel binds Gain, Tone, Presence, and Volume. Its [source notes](BareAmp/Amps/british-crunch/SOURCE.md) map those labels to the audio parameters.

### Register a production amp

Once the owner approves the assets for redistribution, place them in the amp folder's `Assets` directory. Compile the definition in Release by removing the `#if DEBUG` guard, then add the definition to `AmpCatalog.production()`. Run `scripts/build-release.sh` to verify the build.
