#pragma once

#include <cstdint>
#include <memory>
#include <optional>
#include <span>
#include <vector>

namespace pulse {

struct CoolingSample {
    std::optional<double> cpuCelsius;
    bool hottestSensor = false;
    // Unknown fan count, a confirmed fanless machine, and a stopped fan are
    // different states. Preserve the index even when an individual read fails.
    using Speeds = std::vector<std::optional<double>>;
    std::optional<Speeds> fanRPM;

    std::optional<double> fastestFan() const;
};

class CoolingSampler {
public:
    CoolingSampler();
    ~CoolingSampler();
    CoolingSample sample(double now);

private:
    class Connection;
    std::unique_ptr<Connection> connection;
    double nextAttempt = 0;
};

namespace detail {
enum class Sensor { temperature, rpm, fanCount };

constexpr uint32_t code(const char (&key)[5]) {
    return (uint32_t(key[0]) << 24) | (uint32_t(key[1]) << 16) | (uint32_t(key[2]) << 8) | uint32_t(key[3]);
}

std::optional<double> decodeSensor(Sensor sensor, uint32_t type, std::span<const uint8_t> payload);
} // namespace detail
} // namespace pulse
