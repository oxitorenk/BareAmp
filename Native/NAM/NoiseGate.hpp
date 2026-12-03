#pragma once
// Copyright (c) 2026 TONE3000.
// SPDX-License-Identifier: MIT
// Adapted from plugin/include/NoiseGate.h at 83dea9e8584f3d038486a49407d14010a171cdf8.
// Full license: ThirdPartyNotices/TONE3000-Gate-MIT.txt.

#include <algorithm>
#include <limits>
#include <numbers>
#include <array>
#include <cmath>

namespace bareamp {

// Zero-lookahead guitar gate. Only the detector is filtered.
class NoiseGate {
public:
  static constexpr int kMaxChannels = 2;

  struct Params {
    float thresholdDb = -80.0f;
    float releaseMs = 50.0f;
    float holdMs = 20.0f;
    float rangeDb = 80.0f;
  };

  void prepare(double newSampleRate) {
    sampleRate = newSampleRate;

    detectorRiseCoeff = onePoleCoeff(kDetectorRiseMs);
    detectorFallCoeff = onePoleCoeff(kDetectorFallMs);
    attackCoeff = onePoleCoeff(kAttackMs);
    applyThreshold();
    applyRelease();
    applyHold();
    applyRange();

    // Sidechain highpass: TPT state-variable filter (Zavalishin), Butterworth Q.
    const float g =
        std::tan(std::numbers::pi_v<float> * static_cast<float>(kHighpassHz / sampleRate));
    const float k = std::numbers::sqrt2_v<float>;  // 1/Q
    svfK = k;
    svfA1 = 1.0f / (1.0f + g * (g + k));
    svfA2 = g * svfA1;
    svfA3 = g * svfA2;

    // Sidechain lowpass: one pole.
    lowpassCoeff = 1.0f - std::exp(-(2 * std::numbers::pi_v<float>) *
                                   static_cast<float>(kLowpassHz / sampleRate));

    reset();
  }

  /** Clears all envelope/filter/gain state (gate starts closed). Also call on
      the enabled->disabled->enabled transition so a stale envelope never
      decides the first block. */
  void reset() {
    for (auto& channel : channels)
      channel = {};
  }

  /** Audio thread, once per block. Each field early-outs when unchanged, so
      the transcendentals only run on actual knob moves. */
  void setParams(const Params& p) {
    if (p.thresholdDb != params.thresholdDb) {
      params.thresholdDb = p.thresholdDb;
      applyThreshold();
    }
    if (p.releaseMs != params.releaseMs) {
      params.releaseMs = p.releaseMs;
      applyRelease();
    }
    if (p.holdMs != params.holdMs) {
      params.holdMs = p.holdMs;
      applyHold();
    }
    if (p.rangeDb != params.rangeDb) {
      params.rangeDb = p.rangeDb;
      applyRange();
    }
  }

  /** Audio thread. Gates up to kMaxChannels in place. */
  void process(float* const* buffers, int numChannels, int numSamples) noexcept {
    for (int ch = 0; ch < std::min(numChannels, kMaxChannels); ++ch) {
      auto& channel = channels[static_cast<std::size_t>(ch)];
      processChannel(channel, buffers[ch], numSamples);
      // Clear inaudible residuals before the next slice to avoid persistent subnormals.
      clearSubnormal(channel.svfIc1);
      clearSubnormal(channel.svfIc2);
      clearSubnormal(channel.lowpassState);
      clearSubnormal(channel.envelope);
      clearSubnormal(channel.gain);
    }
  }

private:
  static float decibelsToGain(float dB) { return std::pow(10.0f, dB / 20.0f); }

  static void clearSubnormal(float& value) {
    if (std::abs(value) < std::numeric_limits<float>::min())
      value = 0;
  }

  // Fixed tuning (guitar/bass-voiced).
  static constexpr double kHighpassHz = 80.0;    // below: mains hum, rumble
  static constexpr double kLowpassHz = 5000.0;   // above: hiss, no fundamentals
  static constexpr float kDetectorRiseMs = 0.2f;
  static constexpr float kDetectorFallMs = 25.0f;
  static constexpr float kAttackMs = 0.2f;
  static constexpr float kHysteresisDb = 5.0f;

  // The open threshold is the knob value; the close threshold sits
  // kHysteresisDb below it.
  void applyThreshold() {
    openThreshold = decibelsToGain(params.thresholdDb);
    closeThreshold = decibelsToGain(params.thresholdDb - kHysteresisDb);
    invOpenThreshold = 1.0f / openThreshold;
  }
  void applyRelease() { releaseCoeff = onePoleCoeff(params.releaseMs); }
  void applyHold() { holdSamples = static_cast<int>(params.holdMs * 0.001 * sampleRate); }
  // Never a hard zero: the floor is a gain, so the closed gate still glides.
  void applyRange() { floorGain = decibelsToGain(-params.rangeDb); }

  enum class State { closed, open, holding };

  struct Channel {
    float svfIc1 = 0.0f, svfIc2 = 0.0f;  // sidechain SVF integrator state
    float lowpassState = 0.0f;
    float envelope = 0.0f;
    float gain = 0.0f;
    int holdCounter = 0;
    State state = State::closed;
  };

  void processChannel(Channel& c, float* samples, int numSamples) const noexcept {
    for (int i = 0; i < numSamples; ++i) {
      const float x = samples[i];

      // Sidechain band-pass (detector only; the audible path stays untouched).
      const float v3 = x - c.svfIc2;
      const float v1 = svfA1 * c.svfIc1 + svfA2 * v3;
      const float v2 = c.svfIc2 + svfA2 * c.svfIc1 + svfA3 * v3;
      c.svfIc1 = 2.0f * v1 - c.svfIc1;
      c.svfIc2 = 2.0f * v2 - c.svfIc2;
      const float highpassed = x - svfK * v1 - v2;
      c.lowpassState += lowpassCoeff * (highpassed - c.lowpassState);

      // Peak envelope: fast rise, slow fall.
      const float rectified = std::abs(c.lowpassState);
      c.envelope += (rectified > c.envelope ? detectorRiseCoeff : detectorFallCoeff) *
                    (rectified - c.envelope);

      // Hysteresis + hold state machine.
      switch (c.state) {
        case State::closed:
          if (c.envelope >= openThreshold)
            c.state = State::open;
          break;
        case State::open:
          if (c.envelope < closeThreshold) {
            c.state = State::holding;
            c.holdCounter = holdSamples;
          }
          break;
        case State::holding:
          if (c.envelope >= closeThreshold)
            c.state = State::open;  // tail came back up: no re-trigger penalty
          else if (--c.holdCounter <= 0)
            c.state = State::closed;
          break;
      }

      // Target gain: unity while open/holding; a cubic downward-expander
      // curve of the envelope while closed (env < openThreshold, so the
      // ratio is < 1 and the cube only ever attenuates).
      float targetGain = 1.0f;
      if (c.state == State::closed) {
        const float ratio = c.envelope * invOpenThreshold;
        targetGain = std::max(ratio * ratio * ratio, floorGain);
      }

      // Smooth the gain itself so opening never clicks and closing breathes.
      c.gain += (targetGain > c.gain ? attackCoeff : releaseCoeff) * (targetGain - c.gain);
      samples[i] = x * c.gain;
    }
  }

  float onePoleCoeff(float ms) const {
    if (ms <= 0.0f || sampleRate <= 0.0)
      return 1.0f;
    return 1.0f - std::exp(-1.0f / (0.001f * ms * static_cast<float>(sampleRate)));
  }

  double sampleRate = 48000.0;
  Params params;

  // Detector/gain coefficients (recomputed in prepare() and, per field, on
  // setParams() changes).
  float detectorRiseCoeff = 1.0f, detectorFallCoeff = 0.01f;
  float attackCoeff = 1.0f, releaseCoeff = 0.01f;
  int holdSamples = 0;
  float floorGain = 1.0e-4f;
  float svfK = 1.0f, svfA1 = 1.0f, svfA2 = 0.0f, svfA3 = 0.0f;
  float lowpassCoeff = 1.0f;
  float openThreshold = 1.0f, closeThreshold = 1.0f, invOpenThreshold = 1.0f;

  std::array<Channel, kMaxChannels> channels;
};

} // namespace bareamp
