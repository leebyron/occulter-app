#import <Cocoa/Cocoa.h>
#import "Input/ShortcutRegistration.h"

/// Shared Settings popover. A provisional permission grant blocks new hides.
@interface OcculterSettings : NSObject
@property(nonatomic,strong) id<ShortcutSelection> shortcut;
@property(readonly) BOOL awaitingAccess;
- (void)firstLaunch;
- (void)refreshShortcut;
- (void)showFrom:(NSStatusItem *)item;
- (void)close;
@end
