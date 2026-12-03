extension AmpCatalog {
    static func production() throws -> AmpCatalog {
        try AmpCatalog(amps: [
            .twin
        ])
    }
}

extension AmpDefinition {
    static let twin = AmpDefinition(
        id: "twin",
        name: "’65 Twin Reverb",
        blocks: [
            BlockDefinition(
                id: "ts9", kind: .ts9,
                initialValues: [.enabled: .toggle(false), .drive: .number(2.5), .level: .number(5)]
            ),
            BlockDefinition(id: "nam", kind: .nam, assetPath: "twin-clean.nam"),
            BlockDefinition(
                id: "eq", kind: .threeBandEQ,
                initialValues: [.treble: .number(0), .mid: .number(0), .bass: .number(0)]
            ),
            BlockDefinition(id: "spring", kind: .spring, initialValues: [.mix: .number(1.5)]),
            BlockDefinition(id: "volume", kind: .ampVolume, initialValues: [.volume: .number(5)])
        ],
        panel: .standard([
            AmpControlGroup(label: "Drive", controls: [
                control("ts9", .enabled, "Drive"),
                control("ts9", .drive, "Drive"),
                control("ts9", .level, "Level")
            ]),
            AmpControlGroup(label: "Amp", controls: [
                control("volume", .volume, "Volume"),
                control("eq", .treble, "Treble"),
                control("eq", .mid, "Mid"),
                control("eq", .bass, "Bass")
            ]),
            AmpControlGroup(label: "Reverb", controls: [
                control("spring", .mix, "Mix")
            ])
        ])
    )

    private static func control(_ blockID: String, _ parameterID: ParameterID, _ label: String) -> AmpControl {
        AmpControl(address: ParameterAddress(blockID: blockID, parameterID: parameterID), label: label)
    }
}
