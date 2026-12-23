#import <Cocoa/Cocoa.h>
#import <dlfcn.h>

// The macOS 27 menu extra uses Control Center's date and time formatters.
// Resolve at runtime so a missing private framework never blocks the curtain.
typedef NSDateFormatter *(*ShadeClockCopy)(void) __attribute__((ns_returns_retained));
typedef NSDateFormatter *(*ShadeClockPart)(void) __attribute__((swiftcall,ns_returns_retained));

@interface ShadeClock : NSObject
@property(strong) NSDateFormatter *full,*time;
@property(copy) NSDictionary *preferences;
@property BOOL analog,flash,automaticDate,systemFormat;
- (instancetype)initWithPreferences:(NSDictionary *)prefs locale:(NSLocale *)locale useSystem:(BOOL)system;
@end

@implementation ShadeClock
- (instancetype)initWithPreferences:(NSDictionary *)prefs locale:(NSLocale *)locale useSystem:(BOOL)system {
    if (!(self=[super init])) return nil;
    _preferences=[prefs copy];
    _analog=[prefs[@"IsAnalog"] boolValue];
    _flash=!_analog && [prefs[@"FlashDateSeparators"] boolValue];
    _automaticDate=[prefs[@"ShowDate"] integerValue]==0;
    if (system) {
        static ShadeClockCopy copyClock;
        static ShadeClockPart copyTime;
        static dispatch_once_t once;
        dispatch_once(&once,^{
            void *framework=dlopen("/System/Library/PrivateFrameworks/ControlCenter.framework/ControlCenter",RTLD_LOCAL|RTLD_LAZY);
            if (!framework) return;
            copyClock=dlsym(framework,"ControlCenterCopyClockDateFormatter");
            copyTime=dlsym(framework,"$s13ControlCenter0aB22CopyClockTimeFormatterSo06NSDateF0CyF");
        });
        if (copyClock) _full=copyClock();
        if (copyTime) _time=copyTime();
        _systemFormat=_full.dateFormat.length>0;
    }
    if (!_time || !_systemFormat) {
        BOOL showDate=[prefs[@"ShowDate"] integerValue]!=2;
        BOOL weekday=!prefs[@"ShowDayOfWeek"] || [prefs[@"ShowDayOfWeek"] boolValue];
        NSDateFormatter *date=nil;
        if (!_systemFormat) {
            date=[NSDateFormatter new];
            date.locale=locale;
            if (showDate || weekday)
                [date setLocalizedDateFormatFromTemplate:showDate?(weekday?@"EEEMMMd":@"MMMd"):@"ccc"];
            else date.dateFormat=@"";
        }
        if (!_time) {
            _time=[NSDateFormatter new];
            _time.locale=locale;
            BOOL period=!prefs[@"ShowAMPM"] || [prefs[@"ShowAMPM"] boolValue];
            NSString *skeleton=period?@"j":@"J";
            [_time setLocalizedDateFormatFromTemplate:[skeleton stringByAppendingString:[prefs[@"ShowSeconds"] boolValue]?@"mmss":@"mm"]];
        }
        if (!_systemFormat) {
            _full=[_time copy];
            NSString *custom=prefs[@"DateFormat"];
            if ([custom isKindOfClass:NSString.class] && custom.length) _full.dateFormat=custom;
            else if (date.dateFormat.length)
                _full.dateFormat=[NSString stringWithFormat:@"%@  %@",date.dateFormat,_time.dateFormat];
        }
    }
    return self;
}
@end

@interface ShadeClockField : NSTextField
@property(strong) NSDate *dialDate;
- (void)updateWithClock:(ShadeClock *)clock atDate:(NSDate *)date;
@end
@implementation ShadeClockField
- (void)updateWithClock:(ShadeClock *)clock atDate:(NSDate *)date {
    self.dialDate=clock.analog?date:nil;
    self.accessibilityLabel=[clock.full stringFromDate:date];
    self.needsDisplay=YES;
    if (clock.analog) { self.stringValue=@""; return; }
    NSString *value=self.accessibilityLabel;
    NSString *time=[clock.time stringFromDate:date];
    CGFloat available=NSWidth(self.bounds)-4;
    if (clock.automaticDate && [value sizeWithAttributes:@{NSFontAttributeName:self.font}].width>available)
        value=time;
    if (clock.flash) {
        NSMutableAttributedString *text=[[NSMutableAttributedString alloc] initWithString:value attributes:
            @{NSFontAttributeName:self.font,NSForegroundColorAttributeName:self.textColor}];
        NSRange range=[value rangeOfString:time options:NSBackwardsSearch];
        if (range.location!=NSNotFound && ((long)date.timeIntervalSince1970%2)) {
            NSCharacterSet *marks=[NSCharacterSet characterSetWithCharactersInString:@":.：٫"];
            for (NSUInteger i=range.location;i<NSMaxRange(range);i++)
                if ([marks characterIsMember:[value characterAtIndex:i]])
                    [text addAttribute:NSForegroundColorAttributeName value:NSColor.clearColor range:NSMakeRange(i,1)];
        }
        self.attributedStringValue=text;
    } else self.stringValue=value;
    self.needsDisplay=YES;
}
- (void)drawRect:(NSRect)rect {
    if (!self.dialDate) { [super drawRect:rect]; return; }
    NSDateComponents *parts=[NSCalendar.currentCalendar components:NSCalendarUnitHour|NSCalendarUnitMinute|NSCalendarUnitSecond fromDate:self.dialDate];
    double minute=parts.minute+parts.second/60.;
    CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,NSMaxX(self.bounds)-10.716,NSMinY(self.bounds)+9);
    [[NSColor colorWithWhite:1 alpha:.899] setStroke];
    CGContextSetLineWidth(ctx,1.25);
    CGContextSetLineCap(ctx,kCGLineCapRound);
    // Measured coverage of one octant of the 18 pt menu dial at 2x.
    // Quartz's default ellipse antialiasing has a sharper edge than the menu.
    if (self.window.backingScaleFactor==2) {
        static const struct { int first; unsigned char coverage[10]; } edge[]={
            {12,{50,102,145,179,210,222}},
            {9,{21,93,161,227,229,229,229,229,229}},
            {8,{84,169,229,229,229,229,192,154,130,117}},
            {6,{32,130,226,229,229,181,116,58,1}},
            {5,{50,159,229,229,190,105,27}},
            {5,{166,229,229,148,53}},
            {6,{229,127,17}},
            {7,{12}}
        };
        static CGImageRef rim;
        static dispatch_once_t once;
        dispatch_once(&once,^{
            static unsigned char pixels[36][36][4];
            for (int y=0;y<36;y++) for (int x=0;x<36;x++) {
                int u=MIN(x,35-x),v=MIN(y,35-y);
                int row=MIN(u,v);
                if (row>=8) continue;
                int col=MAX(u,v)-edge[row].first;
                if (col<0 || col>=10) continue;
                memset(pixels[y][x],edge[row].coverage[col],4);
            }
            CGDataProviderRef data=CGDataProviderCreateWithData(NULL,pixels,sizeof(pixels),NULL);
            CGColorSpaceRef rgb=CGColorSpaceCreateDeviceRGB();
            rim=CGImageCreate(36,36,8,32,144,rgb,(CGBitmapInfo)kCGImageAlphaPremultipliedLast,data,NULL,false,kCGRenderingIntentDefault);
            CGColorSpaceRelease(rgb);
            CGDataProviderRelease(data);
        });
        CGContextDrawImage(ctx,CGRectMake(-9,-9,18,18),rim);
    } else CGContextStrokeEllipseInRect(ctx,CGRectMake(-8.375,-8.375,16.75,16.75));
    for (int hand=0;hand<2;hand++) {
        double a=2*M_PI*(hand?minute/60.:(parts.hour+minute/60.)/12.);
        CGContextSetLineWidth(ctx,hand?.8:1);
        CGFloat length=hand?5.51:3.62;
        CGContextMoveToPoint(ctx,.35*sin(a),-.35*cos(a));
        CGContextAddLineToPoint(ctx,length*sin(a),-length*cos(a));
        CGContextStrokePath(ctx);
    }
    CGContextRestoreGState(ctx);
}
@end
