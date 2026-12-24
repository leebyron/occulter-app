#import <Cocoa/Cocoa.h>
#import <CoreBluetooth/CoreBluetooth.h>
#define CGEventSourceFlagsState(source) 0
#define CGEventSourceCounterForEventType(source,type) ((uint32_t)(type)+1)
#import "input-fixture.h"
#define main appmain
#import "Occulter.m"
#undef main
#import "proximity-fixture.h"
#include <assert.h>

static void nearSamples(ProximitySignal *signal,double time) {
    for (int i=2;i>=0;i--) [signal observeRSSI:-55 at:time-i*.2];
}
static void testSignal(void) {
    ProximitySignal *s=[ProximitySignal new];
    s.watchingDeparture=YES;
    assert(![s consumeDepartureAt:100] && ![s ticketAt:100]);
    [s observeRSSI:127 at:100];
    [s observeRSSI:-40 at:101];
    [s observeRSSI:-40 at:102];
    assert(![s ticketAt:102]);
    [s observeRSSI:-40 at:103];
    NSUInteger first=[s ticketAt:103];
    assert(first);
    [s observeRSSI:-90 at:104];
    assert([s ticketAt:104]==first);
    assert(![s ticketAt:109] && ![s consumeDepartureAt:110]);
    assert([s consumeDepartureAt:111] && ![s consumeDepartureAt:115]);
    nearSamples(s,120);
    assert([s ticketAt:120] && [s ticketAt:120]!=first);
    for (int t=121;t<=136;t++) [s observeRSSI:-90 at:t];
    assert(![s ticketAt:136] && [s consumeDepartureAt:136]);
    nearSamples(s,150);
    NSUInteger ticket=[s ticketAt:150];
    s.watchingDeparture=NO;
    assert(ticket && [s ticketAt:151]==ticket);
    s.watchingDeparture=YES;
    assert(![s consumeDepartureAt:158]);
    [s invalidate];
    assert(![s ticketAt:150] && ![s consumeDepartureAt:200]);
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
            assert(probe.selection && probe.whenAway);
            [probe monitor:ProximityDeparture];
            assert(probe.creations==1);
            probe.authorization=CBManagerAuthorizationDenied;
            [probe requestDevices];
            assert(!probe.selection && !probe.whenAway && probe.creations==1);
        } else {
            assert(!probe.selection && !probe.whenAway);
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
    assert(!radio.scans);
    [probe choose:watch.identifier.UUIDString];
    [probe monitor:ProximityDeparture];
    assert([radio.options[@"peers"] isEqual:@[watch.identifier]]);
    assert([radio.options[CBCentralManagerScanOptionAllowDuplicatesKey] boolValue]);
    void (^send)(ModelPeer *)=^(ModelPeer *peer){
        for (int i=0;i<3;i++) [probe centralManager:(id)radio didDiscoverPeripheral:(id)peer
            advertisementData:@{} RSSI:@(-50)];
    };
    send(watch);
    NSUInteger ticket=[probe ticketAt:now()];
    assert([probe choose:watch.identifier.UUIDString]);
    assert(ticket && [probe ticketAt:now()]==ticket && probe.selectionReady);
    // A phone that vanished while the menu was open cannot replace the watch.
    radio.peers=@[watch];
    assert(![probe choose:phone.identifier.UUIDString]);
    assert([probe.selection isEqual:watch.identifier.UUIDString] && !probe.devices[phone.identifier.UUIDString]);
    radio.peers=@[watch,phone];
    [probe requestDevices];
    assert(ticket && [probe ticketAt:now()]==ticket && radio.scans==1 && !radio.stops);
    [probe choose:phone.identifier.UUIDString];
    assert(radio.stops==1 && radio.scans==2 && [radio.options[@"peers"] isEqual:@[phone.identifier]]);
    send(watch);
    assert(![probe ticketAt:now()]);
    send(phone);
    assert([probe ticketAt:now()] && [probe ticketAt:now()]!=ticket);
    [probe monitor:ProximityStopped];
    assert(!radio.isScanning && ![probe ticketAt:now()]);

    // A system without peer filtering still has to enforce the selected UUID.
    probe.legacy=YES;
    [probe monitor:ProximityContinuity];
    assert(radio.isScanning && !radio.options[@"peers"]);
    send(watch);
    assert(![probe ticketAt:now()]);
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
        assert(!probe.selection && !probe.whenAway && !probe.creations);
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
    assert(completions==1 && invalidations==1 && !probe.selection && !probe.whenAway);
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
- (BOOL)whenAway { return YES; }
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
    [probe choose:nil];
    [awakeSession stop];
}
- (void)run {
    [self checkScanPolicy];
    proximity=[SimulatedDevice new];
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
    nearSamples(proximity.signal,now());
    assert(self.inputMode==InputStopped);
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:3.5]];
    assert(self.inputMode==InputIdle && input.polling);
    [input stop];
    activity.elapsed=1;
    assert([proximity.signal consumeDepartureAt:now()+8]);
    assert(self.inputMode==InputStopped);
    nearSamples(proximity.signal,now()-10);
    [self idleProgress];
    assert(!hides);
    activity.elapsed=30;
    nearSamples(proximity.signal,now()-11);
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
        helper=nil;
    }
}
@end
int main(void) { @autoreleasepool {
    testPermission();
    testModels();
    testScanFilter();
    testSignal();
    [[ProximityTest new] run];
    puts("Walk-away trigger, stale proximity, return and protected wake passed");
}}
