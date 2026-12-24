#import "Input/ShortcutRegistration.h"
#import "PreferenceKeys.h"
#import <Carbon/Carbon.h>

static NSDictionary *defaultShortcut(void) {
    return @{@"key":@(kVK_ANSI_S),@"mods":@(controlKey|optionKey|cmdKey),@"name":@"S"};
}
static NSString *shortcutTitle(NSDictionary *combination) {
    if (!combination.count) return @"";
    unsigned mods=[combination[@"mods"] unsignedIntValue];
    if (mods==(controlKey|optionKey|shiftKey|cmdKey))
        return [@"◇" stringByAppendingString:combination[@"name"]];
    return [NSString stringWithFormat:@"%@%@%@%@%@",mods&controlKey?@"⌃":@"",
        mods&optionKey?@"⌥":@"",mods&shiftKey?@"⇧":@"",mods&cmdKey?@"⌘":@"",combination[@"name"]];
}
static NSDictionary *recordedShortcut(NSEvent *event) {
    NSEventModifierFlags f=event.modifierFlags;
    UInt32 mods=(f&NSEventModifierFlagControl?controlKey:0) |
        (f&NSEventModifierFlagOption?optionKey:0) |
        (f&NSEventModifierFlagShift?shiftKey:0) |
        (f&NSEventModifierFlagCommand?cmdKey:0);
    if (!(mods&(controlKey|optionKey|cmdKey))) return nil;
    NSString *name=@{@(kVK_Space):@"Space",@(kVK_Return):@"↩",@(kVK_Tab):@"⇥",
        @(kVK_Delete):@"⌫",@(kVK_LeftArrow):@"←",@(kVK_RightArrow):@"→",
        @(kVK_UpArrow):@"↑",@(kVK_DownArrow):@"↓"}[@(event.keyCode)];
    if (!name) {
        name=[event charactersByApplyingModifiers:0].uppercaseString;
        if (!name.length) return nil;
        unichar c=[name characterAtIndex:0];
        if (c>=NSF1FunctionKey && c<=NSF20FunctionKey)
            name=[NSString stringWithFormat:@"F%d",c-NSF1FunctionKey+1];
        else if (c<32 || c==127 || (c>=0xf700 && c<=0xf8ff)) return nil;
    }
    return @{@"key":@(event.keyCode),@"mods":@(mods),@"name":name};
}

static const EventHotKeyID hideShortcutID={'Occl',1};

@interface ShortcutRegistration ()
@property(nonatomic,readonly) NSTimer *retryTimer;
- (void)pressed;
@end

static OSStatus shortcutEvent(EventHandlerCallRef next,EventRef event,void *ctx) {
    EventHotKeyID ident={0};
    if (GetEventParameter(event,kEventParamDirectObject,typeEventHotKeyID,NULL,
                          sizeof(ident),NULL,&ident)!=noErr ||
        ident.signature!=hideShortcutID.signature || ident.id!=hideShortcutID.id)
        return eventNotHandledErr;
    [(__bridge ShortcutRegistration *)ctx pressed];
    return noErr;
}

@implementation ShortcutRegistration {
    __weak id<ShortcutRegistrationDelegate> delegate;
    NSDictionary *combination;
    EventHandlerRef handler;
    EventHotKeyRef hotkey;
}
- (instancetype)initWithDelegate:(id<ShortcutRegistrationDelegate>)owner {
    if ((self=[super init])) delegate=owner;
    return self;
}
- (void)dealloc { [self stop]; }
- (void)stop {
    [_retryTimer invalidate]; _retryTimer=nil;
    if (handler) RemoveEventHandler(handler);
    handler=NULL;
    if (hotkey) [self unregisterKey:hotkey];
    hotkey=NULL;
    combination=nil;
}
- (void)pressed {
    if (hotkey) [delegate shortcutPressed];
}
- (BOOL)unavailable { return combination==nil; }
- (NSString *)title { return shortcutTitle(combination); }
- (BOOL)isDefault { return [self.title isEqual:shortcutTitle(defaultShortcut())]; }

- (EventHotKeyRef)registerKey:(UInt32)code modifiers:(UInt32)mods {
    if (!handler) {
        EventTypeSpec type={kEventClassKeyboard,kEventHotKeyPressed};
        if (InstallApplicationEventHandler(shortcutEvent,1,&type,(__bridge void *)self,&handler)!=noErr)
            return NULL;
    }
    // Register only Hide Screen. Ordinary keys would swallow scripted typing.
    EventHotKeyRef ref=NULL;
    if (RegisterEventHotKey(code,mods,hideShortcutID,GetApplicationEventTarget(),
                            kEventHotKeyExclusive,&ref)!=noErr) return NULL;
    return ref;
}
- (BOOL)unregisterKey:(EventHotKeyRef)ref { return UnregisterEventHotKey(ref)==noErr; }
- (BOOL)install:(NSDictionary *)choice {
    if (![delegate canChangeShortcut]) return NO;
    // An empty dictionary is a saved opt-out. A missing preference uses the default.
    EventHotKeyRef next=NULL;
    if (choice.count) {
        NSNumber *code=choice[@"key"], *mods=choice[@"mods"];
        if (![code isKindOfClass:NSNumber.class] || ![mods isKindOfClass:NSNumber.class] ||
            !(mods.unsignedIntValue&(controlKey|optionKey|cmdKey)) ||
            ![choice[@"name"] isKindOfClass:NSString.class]) return NO;
        if (hotkey && [combination[@"key"] isEqual:code] && [combination[@"mods"] isEqual:mods]) {
            combination=[choice copy];
            return YES;
        }
        next=[self registerKey:code.unsignedIntValue modifiers:mods.unsignedIntValue];
        if (!next) return NO;
    }
    // Keep the old registration until its replacement is secured.
    if (hotkey && ![self unregisterKey:hotkey]) {
        if (next) [self unregisterKey:next];
        return NO;
    }
    hotkey=next;
    combination=[choice copy];
    return YES;
}
- (void)start {
    if (combination || _retryTimer) return;
    NSDictionary *choice=[NSUserDefaults.standardUserDefaults dictionaryForKey:toggleShortcutKey]?:defaultShortcut();
    if ([self install:choice]) return;
    // During an update the previous instance can still own the shortcut.
    __weak ShortcutRegistration *owner=self;
    __block int attempts=19;
    _retryTimer=[NSTimer scheduledTimerWithTimeInterval:.5 repeats:YES block:^(NSTimer *timer){
        ShortcutRegistration *registration=owner;
        if (!registration || registration.retryTimer!=timer) { [timer invalidate]; return; }
        BOOL acquired=[registration install:choice];
        if (acquired || --attempts==0) {
            [timer invalidate];
            registration->_retryTimer=nil;
        }
        if (acquired) {
            [registration->delegate shortcutChanged];
            fprintf(stderr,"Shortcut acquired %s\n",registration.title.UTF8String);
        }
    }];
}
- (BOOL)apply:(NSDictionary *)choice {
    if (![self install:choice]) return NO;
    [_retryTimer invalidate]; _retryTimer=nil;
    [NSUserDefaults.standardUserDefaults setObject:choice forKey:toggleShortcutKey];
    [delegate shortcutChanged];
    return YES;
}
- (ShortcutResult)recordEvent:(NSEvent *)event {
    NSDictionary *choice=recordedShortcut(event);
    if (!choice) return ShortcutInvalid;
    return [self apply:choice]?ShortcutAccepted:ShortcutConflict;
}
- (BOOL)clear { return [self apply:@{}]; }
- (BOOL)restoreDefault { return [self apply:defaultShortcut()]; }
@end
