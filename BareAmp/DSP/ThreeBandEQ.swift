import AVFoundation

@MainActor
struct ThreeBandEQ {
    let audioUnit: AVAudioUnitEQ
    private let block: BlockDefinition
    private let bands: [ParameterID: AVAudioUnitEQFilterParameters]

    init(block: BlockDefinition) {
        self.block = block
        let unit = AVAudioUnitEQ(numberOfBands: 3)
        audioUnit = unit
        bands = [.bass: unit.bands[0], .mid: unit.bands[1], .treble: unit.bands[2]]

        unit.bands[0].filterType = .lowShelf
        unit.bands[0].frequency = 120
        unit.bands[1].filterType = .parametric
        unit.bands[1].frequency = 800
        unit.bands[1].bandwidth = 1
        unit.bands[2].filterType = .highShelf
        unit.bands[2].frequency = 3_500

        apply([:])
    }

    func setParameter(_ address: ParameterAddress, to value: ParameterValue) {
        guard address.blockID == block.id,
              block.kind.parameters[address.parameterID]?.accepts(value) == true,
              case let .number(gain) = value,
              let band = bands[address.parameterID] else { return }

        band.gain = Float(gain)
        // Flat bands use the native bypass path and contribute no filtering.
        band.bypass = gain == 0
    }

    func apply(_ values: [ParameterAddress: ParameterValue]) {
        for (id, fallback) in block.initialValues {
            let address = ParameterAddress(blockID: block.id, parameterID: id)
            setParameter(address, to: values[address] ?? fallback)
        }
    }
}
