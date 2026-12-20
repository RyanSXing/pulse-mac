#pragma once

#include <cstdint>
#include <optional>
#include <span>
#include <vector>

namespace pulse {

struct MemoryUsage {
    std::uint64_t usedBytes;
    std::uint64_t totalBytes;
    std::uint64_t compressedBytes;
    std::uint64_t wiredBytes;
    std::optional<std::uint64_t> swapUsedBytes;
    double fraction;
};

struct ResourceSample {
    std::optional<double> cpuFraction;
    std::vector<double> coreFractions;
    std::optional<MemoryUsage> memory;
};

namespace detail {
struct CoreTicks {
    std::uint32_t busy;
    std::uint32_t idle;
};

struct PageCounts {
    std::uint32_t anonymous;
    std::uint32_t purgeable;
    std::uint32_t wired;
    std::uint32_t compressed;
};

ResourceSample cpuLoad(std::span<const CoreTicks> previous, std::span<const CoreTicks> current);
std::optional<MemoryUsage> memoryUsage(PageCounts pages, std::uint64_t pageSize,
                                       std::uint64_t totalBytes, std::optional<std::uint64_t> swap);
} // namespace detail

// Keep one instance per sampling loop. Its first sample establishes a CPU baseline.
class ResourceSampler {
public:
    ResourceSample sample();

private:
    std::vector<detail::CoreTicks> previous_;
};

} // namespace pulse
