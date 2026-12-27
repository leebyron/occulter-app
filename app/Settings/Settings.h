#import <Cocoa/Cocoa.h>
#import "Session/Proximity.h"
#import "Input/ShortcutRegistration.h"

@class SPUUpdater;

/// Shared Settings popover. A provisional permission grant blocks new hides.
@interface OcculterSettings : NSObject
@property(nonatomic,strong) SPUUpdater *updater;
@property(nonatomic,strong) id<ShortcutSelection> shortcut;
@property(readonly) BOOL awaitingAccess;
@property(nonatomic,strong) Proximity *proximity;
@property(nonatomic,copy) void (^preferencesChanged)(void);
@property(nonatomic,copy) void (^walkingDeviceChosen)(void);
- (void)chooseWalkingDeviceFrom:(NSStatusItem *)item;
- (void)firstLaunch;
- (void)showFrom:(NSStatusItem *)item onFirstLaunchOfVersion:(NSString *)version;
- (void)refreshShortcut;
- (void)showFrom:(NSStatusItem *)item;
- (void)close;
@end
