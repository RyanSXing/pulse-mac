#pragma once

#include <algorithm>
#include <deque>
#include <optional>
#include <vector>

namespace pulse {

// Each sample describes the interval ending at its timestamp, in seconds.
// Keep the raw timestamps so changing the refresh rate doesn't distort the graph.
class History {
public:
    struct Point { double time, value; };
    struct Window {
        std::vector<Point> points;
        double average = 0;
        double peak = 0;
        double duration = 0;
    };

    void record(double time, std::optional<double> value) {
        if (!value || (!samples.empty() &&
                       (time <= samples.back().time || time - samples.back().time > 12))) {
            samples.clear();
        }
        if (!value) return;
        // Store the sampler's native unit (fraction, degrees Celsius, or RPM).
        samples.push_back({time, *value});
        while (samples.size() > 1 && samples[1].time <= time - 300) samples.pop_front();
    }

    Window last(double seconds) const {
        Window window;
        if (samples.empty() || seconds <= 0) return window;
        const double start = samples.back().time - seconds;
        auto it = std::lower_bound(samples.begin(), samples.end(), start,
                                   [](Point point, double t) { return point.time < t; });
        double weighted = 0;
        window.points.reserve(samples.end() - it);
        for (; it != samples.end(); ++it) {
            window.points.push_back(*it);
            window.peak = std::max(window.peak, it->value);
            if (it != samples.begin()) {
                const double elapsed = it->time - std::max(start, (it - 1)->time);
                weighted += elapsed * it->value;
                window.duration += elapsed;
            }
        }
        window.average = window.duration ? weighted / window.duration : samples.back().value;
        return window;
    }

private:
    std::deque<Point> samples;
};

} // namespace pulse
