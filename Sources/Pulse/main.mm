#import "Dashboard.h"
#import "MenuBar.h"
#import "Preferences.h"

#include <ctime>

namespace {
NSString *percentage(std::optional<double> fraction) {
    return fraction ? [NSString stringWithFormat:@"%.0f%%", *fraction * 100] : @"—";
}

NSString *fanSpeed(const pulse::CoolingSample &cooling) {
    if (!cooling.fanRPM) return @"—";
    if (cooling.fanRPM->empty()) return @"Fanless";
    auto fastest = cooling.fastestFan();
    if (!fastest) return @"—";
    if (*fastest > 0) return [NSString stringWithFormat:@"%.0f RPM", *fastest];
    return @"Off";
}
}

@interface PulseApp : NSObject <NSApplicationDelegate, NSPopoverDelegate>
@end

@implementation PulseApp {
    NSStatusItem *_item;
    NSArray<NSString *> *_lastCombinedReadings;
    NSPopover *_popover;
    Dashboard *_dashboard;
    Preferences *_preferences;
    dispatch_source_t _timer;
    NSInteger _interval;
    pulse::ResourceSampler _resources;
    pulse::SystemSampler _system;
    pulse::Metrics _metrics;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    _preferences = [Preferences new];
    _item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    _item.autosaveName = @"Pulse";
    _item.button.target = self;
    _item.button.action = @selector(toggle:);
    _item.button.font = [NSFont monospacedDigitSystemFontOfSize:12.5 weight:NSFontWeightMedium];
    __weak PulseApp *weakSelf = self;
    _preferences.onChange = ^{ [weakSelf applyPreferences]; };
    [self startSampling];
    [self applyPreferences];

    if ([NSProcessInfo.processInfo.arguments containsObject:@"--show"]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
            [weakSelf showDashboard];
        });
    }
}

- (void)startSampling {
    dispatch_queue_t queue = dispatch_queue_create("local.pulse.sampling",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    _timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
    // Counter deltas need a baseline. Prime on the same queue as every later sample.
    dispatch_async(queue, ^{
        @autoreleasepool {
            self->_resources.sample();
            self->_system.sample();
        }
    });
    __weak PulseApp *weakSelf = self;
    dispatch_source_set_event_handler(_timer, ^{ [weakSelf sample]; });
    dispatch_resume(_timer);
}

- (void)sample {
    @autoreleasepool {
        auto resources = _resources.sample();
        auto system = _system.sample();
        const double now = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / 1e9;
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_metrics.update(resources, system, now);
            [self refresh];
        });
    }
}

- (void)applyPreferences {
    if (_interval != _preferences.interval) {
        _interval = _preferences.interval;
        dispatch_source_set_timer(_timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 3),
                                  _interval * NSEC_PER_SEC, NSEC_PER_MSEC * 100);
    }
    PulseDisplay mode = _preferences.display;
    NSString *glyph = @"cpu";
    CGFloat length = 70;
    switch (mode) {
        case PulseDisplayCPU: break;
        case PulseDisplayMemory: glyph = @"memorychip"; break;
        case PulseDisplayBoth:
        case PulseDisplaySummary:
            glyph = nil;
            length = NSVariableStatusItemLength;
            break;
        case PulseDisplayIcon: length = NSSquareStatusItemLength; break;
        case PulseDisplayTemperature: glyph = @"flame.fill"; length = 76; break;
        case PulseDisplayFan: glyph = @"fanblades"; length = 104; break;
    }
    _lastCombinedReadings = nil;
    if (glyph) {
        NSImage *image = [NSImage imageWithSystemSymbolName:glyph accessibilityDescription:nil];
        _item.button.image = [image imageWithSymbolConfiguration:
            [NSImageSymbolConfiguration configurationWithPointSize:14 weight:NSFontWeightMedium]];
        _item.button.imagePosition = mode == PulseDisplayIcon ? NSImageOnly : NSImageLeading;
    } else {
        _item.button.title = @"";
        _item.button.imagePosition = NSImageOnly;
    }
    _item.length = length;
    [self refresh];
}

- (void)refresh {
    const auto &resources = _metrics.resources;
    const auto &cooling = _metrics.system.cooling;
    NSString *cpu = percentage(resources.cpuFraction);
    NSString *ram = resources.memory ? percentage(resources.memory->fraction) : @"—";
    NSString *temperature = cooling.cpuCelsius
        ? [NSString stringWithFormat:@"%.0f°C", *cooling.cpuCelsius] : @"—";
    NSString *fan = fanSpeed(cooling);
    NSString *title = @"";
    const PulseDisplay mode = _preferences.display;
    switch (mode) {
        case PulseDisplayCPU: title = cpu; break;
        case PulseDisplayMemory: title = ram; break;
        case PulseDisplayBoth:
        case PulseDisplaySummary: {
            const bool showTemp = mode == PulseDisplaySummary;
            NSArray *readings = showTemp ? @[cpu, ram, temperature] : @[cpu, ram];
            if (![_lastCombinedReadings isEqualToArray:readings]) {
                _lastCombinedReadings = readings;
                _item.button.image = pulse::combinedImage(_item.button.font, cpu, ram, showTemp ? temperature : nil);
            }
            break;
        }
        case PulseDisplayIcon: break;
        case PulseDisplayTemperature: title = temperature; break;
        case PulseDisplayFan: title = fan; break;
    }
    if (![_item.button.title isEqual:title]) _item.button.title = title;
    NSString *fanInfo = cooling.fanRPM && cooling.fanRPM->empty() ? fan :
        [NSString stringWithFormat:@"%@ %@", cooling.fanRPM && cooling.fanRPM->size() > 1
            ? @"Fastest fan" : @"Fan", fan];
    NSString *description = [NSString stringWithFormat:
        @"CPU %@  ·  Memory %@\nCPU temperature %@  ·  %@", cpu, ram, temperature, fanInfo];
    if (![_item.button.toolTip isEqual:description]) {
        _item.button.toolTip = description;
        _item.button.accessibilityLabel = description;
    }
    // No hidden chart layout, drawing, or view updates between visits.
    if (_popover.shown) [_dashboard refresh:_metrics span:_preferences.span];
}

- (void)prepareDashboard {
    _dashboard = [Dashboard new];
    NSViewController *controller = [NSViewController new];
    controller.view = _dashboard;
    _popover = [NSPopover new];
    _popover.delegate = self;
    _popover.behavior = NSPopoverBehaviorTransient;
    _popover.contentViewController = controller;

    __weak NSPopover *popover = _popover;
    __weak Preferences *preferences = _preferences;
    _dashboard.onResize = ^(NSSize size) { popover.contentSize = size; };
    _dashboard.onPin = ^(BOOL pinned) {
        popover.behavior = pinned ? NSPopoverBehaviorApplicationDefined : NSPopoverBehaviorTransient;
    };
    _dashboard.onSettings = ^(NSButton *button) { [preferences showFromButton:button]; };
    _dashboard.onOpenMonitor = ^{
        NSURL *url = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:@"com.apple.ActivityMonitor"];
        if (!url || ![NSWorkspace.sharedWorkspace openURL:url]) {
            NSBeep();
        } else if (popover.behavior == NSPopoverBehaviorTransient) {
            [popover performClose:nil];
        }
    };
}

- (void)showDashboard {
    if (!_popover) [self prepareDashboard];
    [_dashboard refresh:_metrics span:_preferences.span];
    NSStatusBarButton *button = _item.button;
    [_popover showRelativeToRect:button.bounds ofView:button preferredEdge:NSRectEdgeMinY];
    [_dashboard.window makeKeyWindow];
}

- (void)toggle:(id)sender {
    if (_popover.shown) [_popover performClose:sender];
    else [self showDashboard];
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    [self showDashboard];
    return YES;
}

- (void)popoverDidClose:(NSNotification *)notification { [_dashboard reset]; }
- (void)cancelOperation:(id)sender { [_popover performClose:sender]; }
- (void)applicationWillTerminate:(NSNotification *)notification { dispatch_source_cancel(_timer); }

@end

int main() {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        __attribute__((objc_precise_lifetime)) PulseApp *delegate = [PulseApp new];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
