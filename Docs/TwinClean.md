# Twin CLEAN SM57

For private development, open the [TONE3000 tone page](https://www.tone3000.com/tones/fender-65-twin-reverb-reissue-2x12-combo-89797). Select **A2 Default** and download the **CLEAN SM57** model from its individual download button. This is tone 89797, model 756222, by Auto Guitar Rig. The capture includes the 2×12 cabinet and Shure SM57. Bright and tremolo are off, with volume 3, treble 6, mid 5, bass 5 and reverb 0.

- **File SHA-256** `72f5bbb3c92ded38f2306c4888f1d4128ac391d7f4cc1dab24f3ccad8310ba7a`
- **NAM file format** 0.7.0, SlimmableContainer
- **Declared sample rate** 48,000 Hz for the container and both WaveNet lanes
- **A2 lanes** Lite has three channels and Full has eight. The pinned NAM Core selects the Full lane by default.

Save the exact file as `LocalAssets/Twin/twin-clean.nam` and run `scripts/build-sim.sh --private-twin`. The script verifies and reports the SHA-256, then stages the file in the private Debug app under `.build/PrivateDerivedData`. Keep this build local. Distribution of the capture is gated by [RIGHTS](https://trello.com/c/KPNnlsiT).

Standard simulator builds, tests, Release and archive builds exclude the model. Without the capture, the app displays “Twin Clean model unavailable.” The generated linear identity model in `Tests/Fixtures` is for offline tests.
