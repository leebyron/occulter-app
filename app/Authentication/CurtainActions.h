#import <Cocoa/Cocoa.h>
typedef NS_ENUM(NSInteger, CurtainAction) {
    CurtainDarken=1, CurtainLock, CurtainRestart, CurtainShutdown
};

NSMenu *curtainMenu(id target,SEL action);
/// Restart and shutdown present confirmation dialogs. A successful lock request
/// still requires independent confirmation before a protected restore.
OSStatus requestSystemAction(CurtainAction action);
