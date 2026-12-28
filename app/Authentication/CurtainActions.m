#import "Authentication/CurtainActions.h"
#import <Carbon/Carbon.h>
#import <dlfcn.h>

NSMenu *curtainMenu(id target,SEL action) {
    NSMenu *menu=[NSMenu new];
    menu.appearance=[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    menu.autoenablesItems=NO;
    NSInteger tag=0;
    for (NSString *title in @[NSLocalizedString(@"Hide Screen",nil),NSLocalizedString(@"Lock Screen",nil),NSLocalizedString(@"Restart…",nil),NSLocalizedString(@"Shut Down…",nil)]) {
        tag++;
        if (tag==CurtainLock) [menu addItem:NSMenuItem.separatorItem];
        NSMenuItem *entry=[menu addItemWithTitle:title action:action keyEquivalent:@""];
        entry.target=target;
        entry.tag=tag;
        entry.keyEquivalentModifierMask=0;
        if (tag==CurtainShutdown) {
            entry.keyEquivalentModifierMask=NSEventModifierFlagOption;
            entry.alternate=YES;
        }
    }
    return menu;
}
OSStatus requestSystemAction(CurtainAction action) {
    if (action==CurtainLock) {
        static void (*lockScreen)(void);
        static dispatch_once_t once;
        dispatch_once(&once,^{
            void *h=dlopen("/System/Library/PrivateFrameworks/login.framework/login",RTLD_LAZY|RTLD_LOCAL);
            if (h) lockScreen=dlsym(h,"SACLockScreenImmediate");
        });
        if (!lockScreen) return unimpErr;
        lockScreen();
        return noErr;
    }
    if (action!=CurtainRestart && action!=CurtainShutdown) return paramErr;
    // Only request the system confirmation dialog. Never issue a direct power command.
    ProcessSerialNumber system={0,kSystemProcess};
    NSAppleEventDescriptor *target=[NSAppleEventDescriptor descriptorWithDescriptorType:typeProcessSerialNumber
        bytes:&system length:sizeof(system)];
    NSAppleEventDescriptor *event=[NSAppleEventDescriptor appleEventWithEventClass:kCoreEventClass
        eventID:action==CurtainRestart?kAEShowRestartDialog:kAEShowShutdownDialog
        targetDescriptor:target returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
    return event?AESendMessage(event.aeDesc,NULL,kAENoReply|kAECanInteract,kAEDefaultTimeout):paramErr;
}
