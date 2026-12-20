#import "Dashboard.h"

#include <cmath>

namespace {
constexpr CGFloat width = 380, margin = 16, gap = 12;
constexpr CGFloat inner = width - 2 * margin, cardWidth = (inner - gap) / 2;
constexpr CGFloat cardsY = 68, cardHeight = 148, coolingY = cardsY + cardHeight + gap;
constexpr CGFloat detailHeight = 100, storageHeight = 62, rowHeight = 38, footerHeight = 50;
constexpr CGFloat sensorHeight = 104, summaryY = coolingY + sensorHeight + gap;
enum class Detail { none, cpu, ram };

bool dark() {
    NSAppearance *appearance = NSAppearance.currentDrawingAppearance;
    return [[appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]]
            isEqual:NSAppearanceNameDarkAqua];
}

NSColor *rgb(unsigned color) {
    return [NSColor colorWithSRGBRed:(color >> 16) / 255.0 green:(color >> 8 & 255) / 255.0
                                blue:(color & 255) / 255.0 alpha:1];
}

NSColor *blue() { return rgb(dark() ? 0x60B7FF : 0x087AEB); }
NSColor *purple() { return rgb(dark() ? 0xBA99FF : 0x8254E9); }
NSColor *subtle() { return NSColor.secondaryLabelColor; }
NSColor *ink() { return NSColor.labelColor; }
NSColor *alpha(NSColor *color, CGFloat a) { return [color colorWithAlphaComponent:a]; }

NSBezierPath *rounded(NSRect frame, CGFloat radius) {
    return [NSBezierPath bezierPathWithRoundedRect:frame xRadius:radius yRadius:radius];
}

void fill(NSRect frame, CGFloat radius, NSColor *color) {
    [color setFill];
    [rounded(frame, radius) fill];
}

void tile(NSRect frame, bool hover = false, NSColor *accent = nil) {
    NSBezierPath *path = rounded(NSInsetRect(frame, .5, .5), 15);
    [alpha(NSColor.whiteColor, dark() ? (hover ? .13 : .075) : (hover ? .92 : .70)) setFill];
    [path fill];
    if (accent) {
        [alpha(accent, .055) setFill];
        [path fill];
    }
    [(accent ? alpha(accent, .58) : alpha(ink(), dark() ? .12 : .085)) setStroke];
    path.lineWidth = accent ? 1.5 : 1;
    [path stroke];
}

// All geometry is in flipped AppKit points. Let AppKit choose the system typeface.
CGFloat text(NSString *value, CGFloat x, CGFloat centerY, CGFloat size, NSFontWeight weight,
             NSColor *color, bool right = false, CGFloat limit = 1000) {
    NSDictionary *attrs = @{NSFontAttributeName: [NSFont systemFontOfSize:size weight:weight],
                            NSForegroundColorAttributeName: color};
    NSSize extent = [value sizeWithAttributes:attrs];
    const CGFloat w = std::min(extent.width, limit);
    NSRect box = NSMakeRect(right ? x - w : x, round((centerY - extent.height / 2) * 2) / 2,
                            ceil(w), ceil(extent.height) + 1);
    [value drawWithRect:box options:NSStringDrawingTruncatesLastVisibleLine | NSStringDrawingUsesLineFragmentOrigin
             attributes:attrs];
    return w;
}

void symbol(NSString *name, CGFloat x, CGFloat y, CGFloat size, NSColor *color,
            NSFontWeight weight = NSFontWeightMedium) {
    // Keep the configured glyphs between refreshes. Resolving their vector layers
    // repeatedly is substantially more expensive than drawing the sparklines.
    static NSCache<NSArray *, NSImage *> *cache = [NSCache new];
    NSArray *key = @[name, @(size), @(weight), color, NSAppearance.currentDrawingAppearance.name];
    NSImage *image = [cache objectForKey:key];
    if (!image) {
        NSImage *base = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
        if (!base) return;
        NSImageSymbolConfiguration *spec = [NSImageSymbolConfiguration configurationWithPointSize:size weight:weight];
        spec = [spec configurationByApplyingConfiguration:
                [NSImageSymbolConfiguration configurationWithPaletteColors:@[color]]];
        image = [base imageWithSymbolConfiguration:spec];
        if (!image) return;
        cache.countLimit = 64;
        [cache setObject:image forKey:key];
    }
    [image drawInRect:NSMakeRect(round((x - image.size.width / 2) * 2) / 2,
                                 round((y - image.size.height / 2) * 2) / 2, image.size.width, image.size.height)
             fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
}

NSString *percent(double n) { return [NSString stringWithFormat:@"%.0f%%", n * 100]; }
NSString *ramSize(uint64_t n) {
    if (!n) return @"0 MB";
    if (n < 1ULL << 30) return [NSString stringWithFormat:@"%.0f MB", n / 1048576.0];
    return [NSString stringWithFormat:@"%.2f GB", n / 1073741824.0];
}
NSString *diskSize(uint64_t n) {
    return n >= 1000000000000ULL ? [NSString stringWithFormat:@"%.2f TB", n / 1e12]
                                 : [NSString stringWithFormat:@"%.0f GB", n / 1e9];
}
NSString *rate(double n) {
    NSArray *units = @[@"B/s", @"KB/s", @"MB/s", @"GB/s"];
    NSUInteger u = 0;
    while (n >= 1000 && u + 1 < units.count) { n /= 1000; ++u; }
    return [NSString stringWithFormat:u && n < 100 ? @"%.1f %@" : @"%.0f %@", n, units[u]];
}
NSString *uptime(double seconds) {
    NSInteger m = static_cast<NSInteger>(seconds / 60);
    if (!m) return @"Less than a minute";
    if (m < 60) return [NSString stringWithFormat:@"%ldm", m];
    if (m < 1440) return [NSString stringWithFormat:@"%ldh %ldm", m / 60, m % 60];
    return [NSString stringWithFormat:@"%ldd %ldh %ldm", m / 1440, m / 60 % 24, m % 60];
}

double chartScale(const pulse::History::Window &window, bool cpu) {
    return cpu ? std::max(.25, std::ceil(window.peak * 4) / 4) : 1;
}

void drawGraph(const pulse::History::Window &window, NSRect rect, NSColor *color, double scale) {
    for (int i = 0; i <= 3; ++i) {
        [alpha(ink(), .085) setFill];
        NSRectFillUsingOperation(NSMakeRect(rect.origin.x, round(rect.origin.y + rect.size.height * i / 3),
                                            rect.size.width, .5), NSCompositingOperationSourceOver);
    }
    const auto &data = window.points;
    if (data.empty()) return;
    const double span = std::max(.001, data.back().time - data.front().time);
    NSBezierPath *line = [NSBezierPath bezierPath];
    NSPoint last = NSZeroPoint;
    for (const auto &p : data) {
        NSPoint point = NSMakePoint(NSMaxX(rect) - (data.back().time - p.time) / span * rect.size.width,
                                    NSMaxY(rect) - p.value / scale * rect.size.height);
        if (line.empty) {
            [line moveToPoint:point];
        } else {
            // Horizontal tangents keep the curve within the measured range.
            CGFloat dx = (point.x - last.x) * .32;
            [line curveToPoint:point controlPoint1:NSMakePoint(last.x + dx, last.y)
                                controlPoint2:NSMakePoint(point.x - dx, point.y)];
        }
        last = point;
    }
    if (data.size() > 1) {
        NSBezierPath *area = [line copy];
        [area lineToPoint:NSMakePoint(NSMaxX(rect), NSMaxY(rect) + 1)];
        [area lineToPoint:NSMakePoint(NSMinX(rect), NSMaxY(rect) + 1)];
        [area closePath];
        NSGradient *gradient = [[NSGradient alloc] initWithStartingColor:alpha(color, .30)
                                                           endingColor:alpha(color, .025)];
        [gradient drawInBezierPath:area angle:90];
        line.lineWidth = 1.9;
        line.lineJoinStyle = NSLineJoinStyleRound;
        line.lineCapStyle = NSLineCapStyleRound;
        [color setStroke];
        [line stroke];
    }
    fill(NSMakeRect(last.x - 4.5, last.y - 4.5, 9, 9), 4.5, alpha(color, .18));
    fill(NSMakeRect(last.x - 2.5, last.y - 2.5, 5, 5), 2.5, color);
}
} // namespace

@interface PulseButton : NSButton
@property BOOL hovered;
@property BOOL active;
@property(copy) NSString *glyph;
@end

@implementation PulseButton {
    NSTrackingArea *_tracking;
}

- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.bordered = NO;
        self.title = @"";
        self.focusRingType = NSFocusRingTypeExterior;
    }
    return self;
}

- (BOOL)isFlipped { return YES; }

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
        owner:self userInfo:nil];
    [self addTrackingArea:_tracking];
}

- (void)mouseEntered:(NSEvent *)event { self.hovered = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { self.hovered = NO; self.needsDisplay = YES; }
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; self.hovered = NO; }

- (void)drawRect:(NSRect)dirty {
    bool lit = self.hovered || self.highlighted;
    if (lit || self.active)
        fill(self.bounds, 8, alpha(self.active ? blue() : ink(), self.highlighted ? .16 : .09));
    NSColor *tint = self.active ? blue() : (lit ? ink() : subtle());
    if (self.glyph) {
        symbol(self.glyph, NSMidX(self.bounds), NSMidY(self.bounds), 15, tint);
    } else {
        text(self.title, 8, NSMidY(self.bounds), 12.5, NSFontWeightMedium, lit ? ink() : subtle());
        if ([self.title isEqualToString:@"Quit"]) {
            text(@"⌘Q", NSMaxX(self.bounds) - 8, NSMidY(self.bounds), 12, NSFontWeightRegular, subtle(), true);
        } else {
            symbol(@"arrow.up.right", NSMaxX(self.bounds) - 15, NSMidY(self.bounds), 10, tint, NSFontWeightSemibold);
        }
    }
}
@end

@interface UsageCard : PulseButton
@property BOOL cpu;
- (void)update:(const pulse::Metrics &)metrics span:(NSInteger)span;
@end

@implementation UsageCard {
    pulse::History::Window _series;
    NSString *_reading;
    NSString *_subtitle;
}

- (void)update:(const pulse::Metrics &)metrics span:(NSInteger)span {
    _series = (self.cpu ? metrics.cpuHistory : metrics.ramHistory).last(span);
    const auto &mem = metrics.resources.memory;
    _reading = _series.points.empty() ? @"—" : percent(_series.points.back().value);
    _subtitle = @"Waiting for data";
    if (self.cpu && !_series.points.empty()) {
        NSInteger elapsed = std::lround(_series.duration);
        NSString *duration = elapsed >= span ? [NSString stringWithFormat:@"%ld min", span / 60] :
                            elapsed >= 60 ? [NSString stringWithFormat:@"%ldm %lds", elapsed / 60, elapsed % 60] :
                            [NSString stringWithFormat:@"%ld sec", elapsed];
        _subtitle = elapsed ? [NSString stringWithFormat:@"%@ avg  ·  %@", percent(_series.average), duration]
                            : @"Collecting history";
    } else if (!self.cpu && mem) {
        _subtitle = [NSString stringWithFormat:@"%.1f of %.0f GB", mem->usedBytes / 1073741824.0,
                     mem->totalBytes / 1073741824.0];
    }
    NSString *hint = [NSString stringWithFormat:@"Graph scale 0–%@. Click for %@.",
                      percent(chartScale(_series, self.cpu)), self.cpu ? @"per-core usage" : @"memory details"];
    if (![self.toolTip isEqual:hint]) self.toolTip = hint;
    self.accessibilityValue = [NSString stringWithFormat:@"%@, %@", _reading, _subtitle];
    self.needsDisplay = YES;
}

- (void)drawRect:(NSRect)dirty {
    NSColor *accent = self.cpu ? blue() : purple();
    tile(self.bounds, self.hovered || self.highlighted, self.active ? accent : nil);
    symbol(self.cpu ? @"cpu" : @"memorychip", 23, 23, 14, accent, NSFontWeightSemibold);
    text(self.cpu ? @"CPU" : @"Memory", 39, 23, 13, NSFontWeightSemibold, ink());
    symbol(self.active ? @"chevron.up" : @"chevron.down", cardWidth - 20, 23,
           10, self.active || self.hovered ? accent : subtle(), NSFontWeightSemibold);
    text(_reading, 14, 53, 30, NSFontWeightSemibold, ink());
    NSString *subtitle = _subtitle;
    if (self.cpu && self.hovered && !_series.points.empty()) {
        subtitle = [NSString stringWithFormat:@"Graph scale 0–%@", percent(chartScale(_series, self.cpu))];
    }
    text(subtitle, 15, 78, 12, NSFontWeightRegular, subtle());
    drawGraph(_series, NSMakeRect(15, 97, cardWidth - 30, 37), accent, chartScale(_series, self.cpu));
}
@end

@interface SensorCard : NSView
@property BOOL isFan;
- (void)update:(const pulse::Metrics &)metrics span:(NSInteger)span;
@end

@implementation SensorCard {
    pulse::History::Window _series;
    NSString *_reading, *_unit;
    double _scale;
    BOOL _peak;
}

- (BOOL)isFlipped { return YES; }

- (void)update:(const pulse::Metrics &)metrics span:(NSInteger)span {
    const auto &cooling = metrics.system.cooling;
    _series = (self.isFan ? metrics.fanHistory : metrics.temperatureHistory).last(span);
    _peak = cooling.hottestSensor;
    _unit = nil;
    _reading = @"Unavailable";
    NSString *help = nil;
    if (!self.isFan) {
        _scale = std::max(10.0, std::ceil(_series.peak / 10) * 10);
        if (cooling.cpuCelsius) {
            _reading = [NSString stringWithFormat:@"%.1f°C", *cooling.cpuCelsius];
            help = [NSString stringWithFormat:@"%@. Graph scale 0–%.0f°C.",
                    _peak ? @"Hottest CPU sensor" : @"CPU die temperature", _scale];
        } else {
            help = @"No readable CPU temperature sensor.";
        }
    } else {
        _scale = std::max(1000.0, std::ceil(_series.peak / 1000) * 1000);
        const auto &fans = cooling.fanRPM;
        const auto fastest = cooling.fastestFan();
        if (fans && fans->empty()) {
            _reading = @"Fanless";
            help = @"This Mac has no fans.";
        } else if (!fans) {
            help = @"Fan sensors are unavailable.";
        } else {
            NSMutableArray<NSString *> *values = [NSMutableArray array];
            NSMutableArray<NSString *> *lines = [NSMutableArray array];
            for (const auto &rpm : *fans) {
                NSString *speed = rpm ? [NSString stringWithFormat:@"%.0f", *rpm] : @"—";
                [values addObject:speed];
                [lines addObject:[NSString stringWithFormat:@"Fan %lu  ·  %@", values.count,
                    rpm ? [speed stringByAppendingString:@" RPM"] : @"Unavailable"]];
            }
            if (fastest) {
                if (*fastest == 0) {
                    _reading = @"Off";
                    _unit = @"0 RPM";
                } else {
                    _reading = values.count <= 2 ? [values componentsJoinedByString:@" / "] :
                               [NSString stringWithFormat:@"%.0f", *fastest];
                    _unit = @"RPM";
                }
                [lines addObject:[NSString stringWithFormat:@"%@  ·  0–%.0f RPM",
                    fans->size() > 1 ? @"Fastest fan" : @"Fan speed", _scale]];
            }
            help = [lines componentsJoinedByString:@"\n"];
        }
    }
    self.accessibilityElement = YES;
    self.accessibilityRole = NSAccessibilityStaticTextRole;
    self.accessibilityLabel = self.isFan ? @"Fan speed" : (_peak ? @"CPU peak temperature" : @"CPU temperature");
    self.accessibilityValue = self.isFan ? help : _reading;
    if (![self.toolTip isEqual:help]) self.toolTip = help;
    self.needsDisplay = YES;
}

- (void)drawRect:(NSRect)dirty {
    tile(self.bounds);
    NSColor *color = self.isFan ? rgb(dark() ? 0x49D4C7 : 0x009989)
                                : rgb(dark() ? 0xFFAC65 : 0xF07829);
    symbol(self.isFan ? @"fanblades" : @"thermometer.medium",
           23, 21, 14, color, NSFontWeightSemibold);
    text(self.isFan ? @"Fan speed" : (_peak ? @"CPU peak" : @"CPU temp"),
         39, 21, 13, NSFontWeightSemibold, ink());
    const bool missing = _series.points.empty();
    CGFloat size = missing ? 15 : (_reading.length > 11 ? 14 : _reading.length > 7 ? 17 : 22);
    CGFloat w = text(_reading, 14, 46, size, NSFontWeightSemibold, missing ? subtle() : ink());
    if (_unit) text(_unit, 20 + w, 48, 12, NSFontWeightMedium, subtle());
    drawGraph(_series, NSMakeRect(15, 67, cardWidth - 30, 24), color, _scale);
}
@end

@interface InfoPanel : NSView
- (void)update:(const pulse::Metrics &)metrics detail:(Detail)detail;
@end

@implementation InfoPanel {
    pulse::SystemSample _system;
    pulse::ResourceSample _resources;
    Detail _detail;
    NSString *_storage, *_download, *_upload, *_battery, *_thermal, *_time;
}

- (BOOL)isFlipped { return YES; }

- (void)update:(const pulse::Metrics &)metrics detail:(Detail)detail {
    NSString *previousStorage = _storage, *previousBattery = _battery, *previousThermal = _thermal;
    NSString *previousTime = _time;
    BOOL charging = _system.battery && _system.battery->isCharging;
    _detail = detail;
    _system = metrics.system;
    _resources = metrics.resources;
    _storage = _download = _upload = _battery = @"—";
    _thermal = _system.thermalState.empty() ? @"—" : @(_system.thermalState.c_str());
    _time = _system.uptime ? uptime(_system.uptime) : @"—";
    if (const auto &disk = _system.disk) {
        _storage = [NSString stringWithFormat:@"%@ of %@", diskSize(disk->totalBytes - disk->availableBytes),
                    diskSize(disk->totalBytes)];
    }
    if (const auto &net = _system.network) {
        _download = rate(net->downloadBytesPerSecond);
        _upload = rate(net->uploadBytesPerSecond);
    }
    if (const auto &battery = _system.battery) {
        NSString *state = battery->isCharging ? @"Charging" : battery->onACPower ? @"Plugged in" : @"On battery";
        _battery = [NSString stringWithFormat:@"%@  ·  %@", state, percent(battery->fraction)];
    }
    self.accessibilityElement = YES;
    self.accessibilityRole = NSAccessibilityStaticTextRole;
    if (detail == Detail::none) {
        self.accessibilityLabel = [NSString stringWithFormat:
            @"Storage %@, download %@, upload %@, %@thermal pressure %@, uptime %@",
            _storage, _download, _upload, _system.battery ? [_battery stringByAppendingString:@", "] : @"",
            _thermal, _time];
    } else if (detail == Detail::cpu) {
        NSMutableString *s = [NSMutableString stringWithString:@"CPU utilization. "];
        NSInteger index = 1;
        for (double f : _resources.coreFractions)
            [s appendFormat:@"Core %ld, %@. ", index++, percent(f)];
        self.accessibilityLabel = s;
    } else if (const auto &ram = _resources.memory) {
        self.accessibilityLabel = [NSString stringWithFormat:@"Wired %@, compressed %@, swap used %@",
            ramSize(ram->wiredBytes), ramSize(ram->compressedBytes),
            ram->swapUsedBytes ? ramSize(*ram->swapUsedBytes) : @"unavailable"];
    } else {
        self.accessibilityLabel = @"Memory details unavailable";
    }
    if (detail == Detail::none && [previousStorage isEqual:_storage] && [previousTime isEqual:_time]
        && [previousThermal isEqual:_thermal] && [previousBattery isEqual:_battery]
        && charging == (_system.battery && _system.battery->isCharging)) {
        [self setNeedsDisplayInRect:NSMakeRect(107, storageHeight + 1, inner - 120, rowHeight - 2)];
    } else {
        self.needsDisplay = YES;
    }
}

- (void)drawCores {
    const auto &cores = _resources.coreFractions;
    text(@"Per-core usage", 15, 21, 13, NSFontWeightSemibold, ink());
    if (cores.empty()) {
        text(@"Waiting for data", 15, 55, 12, NSFontWeightRegular, subtle());
        return;
    }
    text([NSString stringWithFormat:@"%zu logical cores", cores.size()], inner - 15, 21, 12,
         NSFontWeightRegular, subtle(), true);
    const CGFloat step = (inner - 25) / cores.size();
    const CGFloat bar = std::max(1.0, step - std::min(5.0, step * .23));
    for (size_t i = 0; i < cores.size(); ++i) {
        CGFloat x = 15 + i * step;
        CGFloat h = 32 * cores[i];
        fill(NSMakeRect(x, 39, bar, 32), 3, alpha(blue(), .12));
        if (h > 0) fill(NSMakeRect(x, 71 - h, bar, h), 3, blue());
        if (step > 19 || i % static_cast<size_t>(std::ceil(19 / step)) == 0) {
            NSString *number = [NSString stringWithFormat:@"%zu", i + 1];
            text(number, x + bar / 2 - (i < 9 ? 3 : 6), 83, 10, NSFontWeightMedium, subtle());
        }
    }
}

- (void)drawRAM {
    const auto &m = _resources.memory;
    if (!m) {
        text(@"Memory details unavailable", 15, 50, 13, NSFontWeightMedium, subtle());
        return;
    }
    auto row = [](CGFloat y, NSString *name, NSString *value) {
        text(name, 15, y, 13, NSFontWeightRegular, subtle());
        text(value, inner - 15, y, 13, NSFontWeightMedium, ink(), true);
    };
    row(22, @"Wired memory", ramSize(m->wiredBytes));
    row(50, @"Compressed", ramSize(m->compressedBytes));
    row(78, @"Swap used", m->swapUsedBytes ? ramSize(*m->swapUsedBytes) : @"—");
}

- (void)drawRect:(NSRect)dirty {
    tile(self.bounds);
    if (_detail == Detail::cpu) { [self drawCores]; return; }
    if (_detail == Detail::ram) { [self drawRAM]; return; }

    constexpr CGFloat end = inner - 16;
    auto label = [](CGFloat y, NSString *glyph, NSColor *tint, NSString *title) {
        symbol(glyph, 25, y, 14, tint, NSFontWeightSemibold);
        text(title, 44, y, 13, NSFontWeightMedium, ink());
    };
    auto value = [](CGFloat y, NSString *s) {
        return text(s, end, y, 13, NSFontWeightRegular, ink(), true);
    };
    auto separator = [](CGFloat y) {
        fill(NSMakeRect(16, y, inner - 32, .5), 0, alpha(ink(), .14));
    };

    CGFloat y = storageHeight + rowHeight / 2;
    const CGFloat up = value(y, _upload);
    symbol(@"arrow.up", end - up - 10, y, 11, purple(), NSFontWeightBold);
    const CGFloat downX = end - up - 34;
    const CGFloat down = text(_download, downX, y, 13, NSFontWeightRegular, ink(), true);
    symbol(@"arrow.down", downX - down - 10, y, 11, blue(), NSFontWeightBold);
    if (NSContainsRect(NSMakeRect(102, storageHeight, inner - 102, rowHeight), dirty)) return;

    NSColor *orange = rgb(dark() ? 0xFFAD57 : 0xEB8524);
    label(23, @"internaldrive", orange, @"Storage");
    value(23, _storage);
    fill(NSMakeRect(16, 42, inner - 32, 6), 3, alpha(ink(), .10));
    if (const auto &disk = _system.disk) {
        double used = 1.0 - double(disk->availableBytes) / disk->totalBytes;
        fill(NSMakeRect(16, 42, (inner - 32) * used, 6), 3, orange);
    }
    separator(storageHeight);
    label(y, @"network", NSColor.systemTealColor, @"Network");
    if (const auto &b = _system.battery) {
        separator(y + rowHeight / 2);
        y += rowHeight;
        NSString *batteryGlyph = b->isCharging ? @"battery.100.bolt" :
            [NSString stringWithFormat:@"battery.%d", int(std::round(b->fraction * 4)) * 25];
        label(y, batteryGlyph, b->fraction < .15 ? NSColor.systemRedColor : NSColor.systemGreenColor, @"Battery");
        value(y, _battery);
    }
    separator(y + rowHeight / 2);
    y += rowHeight;
    label(y, @"thermometer.medium", NSColor.systemRedColor, @"Thermal pressure");
    CGFloat w = value(y, _thermal);
    NSColor *state = _system.thermalState == "Nominal" ? NSColor.systemGreenColor :
                     _system.thermalState == "Fair" ? NSColor.systemYellowColor :
                     _system.thermalState == "Serious" ? NSColor.systemOrangeColor :
                     _system.thermalState == "Critical" ? NSColor.systemRedColor : subtle();
    fill(NSMakeRect(end - w - 14, y - 3.5, 7, 7), 3.5, state);

    separator(y + rowHeight / 2);
    y += rowHeight;
    label(y, @"clock", NSColor.systemIndigoColor, @"Uptime");
    value(y, _time);
}
@end

@implementation Dashboard {
    UsageCard *_cpu, *_ram;
    SensorCard *_temperature, *_fan;
    PulseButton *_pin, *_settings, *_monitor, *_quit;
    InfoPanel *_summary, *_details;
    NSString *_chip;
    NSImage *_icon;
    Detail _detail;
    pulse::Metrics _metrics;
    NSInteger _span;
}

- (BOOL)isFlipped { return YES; }

- (instancetype)init {
    if ((self = [super initWithFrame:NSMakeRect(0, 0, width, 506)])) {
        _icon = [[NSImage alloc] initWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"Pulse"
                                                                           withExtension:@"png"]];
        auto button = [self](Class cls, NSRect rect, NSString *glyph, NSString *help, SEL action) -> id {
            PulseButton *item = [[cls alloc] initWithFrame:rect];
            item.target = self;
            item.action = action;
            item.glyph = glyph;
            item.toolTip = help;
            item.accessibilityLabel = help;
            [self addSubview:item];
            return item;
        };
        _pin = button(PulseButton.class, NSMakeRect(width - 84, 18, 32, 32), @"pin",
                      @"Keep Pulse open", @selector(pin:));
        _settings = button(PulseButton.class, NSMakeRect(width - 48, 18, 32, 32), @"gearshape",
                           @"Settings", @selector(settings:));
        _cpu = button(UsageCard.class, NSMakeRect(margin, cardsY, cardWidth, cardHeight), nil,
                      @"CPU usage and per-core details", @selector(toggleDetails:));
        _cpu.cpu = YES;
        _ram = button(UsageCard.class, NSMakeRect(margin + cardWidth + gap, cardsY, cardWidth, cardHeight),
                      nil, @"Memory usage and breakdown", @selector(toggleDetails:));
        _temperature = [[SensorCard alloc] initWithFrame:NSMakeRect(margin, coolingY, cardWidth, sensorHeight)];
        _fan = [[SensorCard alloc] initWithFrame:NSMakeRect(margin + cardWidth + gap, coolingY,
                                                           cardWidth, sensorHeight)];
        _fan.isFan = YES;
        [self addSubview:_temperature];
        [self addSubview:_fan];
        _summary = [[InfoPanel alloc] initWithFrame:NSZeroRect];
        _details = [[InfoPanel alloc] initWithFrame:NSMakeRect(margin, coolingY, inner, detailHeight)];
        [self addSubview:_summary];
        [self addSubview:_details];
        _monitor = button(PulseButton.class, NSMakeRect(13, 0, 137, 30), nil,
                          @"Open Activity Monitor", @selector(monitor:));
        _monitor.title = @"Activity Monitor";
        _quit = button(PulseButton.class, NSMakeRect(width - 84, 0, 71, 30), nil,
                       @"Quit Pulse", @selector(quit:));
        _quit.title = @"Quit";
        _quit.keyEquivalent = @"q";
        _settings.keyEquivalent = @",";
        _span = 60;
        [self redraw];
    }
    return self;
}

- (void)drawRect:(NSRect)dirty {
    if (NSMinY(dirty) >= 172) return;
    [rounded(self.bounds, 20) addClip];
    NSGradient *wash = [[NSGradient alloc] initWithStartingColor:alpha(blue(), dark() ? .075 : .06)
                                                   endingColor:alpha(blue(), 0)];
    [wash drawInRect:NSMakeRect(0, 0, width, 172) angle:90];
    if (NSMinY(dirty) >= cardsY) return;
    [_icon drawInRect:NSMakeRect(12, 10, 48, 48) fromRect:NSZeroRect
            operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    text(@"Pulse", 64, 24, 18, NSFontWeightBold, ink());
    text(_chip, 64, 45, 12, NSFontWeightRegular, subtle(), false, width - 155);
}

- (void)refresh:(const pulse::Metrics &)metrics span:(NSInteger)span {
    _metrics = metrics;
    _span = span;
    [self redraw];
}

- (void)redraw {
    const auto &system = _metrics.system;
    NSString *name = system.chipName.empty() ? @"Mac" : @(system.chipName.c_str());
    const auto count = _metrics.resources.coreFractions.size();
    NSString *chip = [NSString stringWithFormat:@"%@  ·  %lu cores", name,
                      count ? count : NSProcessInfo.processInfo.activeProcessorCount];
    if (![_chip isEqual:chip]) {
        _chip = chip;
        self.needsDisplay = YES;
    }
    _cpu.active = _detail == Detail::cpu;
    _ram.active = _detail == Detail::ram;
    [_cpu update:_metrics span:_span];
    [_ram update:_metrics span:_span];
    _details.hidden = _detail == Detail::none;
    if (!_details.hidden) [_details update:_metrics detail:_detail];
    CGFloat height = storageHeight + rowHeight * (system.battery ? 4 : 3);
    // On a short screen, use the second row for the expanded details instead
    // of pushing the footer past the bottom edge of the display.
    const CGFloat extra = _details.hidden ? 0 : detailHeight + gap;
    NSScreen *screen = self.window.screen;
    if (!screen) screen = NSScreen.mainScreen;
    const BOOL compact = !_details.hidden && screen &&
        summaryY + extra + height + footerHeight + 28 > screen.visibleFrame.size.height;
    _temperature.hidden = _fan.hidden = compact;
    if (!compact) {
        [_temperature setFrameOrigin:NSMakePoint(margin, coolingY + extra)];
        [_fan setFrameOrigin:NSMakePoint(margin + cardWidth + gap, coolingY + extra)];
        [_temperature update:_metrics span:_span];
        [_fan update:_metrics span:_span];
    }
    CGFloat top = compact ? coolingY + extra : summaryY + extra;
    _summary.frame = NSMakeRect(margin, top, inner, height);
    [_summary update:_metrics detail:Detail::none];
    [_monitor setFrameOrigin:NSMakePoint(13, top + height + 11)];
    [_quit setFrameOrigin:NSMakePoint(width - 84, top + height + 11)];
    NSSize size = NSMakeSize(width, top + height + footerHeight);
    if (!NSEqualSizes(self.frame.size, size)) {
        if (self.onResize) self.onResize(size);
        else [self setFrameSize:size];
    }
}

- (void)toggleDetails:(UsageCard *)sender {
    Detail requested = sender.cpu ? Detail::cpu : Detail::ram;
    _detail = _detail == requested ? Detail::none : requested;
    [self redraw];
}

- (BOOL)pinned { return _pin.active; }

- (void)pin:(PulseButton *)sender {
    sender.active = !sender.active;
    sender.glyph = sender.active ? @"pin.fill" : @"pin";
    sender.toolTip = sender.active ? @"Unpin Pulse" : @"Keep Pulse open";
    sender.accessibilityLabel = sender.toolTip;
    sender.needsDisplay = YES;
    if (self.onPin) self.onPin(sender.active);
}

- (void)reset {
    if (_pin.active) [self pin:_pin];
    _detail = Detail::none;
    [self redraw];
}

- (void)settings:(PulseButton *)sender { if (self.onSettings) self.onSettings(sender); }
- (void)monitor:(id)sender { if (self.onOpenMonitor) self.onOpenMonitor(); }
- (void)quit:(id)sender { [NSApp terminate:nil]; }

@end
