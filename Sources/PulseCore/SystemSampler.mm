#include "SystemSampler.hpp"

#import <Foundation/Foundation.h>
#import <IOKit/ps/IOPSKeys.h>
#import <IOKit/ps/IOPowerSources.h>

#include <net/if.h>
#include <net/if_mib.h>
#include <sys/socket.h>
#include <sys/sysctl.h>
#include <sys/time.h>

#include <algorithm>
#include <cstring>
#include <ctime>
#include <utility>
#include <vector>

namespace pulse {
namespace {

std::string readChipName() {
    char name[256]{};
    size_t size = sizeof(name);
    if (sysctlbyname("machdep.cpu.brand_string", name, &size, nullptr, 0) != 0 || size < 2)
        return "Mac";
    return std::string(name, strnlen(name, sizeof(name)));
}

double readUptime() {
    // Include time asleep, unlike NSProcessInfo.systemUptime.
    timeval boot{};
    size_t size = sizeof(boot);
    if (sysctlbyname("kern.boottime", &boot, &size, nullptr, 0) != 0 || boot.tv_sec <= 0)
        return NSProcessInfo.processInfo.systemUptime;
    return std::max(0.0, NSDate.date.timeIntervalSince1970 - boot.tv_sec - boot.tv_usec / 1e6);
}

std::string readThermalState() {
    switch (NSProcessInfo.processInfo.thermalState) {
        case NSProcessInfoThermalStateNominal: return "Nominal";
        case NSProcessInfoThermalStateFair: return "Fair";
        case NSProcessInfoThermalStateSerious: return "Serious";
        case NSProcessInfoThermalStateCritical: return "Critical";
        default: return "Unknown";
    }
}

std::optional<DiskUsage> readDisk() {
    // NSURL caches resource values. A fresh instance keeps subsequent polls live.
    NSURL *home = [NSURL fileURLWithPath:NSHomeDirectory() isDirectory:YES];
    NSDictionary *values = [home resourceValuesForKeys:@[
        NSURLVolumeTotalCapacityKey, NSURLVolumeAvailableCapacityKey,
        NSURLVolumeAvailableCapacityForImportantUsageKey
    ] error:nil];
    NSNumber *total = values[NSURLVolumeTotalCapacityKey];
    NSNumber *free = values[NSURLVolumeAvailableCapacityKey];
    NSNumber *important = values[NSURLVolumeAvailableCapacityForImportantUsageKey];
    if (total.longLongValue <= 0 || (!free && !important)) return std::nullopt;

    // APFS can also reclaim cached files. Fall back to ordinary free bytes
    // when the system doesn't report reclaimable space.
    auto available = std::max(free.longLongValue, important.longLongValue);
    return DiskUsage{total.unsignedLongLongValue,
                     static_cast<std::uint64_t>(std::clamp(available, 0LL, total.longLongValue))};
}

std::optional<BatteryStatus> readBattery() {
    id info = CFBridgingRelease(IOPSCopyPowerSourcesInfo());
    if (!info) return std::nullopt;
    NSArray *sources = CFBridgingRelease(IOPSCopyPowerSourcesList((__bridge CFTypeRef)info));
    for (id source in sources) {
        NSDictionary *details = (__bridge NSDictionary *)IOPSGetPowerSourceDescription(
            (__bridge CFTypeRef)info, (__bridge CFTypeRef)source);
        if (![details[@kIOPSTypeKey] isEqualToString:@kIOPSInternalBatteryType] ||
            ![details[@kIOPSIsPresentKey] boolValue]) continue;
        NSNumber *current = details[@kIOPSCurrentCapacityKey];
        NSNumber *maximum = details[@kIOPSMaxCapacityKey];
        if (!current || current.doubleValue < 0 || maximum.doubleValue <= 0) continue;
        return BatteryStatus{
            std::min(1.0, current.doubleValue / maximum.doubleValue),
            static_cast<bool>([details[@kIOPSIsChargingKey] boolValue]),
            static_cast<bool>([details[@kIOPSPowerSourceStateKey] isEqualToString:@kIOPSACPowerValue])
        };
    }
    return std::nullopt;
}

std::optional<detail::InterfaceCounters> readInterfaces() {
    // One 64-bit counter pair per interface, independent of IP address count.
    int mib[] = {CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFALLDATA, 0, IFDATA_GENERAL};
    size_t bytes = 0;
    if (sysctl(mib, 6, nullptr, &bytes, nullptr, 0) != 0 || !bytes || bytes % sizeof(ifmibdata))
        return std::nullopt;
    std::vector<ifmibdata> rows(bytes / sizeof(ifmibdata));
    if (sysctl(mib, 6, rows.data(), &bytes, nullptr, 0) != 0) return std::nullopt;
    rows.resize(bytes / sizeof(ifmibdata));

    detail::InterfaceCounters counters;
    constexpr unsigned required = IFF_UP | IFF_RUNNING;
    for (const auto &row : rows) {
        if ((row.ifmd_flags & required) != required) continue;
        std::string name(row.ifmd_name, strnlen(row.ifmd_name, sizeof(row.ifmd_name)));
        // Wired and Wi-Fi links carry the actual traffic. Including tunnels
        // and bridges as well would count many packets a second time.
        if (!name.starts_with("en")) continue;
        counters[name] = {row.ifmd_data.ifi_ibytes, row.ifmd_data.ifi_obytes};
    }
    return counters;
}

} // namespace

std::optional<NetworkRate> detail::NetworkTracker::update(
    std::optional<InterfaceCounters> counters, double time) {
    auto baseline = std::exchange(previous, std::move(counters));
    const double elapsed = time - std::exchange(lastTime, time);
    if (!baseline || !previous || elapsed <= 0) return std::nullopt;

    double received = 0, sent = 0;
    for (const auto &[name, value] : *previous) {
        auto old = baseline->find(name);
        // New or reset interfaces need a fresh baseline.
        if (old == baseline->end() || value.received < old->second.received ||
            value.sent < old->second.sent) continue;
        received += static_cast<double>(value.received - old->second.received);
        sent += static_cast<double>(value.sent - old->second.sent);
    }
    return NetworkRate{received / elapsed, sent / elapsed};
}

SystemSample SystemSampler::sample() {
    @autoreleasepool {
        static const std::string chipName = readChipName();
        auto counters = readInterfaces();
        const double now = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / 1e9;
        auto rate = network.update(std::move(counters), now);

        // Capacity and charge move slowly. Avoid polling disk and power
        // services on every network tick, especially with the popover closed.
        if (now >= nextDiskCheck) {
            disk = readDisk();
            nextDiskCheck = now + 30;
        }
        if (now >= nextPowerCheck) {
            battery = readBattery();
            nextPowerCheck = now + 5;
        }
        return {disk, rate, battery, readUptime(), readThermalState(), chipName, cooling.sample(now)};
    }
}

} // namespace pulse
