#pragma once
#import <AppKit/AppKit.h>

#include "History.hpp"
#include "ResourceSampler.hpp"
#include "SystemSampler.hpp"

namespace pulse {
struct Metrics {
    ResourceSample resources;
    SystemSample system;
    History cpuHistory;
    History ramHistory;
    History temperatureHistory;
    History fanHistory;

    void update(const ResourceSample &resourceSample, const SystemSample &systemSample, double now) {
        resources = resourceSample;
        system = systemSample;
        cpuHistory.record(now, resources.cpuFraction);
        ramHistory.record(now, resources.memory ? std::optional(resources.memory->fraction) : std::nullopt);
        temperatureHistory.record(now, system.cooling.cpuCelsius);
        fanHistory.record(now, system.cooling.fastestFan());
    }
};
}

@interface Dashboard : NSView
@property(copy) void (^onResize)(NSSize size);
@property(copy) void (^onPin)(BOOL pinned);
@property(copy) void (^onSettings)(NSButton *sender);
@property(copy) void (^onOpenMonitor)(void);
@property(readonly) BOOL pinned;
- (void)refresh:(const pulse::Metrics &)metrics span:(NSInteger)span;
- (void)reset;
@end
