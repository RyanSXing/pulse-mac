#import "Dashboard.h"
#import "MenuBar.h"

#include <cassert>
#include <cmath>

static void testMenuBar() {
    NSFont *font = [NSFont monospacedDigitSystemFontOfSize:12.5 weight:NSFontWeightMedium];
    assert([pulse::combinedTitle(@"12%", @"70%") isEqual:@"CPU 12%  RAM 70%"]);
    assert([pulse::combinedTitle(@"12%", @"70%", @"62°C") isEqual:@"CPU 12%  RAM 70%  62°C"]);
    assert([pulse::combinedTitle(@"—", @"70%", @"—") isEqual:@"CPU —  RAM 70%  —"]);
    const CGFloat width = pulse::combinedWidth(font, true);
    assert(width > pulse::combinedWidth(font, false));
    NSStatusBarButton *button = [[NSStatusBarButton alloc] initWithFrame:NSMakeRect(0, 0, width, 24)];
    button.font = font;
    button.bordered = NO;
    button.imagePosition = NSNoImage;
    for (NSString *title in @[pulse::combinedTitle(@"100%", @"100%", @"130°C"),
                              pulse::combinedTitle(@"9%", @"40%", @"55°C"),
                              pulse::combinedTitle(@"—", @"—", @"—")]) {
        button.title = title;
        assert(button.cell.cellSize.width > 0 && button.cell.cellSize.width <= width);
    }
}

// Render only the app's own views with fixed example data. No live samples, screen
// capture, or changes to the user's appearance or login settings are involved.
static pulse::Metrics example() {
    pulse::Metrics model;
    pulse::SystemSample system;
    system.chipName = "Apple M4 Pro";
    system.disk = pulse::DiskUsage{994000000000, 398000000000};
    system.network = pulse::NetworkRate{5200000, 780000};
    system.battery = pulse::BatteryStatus{.82, false, false};
    system.thermalState = "Nominal";
    system.uptime = 201900;
    pulse::ResourceSample sample;
    sample.coreFractions = {.43, .52, .37, .41, .24, .25, .16, .03, .09, .05, .07, .02};
    constexpr uint64_t gb = 1ULL << 30;
    const int cpu[] = {12, 8, 9, 13, 16, 12, 21, 35, 26, 20, 17, 13, 9, 16, 14, 17,
                       14, 11, 10, 13, 29, 44, 36, 22, 19, 12, 11, 16, 30, 26, 22};
    for (int i = 0; i <= 30; ++i) {
        double f = .57 + .09 * i / 30 + .015 * std::sin(.65 * i) + .013 * std::cos(.27 * i);
        sample.cpuFraction = cpu[i] * .01;
        system.cooling.cpuCelsius = 49.0 + cpu[i] * .45 + 2 * std::sin(i / 4.0);
        double rpm = std::round(1840 + i * 16 + 210 * std::sin(i / 3.0));
        system.cooling.fanRPM = pulse::CoolingSample::Speeds{rpm - 42, rpm};
        sample.memory = pulse::MemoryUsage{uint64_t(f * 24 * gb), 24 * gb, 2 * gb, 3 * gb, 0, f};
        model.update(sample, system, 2 * i);
    }
    return model;
}

@interface PreviewBackground : NSView
@end
@implementation PreviewBackground
- (void)drawRect:(NSRect)dirty {
    [NSColor.windowBackgroundColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:20 yRadius:20] fill];
}
@end

static void render(NSView *view, NSAppearanceName appearance, NSString *filename) {
    view.window.appearance = [NSAppearance appearanceNamed:appearance];
    [view layoutSubtreeIfNeeded];
    NSBitmapImageRep *bitmap = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
    NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    assert(png.length > 5000);
    assert([png writeToFile:filename atomically:YES]);
}

int main() {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testMenuBar();
        Dashboard *view = [Dashboard new];
        auto data = example();
        [view refresh:data span:60];
        assert(data.temperatureHistory.last(60).peak > 50);
        assert(data.fanHistory.last(60).peak > 2000);
        auto sensor = [view](NSString *label) -> NSView * {
            for (NSView *child in view.subviews)
                if ([child.accessibilityLabel isEqual:label]) return child;
            return nil;
        };
        assert([sensor(@"CPU temperature").accessibilityValue hasSuffix:@"°C"]);
        assert([sensor(@"Fan speed").accessibilityValue containsString:@"Fan 2"]);
        auto alternate = data;
        alternate.system.cooling.fanRPM = pulse::CoolingSample::Speeds{0, 0};
        alternate.update(data.resources, alternate.system, 62);
        [view refresh:alternate span:60];
        assert([sensor(@"Fan speed").accessibilityValue containsString:@"0 RPM"]);
        alternate.system.cooling.fanRPM = pulse::CoolingSample::Speeds{};
        alternate.update(data.resources, alternate.system, 64);
        [view refresh:alternate span:60];
        assert([sensor(@"Fan speed").accessibilityValue containsString:@"no fans"]);
        alternate.system.cooling = {};
        alternate.update(data.resources, alternate.system, 66);
        [view refresh:alternate span:60];
        assert([sensor(@"Fan speed").accessibilityValue containsString:@"unavailable"]);
        assert([sensor(@"CPU temperature").accessibilityValue isEqual:@"Unavailable"]);
        assert(alternate.fanHistory.last(60).points.empty());
        assert(alternate.temperatureHistory.last(60).points.empty());
        [view refresh:data span:60];
        NSSize full = view.frame.size;
        auto desktop = data;
        desktop.system.battery.reset();
        [view refresh:desktop span:300];
        assert(view.frame.size.height < full.height);
        [view refresh:data span:60];

        NSMutableArray<NSButton *> *buttons = [NSMutableArray array];
        for (NSView *child in view.subviews)
            if ([child isKindOfClass:NSButton.class]) [buttons addObject:(NSButton *)child];
        assert(buttons.count == 6);
        [buttons[0] performClick:nil];
        assert(view.pinned);
        [buttons[2] performClick:nil];
        assert(view.frame.size.height != full.height);
        [buttons[3] performClick:nil];
        assert(view.frame.size.height != full.height);
        [view reset];
        assert(!view.pinned && NSEqualSizes(full, view.frame.size));

        NSWindow *window = [[NSWindow alloc] initWithContentRect:view.frame
            styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        NSView *back = [[PreviewBackground alloc] initWithFrame:view.frame];
        window.contentView = back;
        [back addSubview:view];
        render(back, NSAppearanceNameAqua, @".build/light.png");
        render(back, NSAppearanceNameDarkAqua, @".build/dark.png");
    }
}
