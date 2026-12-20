#import "Preferences.h"
#import <ServiceManagement/ServiceManagement.h>

#include <initializer_list>

namespace {

NSString *const displayKey = @"MenuBarDisplay";
NSString *const intervalKey = @"RefreshInterval";
NSString *const spanKey = @"GraphSpan";

struct Choice {
    NSInteger value;
    NSString *title;
};

} // namespace

@implementation Preferences

- (PulseDisplay)display {
    NSInteger value = [NSUserDefaults.standardUserDefaults integerForKey:displayKey];
    return value >= PulseDisplayCPU && value <= PulseDisplaySummary
        ? static_cast<PulseDisplay>(value) : PulseDisplayCPU;
}

- (NSInteger)interval {
    NSInteger value = [NSUserDefaults.standardUserDefaults integerForKey:intervalKey];
    return value == 1 || value == 5 ? value : 2;
}

- (NSInteger)span {
    return [NSUserDefaults.standardUserDefaults integerForKey:spanKey] == 300 ? 300 : 60;
}

- (void)selectChoice:(NSMenuItem *)item {
    if (item.state == NSControlStateValueOn) return;
    [NSUserDefaults.standardUserDefaults setInteger:item.tag forKey:item.representedObject];
    if (self.onChange) self.onChange();
}

- (void)toggleLogin:(NSMenuItem *)sender {
    SMAppService *service = SMAppService.mainAppService;
    NSError *error = nil;
    SMAppServiceStatus status = service.status;
    if (status == SMAppServiceStatusEnabled) {
        if ([service unregisterAndReturnError:&error]) return;
    } else {
        if (status != SMAppServiceStatusRequiresApproval) {
            BOOL registered = [service registerAndReturnError:&error];
            status = service.status;
            if (registered && status != SMAppServiceStatusRequiresApproval) return;
        }
        if (status == SMAppServiceStatusRequiresApproval || error.code == kSMErrorLaunchDeniedByUser) {
            NSAlert *prompt = [[NSAlert alloc] init];
            prompt.messageText = @"Allow Pulse to open at login";
            prompt.informativeText = @"Turn on Pulse in Login Items in System Settings.";
            [prompt addButtonWithTitle:@"Open System Settings"];
            [prompt addButtonWithTitle:@"Cancel"];
            if ([prompt runModal] == NSAlertFirstButtonReturn) {
                [SMAppService openSystemSettingsLoginItems];
            }
            return;
        }
    }
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = @"Couldn’t change Open at Login";
    alert.informativeText = error ? error.localizedDescription : @"Check Login Items in System Settings.";
    [alert runModal];
}

- (void)showFromButton:(NSButton *)button {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Settings"];
    auto addChoices = [self, menu](NSString *title, NSString *symbol, NSString *key,
                                   NSInteger current, std::initializer_list<Choice> choices) {
        NSMenuItem *parent = [menu addItemWithTitle:title action:nil keyEquivalent:@""];
        parent.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
        parent.submenu = [[NSMenu alloc] initWithTitle:title];
        for (const Choice &choice : choices) {
            NSMenuItem *item = [parent.submenu addItemWithTitle:choice.title
                                                        action:@selector(selectChoice:)
                                                 keyEquivalent:@""];
            item.target = self;
            item.representedObject = key;
            item.tag = choice.value;
            item.state = choice.value == current ? NSControlStateValueOn : NSControlStateValueOff;
        }
    };
    addChoices(@"Menu Bar Display", @"menubar.rectangle", displayKey, self.display,
               {{PulseDisplayCPU, @"CPU"}, {PulseDisplayMemory, @"Memory"},
                {PulseDisplayBoth, @"CPU and Memory"},
                {PulseDisplaySummary, @"CPU, RAM & Temp"},
                {PulseDisplayTemperature, @"CPU Temperature"},
                {PulseDisplayFan, @"Fan Speed"}, {PulseDisplayIcon, @"Icon Only"}});
    addChoices(@"Refresh Interval", @"arrow.clockwise", intervalKey, self.interval,
               {{1, @"1 Second"}, {2, @"2 Seconds"}, {5, @"5 Seconds"}});
    addChoices(@"Graph History", @"chart.xyaxis.line", spanKey, self.span,
               {{60, @"1 Minute"}, {300, @"5 Minutes"}});
    [menu addItem:NSMenuItem.separatorItem];

    // The user can change this outside Pulse. Read the actual state on every open.
    NSMenuItem *login = [menu addItemWithTitle:@"Open at Login"
                                        action:@selector(toggleLogin:) keyEquivalent:@""];
    login.target = self;
    SMAppServiceStatus status = SMAppService.mainAppService.status;
    if (status == SMAppServiceStatusEnabled) login.state = NSControlStateValueOn;
    if (status == SMAppServiceStatusRequiresApproval) {
        login.title = @"Open at Login…";
        login.state = NSControlStateValueMixed;
    }

    CGFloat x = NSMaxX(button.bounds) - menu.size.width;
    CGFloat y = button.isFlipped ? NSMaxY(button.bounds) + 4 : NSMinY(button.bounds) - 4;
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(x, y) inView:button];
}

@end
