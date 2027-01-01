#import <Cocoa/Cocoa.h>
#import <CoreBluetooth/CoreBluetooth.h>
#define CGEventSourceFlagsState(source) 0
#define CGEventSourceCounterForEventType(source,type) ((uint32_t)(type)+1)
#import "input-fixture.h"
#define main appmain
#import "Occulter.m"
#undef main
#import "proximity-fixture.h"
#import "authentication-fixture.h"
#include <assert.h>

static void nearSamples(ProximitySignal *signal,double time) {
    for (int i=2;i>=0;i--) [signal observeRSSI:-55 at:time-i*.2];
}
static void testQuickReturn(void) {
    ProximitySignal *s=[ProximitySignal new];
    assert(![s nearbyForWakeAt:0]);
    for (int i=0;i<12;i++) [s observeRSSI:-88 at:i];
    [s observeRSSI:-61 at:12];
    assert(![s nearbyForWakeAt:12]);
    [s observeRSSI:-60 at:13];
    assert([s nearbyForWakeAt:13] && ![s ticketAt:13]);
    [s observeRSSI:-85 at:14];
    assert(![s nearbyForWakeAt:14]);
    [s observeRSSI:-55 at:30];
    assert([s nearbyForWakeAt:30] && ![s ticketAt:30]);
    assert(![s nearbyForWakeAt:35]);
    [s observeRSSI:-55 at:36];
    [s invalidate];
    assert(![s nearbyForWakeAt:36]);

    // A weaker signal still qualifies through the existing sustained path.
    [s observeRSSI:-65 at:40];
    assert(![s nearbyForWakeAt:40]);
    [s observeRSSI:-65 at:41];
    assert(![s nearbyForWakeAt:41]);
    [s observeRSSI:-65 at:42];
    assert([s nearbyForWakeAt:42] && [s ticketAt:42]);
}
static void testDepartureThreshold(void) {
    ProximitySignal *s=[ProximitySignal new];
    s.watchingDeparture=YES;
    for (int t=0;t<3;t++) [s observeRSSI:-60 at:t];
    NSUInteger original=[s ticketAt:2];
    assert(original);
    // A dip invalidates the wake ticket. Borderline readings still
    // cancel the hide without having to climb back to -65.
    [s observeRSSI:-110 at:3];
    assert(![s ticketAt:3]);
    for (int t=4;t<=15;t++) [s observeRSSI:-75 at:t];
    assert(![s consumeDepartureAt:15] && ![s ticketAt:15]);
    assert([s presenceAt:15].state==PresenceNearby);

    // One recovered interval resets the entire streak. Even-sized
    // intervals use the mean of the middle pair, here exactly -75.
    for (int t=16;t<24;t++) [s observeRSSI:-80 at:t];
    [s observeRSSI:-82 at:24];
    [s observeRSSI:-68 at:25];
    for (int t=26;t<36;t++) {
        [s observeRSSI:-76 at:t];
        assert(![s consumeDepartureAt:t]);
    }
    [s observeRSSI:-76 at:36];
    assert([s consumeDepartureAt:36]);
    nearSamples(s,39);
    nearSamples(s,40);
    assert([s ticketAt:40] && [s ticketAt:40]!=original);

    // An empty interval breaks the streak even before the five-second
    // stale deadline. A single stronger outlier leaves a weak median.
    for (int t=41;t<=46;t++) [s observeRSSI:-80 at:t];
    for (int t=49;t<59;t++) {
        [s observeRSSI:-80 at:t];
        if (t==52) [s observeRSSI:-55 at:52.5];
        assert(![s consumeDepartureAt:t]);
    }
    ProximitySignal *preview=[s previewSignal];
    [preview observeRSSI:-75 at:59];
    assert([preview presenceAt:59].state!=PresenceAway);
    [s observeRSSI:-80 at:59];
    assert([s presenceAt:59].state==PresenceAway);
    // Recovery while input defers the hide vetoes it immediately.
    [s observeRSSI:-74 at:59.25];
    assert(![s consumeDepartureAt:59.25]);
    assert(![s consumeDepartureAt:74] && [s consumeDepartureAt:74.25]);
}
static void testSignal(void) {
    testDepartureThreshold();
    ProximitySignal *s=[ProximitySignal new];
    s.watchingDeparture=YES;
    assert(![s consumeDepartureAt:100] && ![s ticketAt:100]);
    [s observeRSSI:127 at:100];
    [s observeRSSI:-40 at:101];
    assert([s presenceAt:101].state==PresenceChecking);
    [s observeRSSI:-40 at:102];
    assert(![s ticketAt:102]);
    [s observeRSSI:-40 at:103];
    NSUInteger first=[s ticketAt:103];
    assert(first && [s presenceAt:103].state==PresenceNearby);
    [s observeRSSI:-90 at:104];
    assert([s ticketAt:104]==first);
    PresenceSnapshot sample=[s presenceAt:107];
    assert(sample.rssi==-90 && sample.age==3 && sample.state==PresenceNearby);
    assert([s presenceAt:108.99].state==PresenceNearby && [s presenceAt:109].state==PresenceNoSignal);
    assert(![s ticketAt:109] && ![s consumeDepartureAt:110]);
    assert(![s consumeDepartureAt:111] && ![s consumeDepartureAt:118.99]);
    assert([s consumeDepartureAt:119] && ![s consumeDepartureAt:120]);
    nearSamples(s,120);
    assert([s ticketAt:120] && [s ticketAt:120]!=first);
    for (int t=121;t<=136;t++) {
        [s observeRSSI:-90 at:t];
        if (t==126) assert([s presenceAt:t].state==PresenceDistant);
        if (t==130) assert(![s consumeDepartureAt:t]);
        if (t==131) assert([s presenceAt:t].state==PresenceAway && [s consumeDepartureAt:t]);
    }
    assert([s presenceAt:136].state==PresenceAway);
    assert(![s ticketAt:136] && ![s consumeDepartureAt:136]);
    nearSamples(s,140);
    [s observeRSSI:-120 at:141];
    assert(![s consumeDepartureAt:149]);
    nearSamples(s,154);
    assert(![s consumeDepartureAt:156]);
    NSUInteger ticket=[s ticketAt:156];
    s.watchingDeparture=NO;
    assert(ticket && [s ticketAt:157]==ticket);
    s.watchingDeparture=YES;
    assert(![s consumeDepartureAt:180]);
    [s invalidate];
    assert([s presenceAt:180].state==PresenceNoSignal && ![s presenceAt:180].rssi);
    assert(![s ticketAt:180] && ![s consumeDepartureAt:200]);
}

@interface PermissionProbe : Proximity
@property CBManagerAuthorization authorization;
@property NSUInteger creations;
@end
@implementation PermissionProbe
- (CBCentralManager *)newCentral { self.creations++; return nil; }
@end

static void testPermission(void) {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    for (NSNumber *value in @[@(CBManagerAuthorizationNotDetermined),@(CBManagerAuthorizationDenied),
                               @(CBManagerAuthorizationRestricted),@(CBManagerAuthorizationAllowedAlways)]) {
        PermissionProbe *probe=[PermissionProbe new];
        probe.authorization=value.integerValue;
        assert(probe.deviceAccess==(probe.authorization==CBManagerAuthorizationAllowedAlways?DeviceAccessGranted:
            probe.authorization==CBManagerAuthorizationNotDetermined?DeviceAccessUndetermined:DeviceAccessDenied));
        [prefs setObject:@"saved" forKey:walkAwayDeviceKey];
        [prefs setObject:@"Apple Watch" forKey:walkingFamilyKey];
        [prefs setBool:YES forKey:walkingSetupKey];
        [prefs setBool:YES forKey:authenticateOnRestoreKey];
        [prefs setBool:YES forKey:authenticateWhenAwayKey];
        [probe validateSelection];
        assert(!probe.creations);
        if (probe.authorization==CBManagerAuthorizationAllowedAlways) {
            assert(probe.selection && probe.awayPolicy);
            [probe monitor:ProximityDeparture];
            assert(probe.creations==1);
            probe.authorization=CBManagerAuthorizationDenied;
            [probe requestDevices];
            assert(!probe.selection && !probe.awayPolicy && probe.creations==1);
        } else {
            assert(!probe.selection && !probe.awayPolicy);
            assert(![prefs objectForKey:walkingFamilyKey] && ![prefs boolForKey:walkingSetupKey]);
            assert([prefs boolForKey:authenticateOnRestoreKey]);
            [probe monitor:ProximityDeparture];
            __block BOOL completed=NO;
            [probe loadSettingsDevices:^{ completed=YES; }];
            assert(completed && !probe.creations);
            [probe preparePicker:^{} ready:^{}];
            assert(probe.creations==(probe.authorization==CBManagerAuthorizationNotDetermined));
        }
    }
    [prefs setBool:NO forKey:authenticateOnRestoreKey];
    [prefs setObject:@"saved" forKey:walkAwayDeviceKey];
    PermissionProbe *probe=[PermissionProbe new];
    [probe monitor:ProximityDeparture];
    assert(!probe.creations && !probe.selection && ![prefs boolForKey:authenticateOnRestoreKey]);
}

// Feed model replies through the production picker without opening a radio.
@interface ModelPeer : NSObject
@property NSUUID *identifier;
@property NSString *name;
@property(weak) id<CBPeripheralDelegate> delegate;
@end
@implementation ModelPeer
- (BOOL)isKindOfClass:(Class)cls { return cls==CBPeripheral.class || [super isKindOfClass:cls]; }
@end

@interface ModelCentral : NSObject
@property NSArray<ModelPeer *> *peers;
@property NSUInteger connections, releases, scans, stops;
@property(copy) NSDictionary *options;
@end
@implementation ModelCentral
- (CBManagerState)state { return CBManagerStatePoweredOn; }
- (id)sharedPairingAgent { return self; }
- (NSArray *)retrievePairedPeers { return self.peers; }
- (BOOL)isPeerCloudPaired:(ModelPeer *)peer { return ![peer.name isEqual:@"Stranger"]; }
- (BOOL)isScanning { return self.options!=nil; }
- (void)scanForPeripheralsWithServices:(NSArray *)services options:(NSDictionary *)options {
    assert(!self.isScanning && !services);
    self.scans++;
    self.options=options;
}
- (void)stopScan {
    assert(self.isScanning);
    self.stops++;
    self.options=nil;
}
- (void)connectPeripheral:(id)peer options:(id)options { self.connections++; }
- (void)cancelPeripheralConnection:(id)peer { self.releases++; }
@end

@interface Proximity (BluetoothFixture) <CBCentralManagerDelegate>
@end
@interface ModelProbe : PermissionProbe
@property ModelCentral *radio;
@property BOOL legacy;
@end
@implementation ModelProbe
- (CBCentralManager *)newCentral { return (id)self.radio; }
- (NSString *)peerScanKey { return self.legacy?nil:@"peers"; }
@end

static void testScanFilter(void) {
    ModelPeer *watch=[ModelPeer new], *phone=[ModelPeer new];
    watch.identifier=NSUUID.UUID;
    phone.identifier=NSUUID.UUID;
    ModelCentral *radio=[ModelCentral new];
    radio.peers=@[watch,phone];
    ModelProbe *probe=[ModelProbe new];
    probe.radio=radio;
    probe.authorization=CBManagerAuthorizationAllowedAlways;
    [probe requestDevices];
    [probe centralManagerDidUpdateState:(id)radio];
    assert(!radio.scans && probe.presence.state==PresenceInactive);
    [probe choose:watch.identifier.UUIDString];
    [probe monitor:ProximityDeparture];
    assert([radio.options[@"peers"] isEqual:@[watch.identifier]]);
    assert([radio.options[CBCentralManagerScanOptionAllowDuplicatesKey] boolValue]);
    void (^send)(ModelPeer *)=^(ModelPeer *peer){
        for (int i=0;i<3;i++) [probe centralManager:(id)radio didDiscoverPeripheral:(id)peer
            advertisementData:@{} RSSI:@(-50)];
    };
    send(watch);
    assert(probe.presence.state==PresenceNearby);
    NSUInteger ticket=[probe ticketAt:now()];
    assert([probe choose:watch.identifier.UUIDString]);
    assert(ticket && [probe ticketAt:now()]==ticket && probe.selectionReady);
    probe.previewingDevices=YES;
    assert([radio.options[@"peers"] count]==2 && [probe ticketAt:now()]==ticket);
    send(phone);
    assert([probe presenceForDevice:phone.identifier.UUIDString].state==PresenceNearby);
    assert([probe presenceForDevice:watch.identifier.UUIDString].state==PresenceNearby);

    // The two dots belong to the Settings session. Switching targets must
    // preserve both without granting a wake ticket from preview readings.
    NSUInteger previewScans=radio.scans;
    assert([probe choose:phone.identifier.UUIDString]);
    assert([probe presenceForDevice:phone.identifier.UUIDString].state==PresenceNearby);
    assert([probe presenceForDevice:watch.identifier.UUIDString].state==PresenceNearby);
    assert(![probe ticketAt:now()] && ![probe consumeDepartureAt:now()+16]);
    send(watch);
    assert(![probe ticketAt:now()]);
    send(phone);
    assert([probe ticketAt:now()] && [probe ticketAt:now()]!=ticket);
    assert([probe choose:watch.identifier.UUIDString]);
    assert(![probe ticketAt:now()] && radio.scans==previewScans);
    assert([probe presenceForDevice:phone.identifier.UUIDString].state==PresenceNearby);
    assert([probe presenceForDevice:watch.identifier.UUIDString].state==PresenceNearby);
    send(watch);
    ticket=[probe ticketAt:now()];
    assert(ticket);
    probe.previewingDevices=NO;
    assert([radio.options[@"peers"] isEqual:@[watch.identifier]]);
    assert([probe presenceForDevice:phone.identifier.UUIDString].state==PresenceInactive);
    assert([probe ticketAt:now()]==ticket);
    NSUInteger scans=radio.scans,stops=radio.stops;
    // A phone that vanished while the menu was open cannot replace the watch.
    radio.peers=@[watch];
    assert(![probe choose:phone.identifier.UUIDString]);
    assert([probe.selection isEqual:watch.identifier.UUIDString] && !probe.devices[phone.identifier.UUIDString]);
    radio.peers=@[watch,phone];
    [probe requestDevices];
    assert(ticket && [probe ticketAt:now()]==ticket && radio.scans==scans && radio.stops==stops);
    [probe choose:phone.identifier.UUIDString];
    assert(radio.stops==stops+1 && radio.scans==scans+1 && [radio.options[@"peers"] isEqual:@[phone.identifier]]);
    send(watch);
    assert(![probe ticketAt:now()] && probe.presence.state==PresenceNoSignal);
    send(phone);
    assert([probe ticketAt:now()] && [probe ticketAt:now()]!=ticket);
    [probe monitor:ProximityStopped];
    assert(!radio.isScanning && ![probe ticketAt:now()] && probe.presence.state==PresenceInactive);

    // Picker-only scans must not seed a later authentication ticket.
    probe.previewingDevices=YES;
    send(phone);
    assert([probe presenceForDevice:phone.identifier.UUIDString].state==PresenceNearby);
    assert(![probe ticketAt:now()] && !probe.checkingActivity);
    probe.previewingDevices=NO;
    assert(!radio.isScanning);

    // A system without peer filtering still has to enforce the selected UUID.
    probe.legacy=YES;
    [probe monitor:ProximityContinuity];
    assert(radio.isScanning && !radio.options[@"peers"]);
    send(watch);
    assert(![probe ticketAt:now()] && probe.presence.state==PresenceNoSignal);
    send(phone);
    assert([probe ticketAt:now()]);
    radio.peers=@[watch];
    [probe requestDevices];
    assert(!radio.isScanning && ![probe ticketAt:now()]);
    [probe monitor:ProximityStopped];
    [probe choose:nil];
}

static void testModels(void) {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    for (NSString *family in @[@"Apple TV",@"iPad",@"Mac",@"iPod",@"Future Family"]) {
        [prefs setObject:@"saved" forKey:walkAwayDeviceKey];
        [prefs setObject:family forKey:walkingFamilyKey];
        [prefs setBool:YES forKey:authenticateWhenAwayKey];
        PermissionProbe *probe=[PermissionProbe new];
        probe.authorization=CBManagerAuthorizationAllowedAlways;
        [probe validateSelection];
        assert(!probe.selection && !probe.awayPolicy && !probe.creations);
    }
    NSArray *models=@[@"Watch7,1",@"iPhone18,2",@"Unknown",@"AppleTV14,1",@"iPad13,2",@"MacBookPro18,2",@"iPod9,1",@"Stranger"];
    NSMutableArray<ModelPeer *> *peers=[NSMutableArray array];
    for (NSString *model in models) {
        ModelPeer *peer=[ModelPeer new];
        peer.identifier=NSUUID.UUID;
        peer.name=[model hasPrefix:@"AppleTV"]?@"Living Room":model;
        [peers addObject:peer];
    }
    NSString *tv=peers[3].identifier.UUIDString;
    [prefs setObject:tv forKey:walkAwayDeviceKey];
    [prefs setBool:YES forKey:authenticateWhenAwayKey];
    ModelProbe *probe=[ModelProbe new];
    probe.authorization=CBManagerAuthorizationAllowedAlways;
    probe.radio=[ModelCentral new];
    probe.radio.peers=peers;
    __block int completions=0, invalidations=0;
    probe.selectionInvalidated=^{ invalidations++; };
    [probe preparePicker:^{} ready:^{ completions++; }];
    [probe centralManagerDidUpdateState:(id)probe.radio];
    assert(!completions && probe.radio.connections==7 && !peers.lastObject.delegate);
    for (NSUInteger i=0;i<7;i++) {
        CBMutableCharacteristic *field=[[CBMutableCharacteristic alloc]
            initWithType:[CBUUID UUIDWithString:@"2A24"] properties:CBCharacteristicPropertyRead
            value:[models[i] dataUsingEncoding:NSUTF8StringEncoding] permissions:CBAttributePermissionsReadable];
        [peers[i].delegate peripheral:(id)peers[i] didUpdateValueForCharacteristic:field error:nil];
    }
    assert(completions==1 && invalidations==1 && !probe.selection && !probe.awayPolicy);
    assert(probe.devices.count==3 && probe.radio.releases==7);
    for (NSUInteger i=0;i<3;i++) assert(probe.devices[peers[i].identifier.UUIDString]);
    [probe choose:tv];
    assert(!probe.selection);
    [probe loadSettingsDevices:^{ completions++; }];
    assert(completions==2 && probe.devices.count==3 && probe.radio.connections==7);
    [probe preparePicker:^{} ready:^{ completions++; }];
    assert(probe.radio.connections==8);
    [probe cancelPicker];
    assert(completions==2 && probe.radio.releases==8 && !peers[2].delegate);
}

@interface SimulatedDevice : Proximity
@end
@implementation SimulatedDevice
- (NSString *)selection { return @"selected"; }
- (void)monitor:(ProximityMode)mode {
    self.signal.watchingDeparture=mode==ProximityDeparture;
    if (mode==ProximityStopped) [self.signal invalidate];
}
@end
@interface SimulatedHelper : DisplayHelperConnection
@property BOOL disarmed;
@end
@implementation SimulatedHelper
- (BOOL)controlling { return !self.disarmed; }
- (void)endProtection { self.disarmed=YES; }
@end
@interface SimulatedInput : InputMonitor
@property double elapsed;
@end
@implementation SimulatedInput
- (double)idleSeconds { return self.elapsed; }
@end
@interface PromptCover : PrivacyCover
@end
@implementation PromptCover
- (void)hide { [self discard]; }
@end
@interface ProximityTest : AppDelegate
@end
@implementation ProximityTest {
    int hides, covers;
}
- (void)schedule {}
- (void)showCover { covers++; }
- (HideResult)dark:(int)seconds { hides++; return HideStarted; }
- (void)checkScanPolicy {
    ModelPeer *watch=[ModelPeer new];
    watch.identifier=NSUUID.UUID;
    ModelCentral *radio=[ModelCentral new];
    radio.peers=@[watch];
    ModelProbe *probe=[ModelProbe new];
    probe.radio=radio;
    probe.authorization=CBManagerAuthorizationAllowedAlways;
    proximity=probe;
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    [prefs setBool:YES forKey:authenticateOnRestoreKey];
    [prefs removeObjectForKey:authenticateWhenAwayKey];
    [awakeSession select:-1];
    [self selectDelay:0];

    // Settings can query and remember the watch without either feature enabled.
    [probe requestDevices];
    [probe centralManagerDidUpdateState:(id)radio];
    [probe choose:watch.identifier.UUIDString];
    [self proximityPreferencesChanged];
    [self selectDelay:5];
    assert(probe.selection && !radio.scans);

    [self selectDelay:HideWalkingAway];
    assert(radio.isScanning && radio.scans==1);
    [self selectDelay:0];
    assert(!radio.isScanning && radio.stops==1 && probe.selection);

    [awakeSession stop];
    [prefs setBool:YES forKey:authenticateWhenAwayKey];
    [self proximityPreferencesChanged];
    assert(radio.isScanning && radio.scans==2);
    [awakeSession select:-1];
    [self selectDelay:HideWalkingAway];
    [prefs removeObjectForKey:authenticateWhenAwayKey];
    [self proximityPreferencesChanged];
    assert(radio.isScanning && radio.scans==2 && radio.stops==1);
    [self selectDelay:0];
    [probe requestDevices];
    assert(!radio.isScanning && radio.stops==2 && radio.scans==2 && probe.selection);
    [awakeSession stop];
    // With no ticket at hide time, only While Away keeps listening.
    [prefs setInteger:WhileAway forKey:authenticateWhenAwayKey];
    [self proximityPreferencesChanged];
    assert(radio.isScanning && ![probe ticketAt:now()]);
    assert([self advance:StartProtectedHide] && [self advance:PanelReady]);
    assert([self inputPollAt:now()+6] && radio.isScanning);
    authentication=[[FakeAuthentication alloc] initWithDelegate:self];
    void (^reading)(NSInteger)=^(NSInteger rssi) {
        [probe centralManager:(id)radio didDiscoverPeripheral:(id)watch advertisementData:@{} RSSI:@(rssi)];
    };
    // An ordinary wake keeps the scan alive and accepts the first strong
    // reading, even with a native reply still queued.
    NSUInteger scans=radio.scans;
    assert([self advance:WakeInput] && [self advance:RestoreFinished]);
    cover=[PromptCover new];
    [self prompt];
    FakeContext *request=authentication.context;
    assert(request && radio.isScanning && radio.scans==scans);
    ModelPeer *other=[ModelPeer new];
    other.identifier=NSUUID.UUID;
    [probe centralManager:(id)radio didDiscoverPeripheral:(id)other advertisementData:@{} RSSI:@(-45)];
    reading(-85);
    reading(-61);
    assert(flow.phase==Authenticating && authentication.context==request);
    reading(-60);
    assert(flow.phase==Awake && !cover && !flow.awaitingReturn && !probe.selectedDeviceObserved);
    assert(request.invalidated && !authentication.deadline && !authentication.context);
    uint64_t revision=flow.revision;
    answer(request,NO,nil);
    assert(flow.phase==Awake && flow.revision==revision);

    // A reading in the display handoff gap is rechecked on presentation.
    [probe.signal invalidate];
    assert([self advance:StartProtectedHide] && [self advance:PanelReady]);
    assert([self advance:WakeInput]);
    reading(-55);
    assert(flow.phase==Waking && flow.requiresAuth);
    assert([self advance:RestoreFinished]);
    cover=[PromptCover new];
    [self prompt];
    assert(flow.phase==Awake && !cover && !authentication.context);

    // Cancelling the request first closes the window for automatic reveal.
    [probe.signal invalidate];
    assert([self advance:StartProtectedHide] && [self advance:PanelReady]);
    assert([self advance:WakeInput] && [self advance:RestoreFinished]);
    cover=[PromptCover new];
    [self prompt];
    answer(authentication.context,NO,nil);
    assert(flow.phase==Reblanking && !flow.awaitingReturn);
    reading(-50);
    assert(flow.phase==Reblanking && flow.requiresAuth);
    cover=nil;
    assert([self advance:SystemHandoff]);
    hides=0;
    [probe choose:nil];
    [self proximityPreferencesChanged];
    assert(!radio.isScanning);
}
- (void)run {
    [self checkScanPolicy];
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    [prefs setBool:YES forKey:authenticateWhenAwayKey];
    proximity=[SimulatedDevice new];
    assert(proximity.awayPolicy==AfterBeingAway);
    __weak ProximityTest *owner=self;
    proximity.activityCheckChanged=^{ [owner proximityActivityChanged]; };
    SimulatedInput *activity=[[SimulatedInput alloc] initWithDelegate:self];
    input=activity;
    activity.elapsed=30;
    nearSamples(proximity.signal,now()-15);
    [self idleProgress];
    assert(!hides && self.inputMode==InputStopped);
    [awakeSession select:-1];
    assert(self.inputMode==InputStopped);
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:walkingSetupKey];
    [self selectDelay:HideWalkingAway];
    assert(self.inputMode==InputStopped && !self.idleDelay);
    assert(awakeSession.hideChoice==HideWalkingAway);
    // No input sampler until the signal has been weak or absent for three seconds.
    activity.elapsed=1;
    nearSamples(proximity.signal,now()-12);
    assert(self.inputMode==InputStopped);
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:3.5]];
    assert(self.inputMode==InputIdle && input.polling);
    [self idleProgress];
    assert(!hides && self.inputMode==InputIdle && input.polling);
    activity.elapsed=2.99;
    [self idleProgress];
    assert(!hides && input.polling);
    // No further Bluetooth reading is needed, even after repeated deferrals.
    activity.elapsed=3;
    [self idleProgress];
    [self idleProgress];
    assert(hides==1 && self.inputMode==InputStopped && !input.polling);
    // Re-establishing presence while deferred cancels that departure.
    nearSamples(proximity.signal,now()-16);
    activity.elapsed=1;
    [self idleProgress];
    nearSamples(proximity.signal,now());
    activity.elapsed=30;
    [self idleProgress];
    [self idleProgress];
    assert(hides==1);
    [awakeSession stop];
    for (int scenario=0;scenario<5;scenario++) {
        flow=(SessionState){0};
        nearSamples(proximity.signal,now());
        assert([self advance:StartProtectedHide]);
        assert(flow.nearbyTicket);
        assert([self advance:PanelReady]);
        SimulatedHelper *child=[[SimulatedHelper alloc] initWithDelegate:self];
        helper=child;
        if (scenario==1) {
            [proximity.signal invalidate];
            nearSamples(proximity.signal,now());
        }
        if (scenario==2) assert([self advance:PanelChanged]);
        if (scenario==3) flow.nearbyTicket=0;
        if (scenario==4) {
            helper=nil;
            assert([self inputPollAt:now()+6] && !flow.nearbyTicket);
            nearSamples(proximity.signal,now());
            helper=child;
        }
        [self requestWake];
        assert(flow.phase==Waking && child.disarmed==(scenario==0));
        assert(flow.requiresAuth==(scenario!=0) && covers==scenario);
        assert([self advance:RestoreFinished]);
        assert(flow.phase==(scenario?Authenticating:Awake));
        assert(!flow.awaitingReturn && !proximity.selectedDeviceObserved);
        helper=nil;
    }

    [prefs setInteger:WhileAway forKey:authenticateWhenAwayKey];
    for (int scenario=0;scenario<6;scenario++) {
        flow=(SessionState){0};
        [proximity.signal invalidate];
        // No signal, weak, returned, first arrival, reconnect, and lost again.
        if (scenario==1 || scenario==2) [proximity.signal observeRSSI:-85 at:now()];
        assert([self advance:StartProtectedHide]);
        assert(flow.requiresAuth && flow.allowReturn && !flow.nearbyTicket);
        assert([self advance:PanelReady]);
        assert([self inputPollAt:now()]);
        if (scenario>=2) [proximity.signal observeRSSI:-60 at:now()];
        assert(![proximity ticketAt:now()]);
        if (scenario==4) assert([self advance:PanelChanged]);
        if (scenario==5) [proximity.signal invalidate];
        SimulatedHelper *child=[[SimulatedHelper alloc] initWithDelegate:self];
        helper=child;
        int before=covers;
        [self requestWake];
        BOOL nearby=scenario==2 || scenario==3;
        assert(flow.phase==Waking && child.disarmed==nearby);
        assert(flow.requiresAuth==!nearby && covers==before+!nearby);
        assert([self advance:RestoreFinished]);
        assert(flow.phase==(nearby?Awake:Authenticating));
        assert(flow.awaitingReturn==(!nearby && scenario!=4));
        helper=nil;
    }
    // A new wake after reblanking can use newly confirmed presence.
    assert([self advance:RequestBlack] && [self advance:PanelReady]);
    nearSamples(proximity.signal,now());
    helper=[[SimulatedHelper alloc] initWithDelegate:self];
    [self requestWake];
    assert(!flow.requiresAuth && [self advance:RestoreFinished] && !flow.allowReturn);
    helper=nil;
}
@end
int main(void) { @autoreleasepool {
    testPermission();
    testModels();
    testScanFilter();
    testSignal();
    testQuickReturn();
    [[ProximityTest new] run];
    puts("Walk-away trigger, stale proximity, return and protected wake passed");
}}
