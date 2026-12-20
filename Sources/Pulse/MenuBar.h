#pragma once
#import <AppKit/AppKit.h>

#include <algorithm>
#include <cmath>

namespace pulse {

inline NSImage *metricSymbol(NSString *name) {
    auto style = [NSImageSymbolConfiguration configurationWithPointSize:12 weight:NSFontWeightMedium];
    NSImage *symbol = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    return [symbol imageWithSymbolConfiguration:style];
}

// Draw a single template so AppKit tints the symbols and numbers together
// across light, dark and selected menu bars. Keep a single click target.
inline NSImage *combinedImage(NSFont *font, NSString *cpu, NSString *ram, NSString *temperature = nil) {
    static NSImage *cpuIcon = metricSymbol(@"cpu");
    static NSImage *ramIcon = metricSymbol(@"memorychip");
    NSDictionary *attributes = @{NSFontAttributeName: font, NSForegroundColorAttributeName: NSColor.blackColor};
    constexpr CGFloat height = 18, iconGap = 2, groupGap = 7;

    // Single-digit changes shouldn't move other status items. Only reserve
    // space for a third digit when the sensor actually needs it.
    auto fieldWidth = [attributes](NSString *reading, NSString *typical) {
        return std::ceil(std::max([reading sizeWithAttributes:attributes].width,
                                  [typical sizeWithAttributes:attributes].width));
    };
    const CGFloat cpuX = std::ceil(cpuIcon.size.width) + iconGap;
    const CGFloat memoryIconX = cpuX + fieldWidth(cpu, @"99%") + groupGap;
    const CGFloat ramX = memoryIconX + std::ceil(ramIcon.size.width) + iconGap;
    const CGFloat ramEnd = ramX + fieldWidth(ram, @"99%");
    const CGFloat width = ramEnd + (temperature ? groupGap + fieldWidth(temperature, @"99°C") : 0);
    NSImage *image = [NSImage imageWithSize:NSMakeSize(width, height) flipped:NO drawingHandler:^BOOL(NSRect) {
        auto drawIcon = [](NSImage *icon, CGFloat x) {
            [icon drawAtPoint:NSMakePoint(x, std::round((height - icon.size.height) / 2))
                     fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
        };
        CGFloat y = std::round((height - [cpu sizeWithAttributes:attributes].height) / 2);
        drawIcon(cpuIcon, 0);
        [cpu drawAtPoint:NSMakePoint(cpuX, y) withAttributes:attributes];
        drawIcon(ramIcon, memoryIconX);
        [ram drawAtPoint:NSMakePoint(ramX, y) withAttributes:attributes];
        if (temperature)
            [temperature drawAtPoint:NSMakePoint(ramEnd + groupGap, y) withAttributes:attributes];
        return YES;
    }];
    [image setTemplate:YES];
    return image;
}

} // namespace pulse
