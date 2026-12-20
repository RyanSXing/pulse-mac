#pragma once

#import <AppKit/AppKit.h>

typedef NS_ENUM(NSInteger, PulseDisplay) {
    PulseDisplayCPU,
    PulseDisplayMemory,
    PulseDisplayBoth,
    PulseDisplayIcon,
    PulseDisplayTemperature,
    PulseDisplayFan,
    PulseDisplaySummary
};

@interface Preferences : NSObject
@property(nonatomic, readonly) PulseDisplay display;
@property(nonatomic, readonly) NSInteger interval;
@property(nonatomic, readonly) NSInteger span;
@property(nonatomic, copy) void (^onChange)(void);
- (void)showFromButton:(NSButton *)button;
@end
