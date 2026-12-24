#import <Cocoa/Cocoa.h>

@protocol InputBlockingHost
@property(readonly) BOOL ignoresOutsideClicks;
- (void)stopRecording;
- (void)message:(NSString *)text;
- (void)close;
@end

@interface InputBlockingSettings : NSObject
/// Pending setup blocks hiding. A saved selection can outlive the actual grant.
@property(readonly) BOOL awaitingAccess;
@property(readonly) NSArray<NSView *> *views;
- (void)configureWithHost:(id<InputBlockingHost>)owner popover:(NSPopover *)panel;
@property(readonly) CGFloat labelWidth;
- (void)layoutWithLabelFrame:(NSRect)labelFrame switchFrame:(NSRect)switchFrame;
- (void)refresh;
- (void)willClose;
/// Return NO when dismissal must wait for guide interaction to finish.
- (BOOL)prepareToClose;
@end
