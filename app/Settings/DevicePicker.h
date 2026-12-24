#pragma once
#import <Cocoa/Cocoa.h>
#import "Session/Proximity.h"

@interface DevicePicker : NSPopUpButton
@property(nonatomic,weak) Proximity *proximity;
- (void)updatePresence;
@end

@interface DeviceRow : NSView
- (instancetype)initWithName:(NSString *)name picker:(DevicePicker *)picker;
@property(nonatomic,readonly) NSColor *indicator;
@property(nonatomic,readonly) NSRect indicatorRegion;
@end
