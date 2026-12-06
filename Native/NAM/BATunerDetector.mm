#import "BATunerDetector.h"
#include "TunerPitch.hpp"
#include <memory>

@implementation BATunerDetector {
    std::unique_ptr<bareamp::TunerPitch> _pitch;
}

- (instancetype)initWithSampleRate:(double)sampleRate
{
    self = [super init];
    if (self) _pitch = std::make_unique<bareamp::TunerPitch>(sampleRate);
    return self;
}

- (BATunerReading)processSamples:(const float *)samples count:(uint32_t)count
{
    _pitch->process(samples, count);
    const auto reading = _pitch->reading();
    return {reading.midi, reading.cents, reading.lastSignalFrame};
}
@end
