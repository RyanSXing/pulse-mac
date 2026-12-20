#include "ResourceSampler.hpp"

#include <mach/mach.h>
#include <sys/sysctl.h>

#include <algorithm>
#include <limits>
#include <memory>
#include <utility>

namespace pulse {
namespace {

std::vector<detail::CoreTicks> readCPU(host_t host) {
    natural_t coreCount = 0;
    processor_info_array_t values = nullptr;
    mach_msg_type_number_t count = 0;
    if (host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &coreCount, &values, &count)
            != KERN_SUCCESS || !values) {
        return {};
    }
    const auto release = [count](integer_t* data) {
        vm_deallocate(mach_task_self(), reinterpret_cast<vm_address_t>(data), count * sizeof(*data));
    };
    std::unique_ptr<integer_t, decltype(release)> buffer(values, release);
    if (coreCount > count / CPU_STATE_MAX) return {};

    std::vector<detail::CoreTicks> cores;
    cores.reserve(coreCount);
    for (natural_t i = 0; i < coreCount; ++i) {
        const auto* ticks = values + i * CPU_STATE_MAX;
        const auto busy = static_cast<std::uint32_t>(ticks[CPU_STATE_USER])
                        + static_cast<std::uint32_t>(ticks[CPU_STATE_SYSTEM])
                        + static_cast<std::uint32_t>(ticks[CPU_STATE_NICE]);
        cores.push_back({busy, static_cast<std::uint32_t>(ticks[CPU_STATE_IDLE])});
    }
    return cores;
}

std::optional<std::uint64_t> readSwap() {
    xsw_usage swap{};
    std::size_t size = sizeof(swap);
    if (sysctlbyname("vm.swapusage", &swap, &size, nullptr, 0) != 0 || size != sizeof(swap)) {
        return std::nullopt;
    }
    return swap.xsu_used;
}

std::optional<MemoryUsage> readMemory(host_t host) {
    host_basic_info_data_t info{};
    mach_msg_type_number_t count = HOST_BASIC_INFO_COUNT;
    if (host_info(host, HOST_BASIC_INFO, reinterpret_cast<host_info_t>(&info), &count)
            != KERN_SUCCESS) {
        return std::nullopt;
    }
    vm_statistics64_data_t stats{};
    count = HOST_VM_INFO64_COUNT;
    if (host_statistics64(host, HOST_VM_INFO64, reinterpret_cast<host_info64_t>(&stats), &count)
            != KERN_SUCCESS || count < HOST_VM_INFO64_REV1_COUNT) {
        return std::nullopt;
    }
    return detail::memoryUsage(
        {stats.internal_page_count, stats.purgeable_count, stats.wire_count, stats.compressor_page_count},
        vm_kernel_page_size, info.max_mem, readSwap());
}

} // namespace

ResourceSample detail::cpuLoad(std::span<const CoreTicks> previous, std::span<const CoreTicks> current) {
    if (previous.size() != current.size()) return {};
    ResourceSample result;
    result.coreFractions.reserve(current.size());
    std::uint64_t busyTotal = 0;
    std::uint64_t tickTotal = 0;
    for (std::size_t i = 0; i < current.size(); ++i) {
        // Mach counters wrap at 32 bits. A huge delta indicates that the
        // counters reset and we should wait for a new baseline.
        const auto busy = current[i].busy - previous[i].busy;
        const auto idle = current[i].idle - previous[i].idle;
        constexpr auto maxDelta = std::numeric_limits<std::uint32_t>::max() / 2;
        if (busy > maxDelta || idle > maxDelta) return {};
        const std::uint64_t total = std::uint64_t{busy} + idle;
        busyTotal += busy;
        tickTotal += total;
        result.coreFractions.push_back(total ? double(busy) / total : 0.0);
    }
    if (!tickTotal) return {};
    result.cpuFraction = double(busyTotal) / tickTotal;
    return result;
}

std::optional<MemoryUsage> detail::memoryUsage(PageCounts pages, std::uint64_t pageSize,
                                               std::uint64_t totalBytes, std::optional<std::uint64_t> swap) {
    if (!totalBytes || !pageSize) return std::nullopt;
    // File-backed caches and purgeable pages are reclaimable. Count the RAM
    // occupied by the compressor, not the uncompressed size of its contents.
    const auto appPages = pages.anonymous - std::min(pages.anonymous, pages.purgeable);
    const auto wired = pages.wired * pageSize;
    const auto compressed = pages.compressed * pageSize;
    const auto used = std::min(totalBytes, appPages * pageSize + wired + compressed);
    return MemoryUsage{used, totalBytes, compressed, wired, swap, double(used) / totalBytes};
}

ResourceSample ResourceSampler::sample() {
    const auto host = mach_host_self();
    auto current = readCPU(host);
    auto memory = readMemory(host);
    mach_port_deallocate(mach_task_self(), host);
    auto result = detail::cpuLoad(previous_, current);
    previous_ = std::move(current);
    result.memory = memory;
    return result;
}

} // namespace pulse
