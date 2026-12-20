#include "History.hpp"
#include <cassert>
#include <cmath>

int main() {
    pulse::History history;
    assert(history.last(60).points.empty());
    history.record(10, .7);
    assert(history.last(60).average == .7);
    history.record(11, .1);
    history.record(16, .4);
    const auto window = history.last(60);
    assert(window.duration == 6 && history.last(2).duration == 2);
    assert(history.last(0).points.empty());
    assert(std::abs(window.average - .35) < 1e-9);
    assert(window.peak == .7 && window.points.size() == 3);
    assert(history.last(2).average == .4);

    for (int i = 17; i <= 400; ++i) history.record(i, .3);
    assert(history.last(60).points.size() == 61);
    assert(history.last(300).points.size() == 301);
    history.record(800, .2); // sleep
    assert(history.last(60).points.size() == 1);
    assert(history.last(60).duration == 0);
    history.record(801, std::nullopt);
    assert(history.last(60).points.empty());
}
