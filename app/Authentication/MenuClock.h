#import <Cocoa/Cocoa.h>

@interface MenuClock : NSObject
@property(readonly) NSDateFormatter *full,*time;
@property(readonly) NSDictionary *preferences;
@property(readonly) BOOL analog,flash,automaticDate,systemFormat;
- (instancetype)initWithPreferences:(NSDictionary *)prefs locale:(NSLocale *)locale useSystem:(BOOL)system;
@end

@interface MenuClockField : NSTextField
- (void)updateWithClock:(MenuClock *)clock atDate:(NSDate *)date;
@end
