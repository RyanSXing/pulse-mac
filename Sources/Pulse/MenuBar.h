#pragma once
#import <AppKit/AppKit.h>

#include <cmath>

namespace pulse {

inline NSString *combinedTitle(NSString *cpu, NSString *ram, NSString *temperature = nil) {
    if (!temperature) return [NSString stringWithFormat:@"CPU %@  RAM %@", cpu, ram];
    return [NSString stringWithFormat:@"CPU %@  RAM %@  %@", cpu, ram, temperature];
}

inline CGFloat combinedWidth(NSFont *font, bool showTemperature) {
    // Reserve space for three-digit readings once, so nearby menu items stay put.
    NSString *widest = combinedTitle(@"100%", @"100%", showTemperature ? @"130°C" : nil);
    return std::ceil([widest sizeWithAttributes:@{NSFontAttributeName: font}].width) + 16;
}

} // namespace pulse
