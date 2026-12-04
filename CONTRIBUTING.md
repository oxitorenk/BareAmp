# Contributing an amp

Add one folder under `BareAmp/Amps` and one catalog registration. The folder
name is the amp ID. Use lowercase ASCII letters, digits, hyphens, or underscores
for amp and block IDs. Keep shipped IDs stable because settings are stored by
amp ID, block ID, and parameter ID.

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

Use `PreviewAssets` for Debug-only rigs. For a production contribution with
approved redistribution rights, use `Assets` instead and register it in
`AmpCatalog.production()`. XcodeGen discovers the Swift file. The build
stages `.nam` and `.wav` files with their relative paths and notices. No
manual Xcode resource setup is required. Use a mono WAV for cabinet IRs.

In `SOURCE.md`, identify each file, its author, how it was generated or
where it came from, and the revision or capture identifier if applicable.
Explain which permission covers redistribution. Place that license or
permission notice in `LICENSE`. Keep unapproved private models outside the
per-amp asset folders.

A minimal head-only model with a cabinet and one Volume knob can use this
definition. For a model with a cabinet already baked in, omit the cabinet
block and WAV.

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

For a preview contribution, add `Example.definition` to the amp array in
`BareAmp/UI/TopStripFixture.swift`. Launch the Debug app with
`BAREAMP_TOP_STRIP_FIXTURE=controls` as a run environment variable, then
select the amp from the shared strip. The production catalog contains Twin.
The fixture uses an isolated settings suite and a simulated USB route.
`PlayableRigTests` renders the packaged assets through the real audio graph.

For a custom panel, use `.custom` and request each typed binding with
`AmpPanelBindings.parameter(address)`. A binding writes through the session to
the active rig. Call `finishEdit()` at the end of a gesture to save. Keep the
panel independent of the host. The `british-crunch` folder demonstrates this
with Gain, Tone, Presence, and Volume. Its SOURCE file documents the audible
parameter behind every label.

## Verify from a clean checkout

1. Clone the repository into a fresh directory. Use Xcode 27.2, XcodeGen,
   Python 3, and an installed iPad simulator runtime.
2. Run `scripts/test-sim.sh`. The script generates the project, verifies and
   prepares the pinned native sources, builds the app, and runs the simulator
   suite. The private Twin checks require the separate approved local capture.
3. Run `scripts/build-release.sh`. Preview definitions and assets are excluded
   from the Release app. The production catalog remains Twin unless an approved
   production amp was explicitly registered.
