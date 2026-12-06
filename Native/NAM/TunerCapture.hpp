#pragma once

#include <array>
#include <atomic>
#include <cstdint>

namespace bareamp {

// A single render producer and serial analysis consumer own opposite cursors.
class TunerCapture {
public:
    uint64_t setEnabled(bool enabled) noexcept
    {
        const auto previous = command.load(std::memory_order_relaxed);
        const auto next = ((previous & ~uint64_t{1}) + 2) | (enabled ? 1 : 0);
        command.store(next, std::memory_order_release);
        return next;
    }

    void push(const float* samples, uint32_t count) noexcept
    {
        const auto session = command.load(std::memory_order_acquire);
        if (!(session & 1)) return;
        const auto head = written.load(std::memory_order_relaxed);
        if (count > capacity - (head - read.load(std::memory_order_acquire))) {
            overruns.fetch_add(1, std::memory_order_release);
            return;
        }
        for (uint32_t i = 0; i < count; ++i) {
            buffer[(head + i) % capacity] = {samples[i], session};
        }
        written.store(head + count, std::memory_order_release);
    }

    // A negative result tells the worker to discard its detector history.
    int pop(float* samples, uint32_t count, uint64_t session) noexcept
    {
        if (command.load(std::memory_order_acquire) != session) return 0;
        auto tail = read.load(std::memory_order_relaxed);
        const auto lost = overruns.load(std::memory_order_acquire);
        const auto head = written.load(std::memory_order_acquire);
        if (lost != observedOverruns) {
            observedOverruns = lost;
            read.store(head, std::memory_order_release);
            return -1;
        }

        uint32_t copied = 0;
        for (; tail != head && copied < count; ++tail) {
            const auto& entry = buffer[tail % capacity];
            if (entry.session == session) samples[copied++] = entry.sample;
        }
        read.store(tail, std::memory_order_release);
        return static_cast<int>(copied);
    }

private:
    static constexpr uint32_t capacity = 8192;
    struct Sample { float sample; uint64_t session; };
    static_assert(std::atomic<uint64_t>::is_always_lock_free);
    std::array<Sample, capacity> buffer{};
    std::atomic<uint64_t> command{0}, written{0}, read{0}, overruns{0};
    uint64_t observedOverruns = 0;
};

} // namespace bareamp
