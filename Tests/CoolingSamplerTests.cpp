#include "CoolingSampler.hpp"

#include <array>
#include <bit>
#include <cassert>
#include <cmath>
#include <iostream>
#include <limits>

using pulse::CoolingSample;
using pulse::detail::Sensor;
using pulse::detail::code;
using pulse::detail::decodeSensor;

static void testFormats() {
    auto number = [](Sensor sensor, float value) {
        return decodeSensor(sensor, code("flt "), std::bit_cast<std::array<uint8_t, 4>>(value));
    };
    assert(number(Sensor::temperature, 56.25f) == 56.25);
    assert(number(Sensor::rpm, 0) == 0);
    assert(number(Sensor::rpm, 1803.5f) == 1803.5);
    assert(!number(Sensor::temperature, 0));
    assert(!number(Sensor::temperature, 180));
    assert(!number(Sensor::temperature, std::numeric_limits<float>::quiet_NaN()));
    assert(!number(Sensor::rpm, std::numeric_limits<float>::infinity()));
    assert(!number(Sensor::rpm, -1));

    const uint8_t temp[] = {0x3b, 0x80}, rpm[] = {0x1f, 0x40}, negative[] = {0xff, 0x80};
    assert(decodeSensor(Sensor::temperature, code("sp78"), temp) == 59.5);
    assert(!decodeSensor(Sensor::temperature, code("sp78"), negative));
    assert(decodeSensor(Sensor::rpm, code("fpe2"), rpm) == 2000);
    assert(!decodeSensor(Sensor::rpm, code("sp78"), rpm));
    assert(!decodeSensor(Sensor::rpm, code("flt "), rpm));
    assert(!decodeSensor(Sensor::rpm, code("????"), rpm));
    const uint8_t two[] = {2}, zero[] = {0}, bad[] = {255};
    assert(decodeSensor(Sensor::fanCount, code("ui8 "), two) == 2);
    assert(decodeSensor(Sensor::fanCount, code("ui8 "), zero) == 0);
    assert(!decodeSensor(Sensor::fanCount, code("ui8 "), bad));
    assert(!decodeSensor(Sensor::fanCount, code("ui8 "), {}));
}

static void testFanStates() {
    CoolingSample sample;
    assert(!sample.fastestFan());
    sample.fanRPM = CoolingSample::Speeds{};
    assert(!sample.fastestFan());
    sample.fanRPM = CoolingSample::Speeds{0, 0};
    assert(sample.fastestFan() == 0);
    sample.fanRPM = CoolingSample::Speeds{0, std::nullopt};
    assert(!sample.fastestFan());
    sample.fanRPM = CoolingSample::Speeds{std::nullopt, 1800};
    assert(sample.fastestFan() == 1800);
    sample.fanRPM = CoolingSample::Speeds{2270, 1940};
    assert(sample.fastestFan() == 2270);
}

int main() {
    testFormats();
    testFanStates();
    pulse::CoolingSampler reader;
    for (int i = 0; i < 2; ++i) {
        auto result = reader.sample(i * 2);
        std::cout << "CPU ";
        if (result.cpuCelsius) {
            assert(*result.cpuCelsius > 0 && *result.cpuCelsius <= 130);
            std::cout << *result.cpuCelsius << " C" << (result.hottestSensor ? " (peak)" : "");
        } else std::cout << "unavailable";
        if (result.fanRPM) {
            std::cout << ", " << result.fanRPM->size() << " fans";
            for (auto rpm : *result.fanRPM) {
                if (rpm) {
                    assert(*rpm >= 0 && *rpm <= 30000);
                    std::cout << " " << *rpm << " RPM";
                } else std::cout << " unavailable";
            }
        } else std::cout << ", fans unavailable";
        std::cout << '\n';
    }
}
