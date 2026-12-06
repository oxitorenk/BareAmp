#pragma once

#include <q/pitch/pitch_detector.hpp>
#include <q/fx/signal_conditioner.hpp>
#include <cmath>
#include <cstdint>

namespace bareamp {
namespace q = cycfi::q;

struct TunerPitchReading {
    int midi = -1;
    double cents = 0;
    uint64_t lastSignalFrame = 0;
};

class TunerNoteTracker {
public:
    static constexpr double lowest = 35;
    static constexpr double highest = 1400;
    static constexpr float confidence = 0.90f;

    explicit TunerNoteTracker(double rate) : timeout(static_cast<uint64_t>(rate * 0.300)) {}

    void detect(double frequency, float periodicity, uint64_t frame)
    {
        if (!std::isfinite(frequency) || frequency < lowest || frequency > highest
            || !std::isfinite(periodicity) || periodicity < confidence) {
            consecutive = 0;
            return;
        }

        const auto note = 69 + 12 * std::log2(frequency / 440.0);
        const auto midi = static_cast<int>(std::floor(note + 0.5));
        const auto cents = (note - midi) * 100;
        reading.lastSignalFrame = frame;
        if (midi == reading.midi) {
            reading.cents += 0.35 * (cents - reading.cents);
            consecutive = 0;
            return;
        }
        consecutive = midi == candidate ? consecutive + 1 : 1;
        candidate = midi;
        if (consecutive == 3) reading = {midi, cents, frame};
    }

    void expire(uint64_t frame)
    {
        if (frame - reading.lastSignalFrame < timeout) return;
        clear();
    }

    void clear()
    {
        reading = {};
        consecutive = 0;
    }

    TunerPitchReading reading;

private:
    uint64_t timeout;
    int candidate = -1;
    int consecutive = 0;
};

class TunerPitch {
public:
    explicit TunerPitch(double rate)
        : silenceFrames(static_cast<uint64_t>(rate * 0.300)),
          tracker(rate), conditioner(conditionerConfig(), low, high, static_cast<float>(rate)),
          detector(low, high, static_cast<float>(rate), q::dB(-45)) {}

    void process(const float* samples, uint32_t count)
    {
        for (uint32_t i = 0; i < count; ++i) {
            const float sample = std::isfinite(samples[i]) ? samples[i] : 0;
            ++frame;
            if (std::abs(sample) >= 0.001f) lastActivity = frame;
            if (detector(conditioner(sample))) {
                tracker.expire(frame);
                tracker.detect(conditioner.gate() ? detector.get_frequency() : 0,
                               detector.periodicity(), frame);
            }
        }
        tracker.expire(frame);
        if (frame - lastActivity >= silenceFrames) tracker.clear();
    }

    TunerPitchReading reading() const { return tracker.reading; }

private:
    static q::signal_conditioner_config conditionerConfig()
    {
        q::signal_conditioner_config config;
        config.gate_onset_threshold = q::dB(-42);
        return config;
    }

    static constexpr q::frequency low{TunerNoteTracker::lowest}, high{TunerNoteTracker::highest};
    uint64_t frame = 0, lastActivity = 0;
    uint64_t silenceFrames;
    TunerNoteTracker tracker;
    // Leave waveform peaks intact so clipping cannot strengthen spurious octave edges.
    q::basic_signal_conditioner<q::sc_bypass::clip> conditioner;
    q::pitch_detector detector;
};

} // namespace bareamp
