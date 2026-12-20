#include "ResourceSampler.hpp"

#include <cassert>
#include <chrono>
#include <cmath>
#include <iostream>
#include <thread>

using pulse::detail::CoreTicks;
using pulse::detail::cpuLoad;
using pulse::detail::memoryUsage;

int main() {
    const CoreTicks previous[] = {{900, 100}, {20, 40}};
    const CoreTicks current[] = {{925, 175}, {70, 40}};
    const auto load = cpuLoad(previous, current);
    assert(load.cpuFraction == 0.5); // Weighted by elapsed ticks across all cores.
    assert((load.coreFractions == std::vector<double>{0.25, 1.0}));

    const CoreTicks reset[] = {{2, 5}, {7, 8}};
    const CoreTicks fewer[] = {{2, 5}};
    assert(!cpuLoad({}, previous).cpuFraction);
    assert(!cpuLoad(previous, {}).cpuFraction);
    assert(!cpuLoad(previous, previous).cpuFraction);
    assert(!cpuLoad(previous, fewer).cpuFraction);
    assert(!cpuLoad(previous, reset).cpuFraction);

    const CoreTicks beforeWrap[] = {{UINT32_MAX - 1, 20}, {2, 10}};
    const CoreTicks afterWrap[] = {{2, 24}, {2, 10}};
    const auto wrapped = cpuLoad(beforeWrap, afterWrap);
    assert(wrapped.cpuFraction == 0.5);
    assert((wrapped.coreFractions == std::vector<double>{0.5, 0.0}));

    const auto memory = memoryUsage({75, 15, 5, 10}, 16384, 100 * 16384, 8192);
    assert(memory && memory->usedBytes == 75 * 16384);
    assert(memory->fraction == 0.75);
    assert(memory->wiredBytes == 5 * 16384);
    assert(memory->compressedBytes == 10 * 16384);
    assert(memory->swapUsedBytes == 8192);
    const auto inconsistent = memoryUsage({10, 15, 2, 0}, 4096, 16384, std::nullopt);
    assert(inconsistent && inconsistent->usedBytes == 8192 && !inconsistent->swapUsedBytes);
    assert(memoryUsage({10, 1, 3, 0}, 4096, 8192, 0)->fraction == 1.0);
    assert(!memoryUsage({}, 4096, 0, 0));
    assert(!memoryUsage({}, 0, 4096, 0));

    pulse::ResourceSampler sampler;
    const auto first = sampler.sample();
    assert(!first.cpuFraction && first.coreFractions.empty());
    std::this_thread::sleep_for(std::chrono::milliseconds(200));
    const auto live = sampler.sample();
    assert(live.cpuFraction && *live.cpuFraction >= 0.0 && *live.cpuFraction <= 1.0);
    assert(!live.coreFractions.empty());
    for (double fraction : live.coreFractions) assert(fraction >= 0.0 && fraction <= 1.0);
    assert(live.memory && live.memory->totalBytes > 0 && live.memory->usedBytes > 0);
    assert(live.memory->fraction > 0.0 && live.memory->fraction <= 1.0);
    std::cout << "CPU " << std::round(*live.cpuFraction * 100) << "% across "
              << live.coreFractions.size() << " cores, RAM " << live.memory->usedBytes
              << " of " << live.memory->totalBytes << " bytes\n";
}
