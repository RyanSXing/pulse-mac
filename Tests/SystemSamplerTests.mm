#include "SystemSampler.hpp"

#include <cassert>
#include <cmath>
#include <iostream>

using namespace pulse;
using detail::InterfaceCounters;
using detail::NetworkTracker;

static void testNetworkRate() {
    NetworkTracker tracker;
    constexpr std::uint64_t base = 1ULL << 45;
    InterfaceCounters counters{{"en0", {base, 100}}, {"en5", {25, base}}};
    assert(!tracker.update(counters, 1));

    counters["en0"] = {base + 80, 120};
    counters["en5"] = {45, base + 10};
    auto rate = tracker.update(counters, 3.5);
    assert(rate && rate->downloadBytesPerSecond == 40 && rate->uploadBytesPerSecond == 12);

    // Don't include the lifetime totals of a newly attached interface or
    // turn a counter reset into an unsigned underflow.
    counters.erase("en5");
    counters["en0"] = {2, 3};
    counters["en3"] = {base, base};
    rate = tracker.update(counters, 4.5);
    assert(rate && rate->downloadBytesPerSecond == 0 && rate->uploadBytesPerSecond == 0);

    counters["en0"] = {10, 30};
    rate = tracker.update(counters, 5.5);
    assert(rate && rate->downloadBytesPerSecond == 8 && rate->uploadBytesPerSecond == 27);
    assert(!tracker.update(counters, 5.5));
    assert(!tracker.update(std::nullopt, 6.5));
    assert(!tracker.update(counters, 7.5));
    rate = tracker.update(InterfaceCounters{}, 8.5);
    assert(rate && rate->downloadBytesPerSecond == 0 && rate->uploadBytesPerSecond == 0);
}

static void testSystemSample() {
    SystemSampler sampler;
    assert(!sampler.sample().network);
    auto sample = sampler.sample();
    assert(sample.uptime > 0 && std::isfinite(sample.uptime));
    assert(!sample.chipName.empty() && !sample.thermalState.empty());
    if (sample.disk) {
        assert(sample.disk->totalBytes > 0);
        assert(sample.disk->availableBytes <= sample.disk->totalBytes);
    }
    if (sample.network) {
        assert(sample.network->downloadBytesPerSecond >= 0);
        assert(sample.network->uploadBytesPerSecond >= 0);
    }
    if (sample.battery) {
        assert(sample.battery->fraction >= 0 && sample.battery->fraction <= 1);
    }
    std::cout << "System sampler passed (" << sample.chipName << ", " << sample.thermalState
              << ", disk " << (sample.disk ? "available" : "unavailable")
              << ", network " << (sample.network ? "available" : "unavailable")
              << ", battery " << (sample.battery ? "available" : "unavailable") << ")\n";
}

int main() {
    testNetworkRate();
    testSystemSample();
}
