#pragma once

#include "CoolingSampler.hpp"

#include <cstdint>
#include <optional>
#include <string>
#include <unordered_map>

namespace pulse {

struct DiskUsage {
    std::uint64_t totalBytes, availableBytes;
};

struct NetworkRate {
    double downloadBytesPerSecond, uploadBytesPerSecond;
};

struct BatteryStatus {
    double fraction;
    bool isCharging, onACPower;
};

struct SystemSample {
    std::optional<DiskUsage> disk;
    std::optional<NetworkRate> network;
    std::optional<BatteryStatus> battery;
    double uptime = 0;
    std::string thermalState;
    std::string chipName;
    CoolingSample cooling;
};

namespace detail {

struct InterfaceBytes {
    std::uint64_t received, sent;
};
using InterfaceCounters = std::unordered_map<std::string, InterfaceBytes>;

class NetworkTracker {
public:
    std::optional<NetworkRate> update(std::optional<InterfaceCounters> counters, double time);

private:
    std::optional<InterfaceCounters> previous;
    double lastTime = 0;
};

} // namespace detail

// Keep this instance on one sampling queue so each tick has a consistent baseline.
class SystemSampler {
public:
    SystemSample sample();

private:
    detail::NetworkTracker network;
    CoolingSampler cooling;
    std::optional<DiskUsage> disk;
    std::optional<BatteryStatus> battery;
    double nextDiskCheck = 0;
    double nextPowerCheck = 0;
};

} // namespace pulse
