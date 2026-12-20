#include "CoolingSampler.hpp"
#include <IOKit/IOKitLib.h>

#include <algorithm>
#include <bit>
#include <cmath>
#include <cstddef>
#include <cstring>
#include <unordered_map>

namespace pulse {
using detail::code;
using detail::Sensor;

std::optional<double> CoolingSample::fastestFan() const {
    if (!fanRPM || fanRPM->empty()) return std::nullopt;
    double maximum = 0;
    bool complete = true;
    for (auto rpm : *fanRPM) {
        if (rpm) maximum = std::max(maximum, *rpm);
        else complete = false;
    }
    if (!complete && maximum == 0) return std::nullopt;
    return maximum;
}

std::optional<double> detail::decodeSensor(Sensor sensor, uint32_t type, std::span<const uint8_t> payload) {
    if (sensor == Sensor::fanCount) {
        if (type != code("ui8 ") || payload.size() != 1 || payload[0] > 10) return std::nullopt;
        return payload[0];
    }
    double value;
    if (type == code("flt ") && payload.size() == 4) {
        // The CPU and fan sensors on Apple Silicon use native floats.
        float number;
        std::memcpy(&number, payload.data(), sizeof(number));
        value = number;
    } else if (payload.size() == 2) {
        // Older controllers use big-endian fixed-point values.
        const uint16_t raw = uint16_t(payload[0]) << 8 | payload[1];
        if (sensor == Sensor::temperature && type == code("sp78")) {
            value = std::bit_cast<int16_t>(raw) / 256.0;
        } else if (sensor == Sensor::rpm && type == code("fpe2")) {
            value = raw / 4.0;
        } else return std::nullopt;
    } else return std::nullopt;

    if (!std::isfinite(value)) return std::nullopt;
    if (sensor == Sensor::temperature && (value < 1 || value > 130)) return std::nullopt;
    if (sensor == Sensor::rpm && (value < 0 || value > 30000)) return std::nullopt;
    return value;
}

namespace {
// The AppleSMC user client uses a fixed 80-byte layout. Only the two read
// operations are used here. Never send mode, target-speed or control requests.
struct KeyInfo {
    uint32_t size;
    uint32_t type;
    uint8_t attributes;
    uint8_t reserved[3];
};
struct Packet {
    uint32_t key;
    uint8_t reserved[24];
    KeyInfo info;
    uint8_t result, status, command, padding;
    uint32_t index;
    uint8_t payload[32];
};
static_assert(sizeof(Packet) == 80 && offsetof(Packet, info) == 28 &&
              offsetof(Packet, command) == 42 && offsetof(Packet, payload) == 48);
constexpr uint8_t readInfo = 9, readBytes = 5;
} // namespace

class CoolingSampler::Connection {
public:
    Connection() {
        auto service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
        if (!service) return;
        if (IOServiceOpen(service, mach_task_self(), 0, &port) != KERN_SUCCESS)
            port = IO_OBJECT_NULL;
        IOObjectRelease(service);
    }

    ~Connection() { if (port) IOServiceClose(port); }
    Connection(const Connection &) = delete;
    Connection &operator=(const Connection &) = delete;

    bool usable() const { return port && !failed; }

    CoolingSample sample() {
        CoolingSample out;
        out.cpuCelsius = read(code("TCMb"), Sensor::temperature);
        if (!out.cpuCelsius) {
            out.cpuCelsius = read(code("TCMz"), Sensor::temperature);
            out.hottestSensor = out.cpuCelsius.has_value();
        }
        if (!out.cpuCelsius) out.cpuCelsius = read(code("TC0D"), Sensor::temperature);

        if (!count) {
            if (auto value = read(code("FNum"), Sensor::fanCount)) count = static_cast<size_t>(*value);
        }
        if (count) {
            auto &fans = out.fanRPM.emplace(*count);
            for (size_t i = 0; i < fans.size(); ++i) {
                char name[] = "F0Ac";
                name[1] = static_cast<char>('0' + i);
                fans[i] = read(code(name), Sensor::rpm);
            }
        }
        return out;
    }

private:
    bool query(const Packet &input, Packet &output) {
        if (!port) return false;
        size_t size = sizeof(output);
        const auto status = IOConnectCallStructMethod(port, 2, &input, sizeof(input), &output, &size);
        // A missing or restricted key shouldn't hide the other sensors.
        if (status == kIOReturnNotOpen || status == kIOReturnNoDevice ||
            status == MACH_SEND_INVALID_DEST) failed = true;
        return status == KERN_SUCCESS && size == sizeof(output) && output.result == 0;
    }

    std::optional<double> read(uint32_t key, Sensor sensor) {
        Packet request{};
        request.key = key;
        // Cache the layout of each key, never the live measurement.
        auto it = metadata.find(key);
        if (it == metadata.end()) {
            Packet description{};
            request.command = readInfo;
            if (!query(request, description) || !description.info.size ||
                description.info.size > sizeof(Packet::payload)) return std::nullopt;
            it = metadata.emplace(key, description.info).first;
        }
        request.info = it->second;

        Packet response{};
        request.command = readBytes;
        if (!query(request, response)) return std::nullopt;
        return detail::decodeSensor(sensor, request.info.type, {response.payload, request.info.size});
    }

    io_connect_t port = IO_OBJECT_NULL;
    bool failed = false;
    std::optional<size_t> count;
    std::unordered_map<uint32_t, KeyInfo> metadata;
};

CoolingSampler::CoolingSampler() = default;
CoolingSampler::~CoolingSampler() = default;

CoolingSample CoolingSampler::sample(double now) {
    if (now < nextAttempt) return {};
    if (!connection) connection = std::make_unique<Connection>();
    auto result = connection->usable() ? connection->sample() : CoolingSample{};
    if (!connection->usable() || (!result.cpuCelsius && !result.fanRPM)) {
        // A sleeping controller or a denied connection shouldn't cause a tight retry loop.
        connection.reset();
        nextAttempt = now + 15;
    }
    return result;
}
} // namespace pulse
