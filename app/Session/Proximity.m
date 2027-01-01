#import "Session/Proximity.h"
#import "PreferenceKeys.h"
#import <CoreBluetooth/CoreBluetooth.h>
#import "Session/ProximitySignal.h"

// Optional CoreBluetooth scan hint. Older systems can still filter locally.
extern NSString *const CBCentralManagerScanOptionPeersKey __attribute__((weak_import));

// Unknown peers remain selectable because an offline phone or watch may
// never answer the model query. A name can change and cannot establish type.
static BOOL eligibleFamily(NSString *family) {
    return !family.length || [family isEqual:@"Apple Watch"] || [family isEqual:@"iPhone"];
}

// Private selectors are optional. Never substitute an unpaired advertisement
// or a matching display name when the OS cannot confirm cloud pairing.
@protocol CloudPairing
- (NSArray<CBPeripheral *> *)retrievePairedPeers;
- (BOOL)isPeerCloudPaired:(CBPeripheral *)peer;
@end
@interface CBCentralManager (CloudPairing)
- (id<CloudPairing,NSObject>)sharedPairingAgent;
@end

@interface Proximity () <CBCentralManagerDelegate, CBPeripheralDelegate>
@property(nonatomic,readonly) ProximitySignal *signal;
@end
@implementation Proximity {
    CBCentralManager *central;
    id<CloudPairing,NSObject> agent;
    BOOL monitoring, resolvedModels, retriedModels;
    NSUUID *target;
    NSSet<NSUUID *> *scanPeers;
    NSMutableDictionary<NSUUID *,ProximitySignal *> *previews;
    NSTimer *refresh, *pickerTimeout;
    NSMutableDictionary<NSString *,CBPeripheral *> *pending;
    NSMutableDictionary<NSString *,NSString *> *families;
    void (^pickerLooking)(void), (^pickerReady)(void);
}
- (instancetype)init {
    if ((self=[super init])) {
        _signal=[ProximitySignal new];
        __weak Proximity *owner=self;
        _signal.activityCheckChanged=^{
            void (^changed)(void)=owner.activityCheckChanged;
            if (changed) changed();
        };
        _devices=@{};
        families=[NSMutableDictionary dictionary];
        NSString *family=[NSUserDefaults.standardUserDefaults stringForKey:walkingFamilyKey];
        if (family && self.selection) families[self.selection]=family;
    }
    return self;
}
- (void)dealloc {
    [refresh invalidate];
    [pickerTimeout invalidate];
}
- (NSString *)selection { return [NSUserDefaults.standardUserDefaults stringForKey:walkAwayDeviceKey]; }
- (AwayPolicy)awayPolicy {
    NSInteger value=[NSUserDefaults.standardUserDefaults integerForKey:authenticateWhenAwayKey];
    return value==AfterBeingAway || value==WhileAway ? value : AwayDisabled;
}
- (BOOL)selectionReady {
    return self.selection.length && !self.status && [NSUserDefaults.standardUserDefaults boolForKey:walkingSetupKey];
}
- (BOOL)choose:(NSString *)identifier {
    // Pairing can change while AppKit tracks the menu. Validate before
    // committing the choice, using one snapshot for the selection and scan.
    BOOL verify=central.state==CBManagerStatePoweredOn && !pickerReady;
    NSDictionary *list=verify?[self pairedDevicesResolving:nil]:self.devices;
    if (identifier && (!list[identifier] || !eligibleFamily(families[identifier]))) {
        if (verify) [self publishDevices:list];
        return NO;
    }
    if (![identifier isEqual:self.selection]) [self.signal invalidate];
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    [prefs setObject:identifier forKey:walkAwayDeviceKey];
    [prefs setObject:identifier?families[identifier]:nil forKey:walkingFamilyKey];
    if (identifier) [prefs setBool:YES forKey:walkingSetupKey];
    else {
        [prefs removeObjectForKey:authenticateWhenAwayKey];
        [prefs removeObjectForKey:walkingSetupKey];
    }
    if (verify) [self publishDevices:list];
    else if (!pickerReady && self.changed) self.changed();
    return YES;
}
- (CBManagerAuthorization)authorization { return CBManager.authorization; }
- (DeviceAccess)deviceAccess {
    switch (self.authorization) {
        case CBManagerAuthorizationAllowedAlways: return DeviceAccessGranted;
        case CBManagerAuthorizationNotDetermined: return DeviceAccessUndetermined;
        default: return DeviceAccessDenied;
    }
}
- (void)disableForMissingAccess {
    BOOL configured=self.selection.length || self.awayPolicy;
    [self releaseModelConnections];
    // Drop both scan roles together. Narrowing the preview filter first
    // could otherwise restart the selected scan after access was revoked.
    _previewingDevices=NO;
    [self monitor:ProximityStopped];
    if (previews) [self scanForTarget:nil];
    [self.signal invalidate];
    resolvedModels=NO;
    [families removeAllObjects];
    central.delegate=nil;
    central=nil;
    target=nil;
    agent=nil;
    _devices=@{};
    _status=self.authorization==CBManagerAuthorizationNotDetermined?nil:NSLocalizedString(@"Allow Bluetooth in System Settings",nil);
    if (configured) {
        [self choose:nil];
        if (self.selectionInvalidated) self.selectionInvalidated();
    } else if (self.changed) self.changed();
    [self finishPicker];
}
// A previously unknown selection may resolve to an excluded family. Clear
// conditional authentication and let the session owner remove Walking Away.
- (void)clearIneligibleSelection {
    NSString *key=self.selection;
    if (!key || eligibleFamily(families[key])) return;
    [self choose:nil];
    if (self.selectionInvalidated) self.selectionInvalidated();
}
- (void)validateSelection {
    [self clearIneligibleSelection];
    if ((self.selection.length || self.awayPolicy) && self.authorization!=CBManagerAuthorizationAllowedAlways)
        [self disableForMissingAccess];
}
- (CBCentralManager *)newCentral {
    return [[CBCentralManager alloc] initWithDelegate:self queue:nil
        options:@{CBCentralManagerOptionShowPowerAlertKey:@NO}];
}
- (void)requestDevices { [self loadDevicesAllowingPrompt:NO]; }
- (void)loadDevicesAllowingPrompt:(BOOL)explicitSetup {
    // Constructing a central can prompt even with the power alert disabled.
    CBManagerAuthorization access=self.authorization;
    if (access!=CBManagerAuthorizationAllowedAlways &&
        !(explicitSetup && access==CBManagerAuthorizationNotDetermined)) {
        [self disableForMissingAccess];
        return;
    }
    if (!central) {
        _status=NSLocalizedString(@"Checking Bluetooth…",nil);
        central=[self newCentral];
    } else [self centralManagerDidUpdateState:central];
}
- (PresenceSnapshot)presence {
    return target && central.isScanning ? [self.signal presenceAt:NSProcessInfo.processInfo.systemUptime] : (PresenceSnapshot){PresenceInactive,0,0};
}
- (void)setPreviewingDevices:(BOOL)preview {
    if (_previewingDevices==preview) return;
    _previewingDevices=preview;
    [self scanForTarget:target];
}
- (PresenceSnapshot)presenceForDevice:(NSString *)identifier {
    if (!previews && [identifier isEqual:target.UUIDString]) return self.presence;
    NSUUID *key=[[NSUUID alloc] initWithUUIDString:identifier];
    ProximitySignal *preview=key?previews[key]:nil;
    return preview?[preview presenceAt:NSProcessInfo.processInfo.systemUptime]:(PresenceSnapshot){PresenceInactive,0,0};
}
- (BOOL)checkingActivity { return self.signal.checkingActivity; }
- (BOOL)nearbyForWakeAt:(double)time { return [self.signal nearbyForWakeAt:time]; }
- (NSUInteger)ticketAt:(double)time { return [self.signal ticketAt:time]; }
- (BOOL)consumeDepartureAt:(double)time { return [self.signal consumeDepartureAt:time]; }
- (void)monitor:(ProximityMode)mode {
    BOOL active=mode!=ProximityStopped && self.selection.length;
    self.signal.watchingDeparture=active && mode==ProximityDeparture;
    if (active==monitoring) return;
    monitoring=active;
    if (active) [self requestDevices];
    else {
        [refresh invalidate]; refresh=nil;
        [self scanForTarget:nil];
    }
}
- (void)centralManagerDidUpdateState:(CBCentralManager *)manager {
    if (manager!=central) return;
    if (central.state==CBManagerStateUnauthorized) {
        [self disableForMissingAccess];
        return;
    }
    if (central.state!=CBManagerStatePoweredOn) {
        [self releaseModelConnections];
        [self.signal invalidate];
        [refresh invalidate]; refresh=nil;
        agent=nil; target=nil; scanPeers=nil; previews=nil;
        _devices=@{};
        _status=central.state==CBManagerStatePoweredOff?NSLocalizedString(@"Turn on Bluetooth",nil):NSLocalizedString(@"Bluetooth unavailable",nil);
    } else {
        // Present the settings row as soon as access is available, before
        // enumerating peers or waiting for the model characteristics.
        void (^looking)(void)=pickerLooking;
        pickerLooking=nil;
        if (looking) looking();
        agent=[central respondsToSelector:@selector(sharedPairingAgent)]?central.sharedPairingAgent:nil;
        [self refreshDevices];
        if (monitoring && !refresh) {
            __weak Proximity *owner=self;
            refresh=[NSTimer scheduledTimerWithTimeInterval:30 repeats:YES block:^(NSTimer *timer){
                [owner refreshDevices];
            }];
            refresh.tolerance=3;
        }
        return;
    }
    if (self.changed) self.changed();
    if (central.state!=CBManagerStateUnknown && central.state!=CBManagerStateResetting)
        [self finishPicker];
}
// nil means that cloud pairing is unavailable. An empty result means the
// check succeeded and found no eligible devices. Only a picker asks for models.
- (NSDictionary *)pairedDevicesResolving:(NSMutableDictionary *)unresolved {
    if (![agent respondsToSelector:@selector(retrievePairedPeers)] ||
        ![agent respondsToSelector:@selector(isPeerCloudPaired:)]) return nil;
    id peers=[agent retrievePairedPeers];
    if (![peers isKindOfClass:NSArray.class] && ![peers isKindOfClass:NSSet.class]) return nil;
    NSMutableDictionary *list=[NSMutableDictionary dictionary];
    for (CBPeripheral *peer in peers) {
        if (![peer isKindOfClass:CBPeripheral.class] || ![agent isPeerCloudPaired:peer]) continue;
        NSString *key=peer.identifier.UUIDString;
        if (!key || !eligibleFamily(families[key])) continue;
        list[key]=peer.name.length?peer.name:NSLocalizedString(@"Unnamed Device",nil);
        if (unresolved && !families[key]) unresolved[key]=peer;
    }
    return list;
}
- (void)refreshDevices {
    BOOL resolve=pickerReady && !pending;
    if (resolve) pending=[NSMutableDictionary dictionary];
    [self publishDevices:[self pairedDevicesResolving:resolve?pending:nil]];
    if (resolve) [self readModels];
}
- (void)publishDevices:(NSDictionary *)list {
    BOOL supported=list!=nil;
    if (!supported) list=@{};
    BOOL changed=![_devices isEqual:list];
    NSString *oldStatus=_status;
    if (changed) _devices=[list copy];
    NSString *selected=self.selection;
    _status=!supported?NSLocalizedString(@"Cloud pairing unavailable",nil):!list.count?NSLocalizedString(@"No eligible devices",nil):
        selected && !list[selected]?NSLocalizedString(@"Device unavailable",nil):nil;
    [self scanForTarget:monitoring && selected && list[selected]?[[NSUUID alloc] initWithUUIDString:selected]:nil];
    // A picker publishes its list only through its completion, after model
    // reads settle. A raw name list would temporarily have a different order.
    if (!pickerReady && self.changed && (changed || ![oldStatus?:@"" isEqual:_status?:@""])) self.changed();
}
- (NSString *)peerScanKey {
    return &CBCentralManagerScanOptionPeersKey ? CBCentralManagerScanOptionPeersKey : nil;
}
- (void)scanForTarget:(NSUUID *)next {
    // Expanding the filter for Settings must not interrupt the selected
    // device's departure timer or transfer preview readings into a wake ticket.
    if (![target isEqual:next] || !central.isScanning) [self.signal invalidate];
    target=next;
    NSMutableSet *peers=[NSMutableSet set];
    if (target) [peers addObject:target];
    NSMutableDictionary *visible=nil;
    if (self.previewingDevices && central.state==CBManagerStatePoweredOn) {
        visible=[NSMutableDictionary dictionary];
        for (NSString *key in self.devices) {
            NSUUID *uuid=[[NSUUID alloc] initWithUUIDString:key];
            if (!uuid) continue;
            // Keep a display history for every row, even when it becomes
            // the target. Only the active signal can seed a preview.
            visible[uuid]=previews[uuid]?:([uuid isEqual:target]?[self.signal previewSignal]:[ProximitySignal new]);
            [peers addObject:uuid];
        }
    }
    previews=visible;
    if (central.isScanning && [scanPeers isEqual:peers]) return;
    if (central.isScanning) [central stopScan];
    scanPeers=peers;
    if (!peers.count) return;

    // Repeated readings drive both signal smoothing and the silence deadline.
    // Filter before delivery to avoid waking for every nearby BLE advertiser.
    NSString *key=[self peerScanKey];
    NSMutableDictionary *options=[@{CBCentralManagerScanOptionAllowDuplicatesKey:@YES} mutableCopy];
    if (key) options[key]=scanPeers.allObjects;
    [central scanForPeripheralsWithServices:nil options:options];
}
- (void)centralManager:(CBCentralManager *)manager didDiscoverPeripheral:(CBPeripheral *)peer
    advertisementData:(NSDictionary *)data RSSI:(NSNumber *)rssi {
    // The optional filter can be ignored. Also reject queued results after a switch.
    if (manager!=central) return;
    BOOL selected=monitoring && [target isEqual:peer.identifier];
    ProximitySignal *preview=previews[peer.identifier];
    if (!selected && !preview) return;
    double time=NSProcessInfo.processInfo.systemUptime;
    [preview observeRSSI:rssi.integerValue at:time];
    if (selected) {
        [self.signal observeRSSI:rssi.integerValue at:time];
        if (self.selectedDeviceObserved) self.selectedDeviceObserved();
    }
}

// Device Information service, Model Number String. Never infer a device
// family from its editable name. Release our connections before presenting.
- (NSString *)familyForDevice:(NSString *)identifier { return families[identifier]; }
- (void)loadSettingsDevices:(void (^)(void))ready {
    [self cancelPicker];
    if (resolvedModels) {
        [self requestDevices];
        ready();
        return;
    }
    pickerReady=[ready copy];
    [self loadDevicesAllowingPrompt:NO];
}
- (void)preparePicker:(void (^)(void))looking ready:(void (^)(void))ready {
    [self cancelPicker];
    pickerLooking=[looking copy];
    pickerReady=[ready copy];
    [self loadDevicesAllowingPrompt:YES];
}
- (void)cancelPicker {
    pickerLooking=nil;
    pickerReady=nil;
    retriedModels=NO;
    [self releaseModelConnections];
}
- (void)releaseModelConnections {
    [pickerTimeout invalidate]; pickerTimeout=nil;
    for (CBPeripheral *peer in pending.allValues) {
        peer.delegate=nil;
        [central cancelPeripheralConnection:peer];
    }
    pending=nil;
}
- (void)finishPicker {
    if (pending && _devices.count && central.state==CBManagerStatePoweredOn) {
        NSMutableSet *known=[NSMutableSet set];
        BOOL missing=NO;
        for (NSString *key in _devices) {
            if (families[key]) [known addObject:families[key]];
            else missing=YES;
        }
        // A cold Bluetooth launch can miss the first connection. Give
        // unresolved peers one more chance before exposing the menu.
        if (missing && !retriedModels &&
            (![known containsObject:@"Apple Watch"] || ![known containsObject:@"iPhone"])) {
            retriedModels=YES;
            [self releaseModelConnections];
            [self refreshDevices];
            return;
        }
        // Bound automatic connection attempts even if all peers are offline.
        resolvedModels=YES;
    }
    void (^ready)(void)=pickerReady;
    [self cancelPicker];
    if (ready) ready();
}
- (void)readModels {
    if (!pending.count) { [self finishPicker]; return; }
    __weak Proximity *owner=self;
    pickerTimeout=[NSTimer scheduledTimerWithTimeInterval:retriedModels?2:3 repeats:NO block:^(NSTimer *timer){
        Proximity *current=owner;
        if (current && current->pickerTimeout==timer) [current finishPicker];
    }];
    for (CBPeripheral *peer in pending.allValues) {
        peer.delegate=self;
        [central connectPeripheral:peer options:nil];
    }
}
- (void)finishedPeer:(CBPeripheral *)peer {
    NSString *key=peer.identifier.UUIDString;
    if (pending[key]!=peer) return;
    [pending removeObjectForKey:key];
    peer.delegate=nil;
    [central cancelPeripheralConnection:peer];
    if (!pending.count) [self finishPicker];
}
- (void)centralManager:(CBCentralManager *)manager didFailToConnectPeripheral:(CBPeripheral *)peer error:(NSError *)error {
    if (manager==central) [self finishedPeer:peer];
}
- (void)centralManager:(CBCentralManager *)manager didConnectPeripheral:(CBPeripheral *)peer {
    if (manager==central && pending[peer.identifier.UUIDString]==peer) [peer discoverServices:@[[CBUUID UUIDWithString:@"180A"]]];
}
- (void)peripheral:(CBPeripheral *)peer didDiscoverServices:(NSError *)error {
    if (pending[peer.identifier.UUIDString]!=peer) return;
    if (!error) for (CBService *service in peer.services) {
        if ([service.UUID isEqual:[CBUUID UUIDWithString:@"180A"]]) {
            [peer discoverCharacteristics:@[[CBUUID UUIDWithString:@"2A24"]] forService:service];
            return;
        }
    }
    [self finishedPeer:peer];
}
- (void)peripheral:(CBPeripheral *)peer didDiscoverCharacteristicsForService:(CBService *)service error:(NSError *)error {
    if (pending[peer.identifier.UUIDString]!=peer) return;
    if (!error) for (CBCharacteristic *field in service.characteristics) {
        if ([field.UUID isEqual:[CBUUID UUIDWithString:@"2A24"]]) {
            [peer readValueForCharacteristic:field];
            return;
        }
    }
    [self finishedPeer:peer];
}
- (void)peripheral:(CBPeripheral *)peer didUpdateValueForCharacteristic:(CBCharacteristic *)field error:(NSError *)error {
    NSString *key=peer.identifier.UUIDString;
    if (pending[key]!=peer) return;
    if (!error && field.value && [field.UUID isEqual:[CBUUID UUIDWithString:@"2A24"]]) {
        NSString *model=[[NSString alloc] initWithData:field.value encoding:NSUTF8StringEncoding];
        for (NSString *prefix in @[@"Watch",@"iPhone",@"iPad",@"Mac",@"AppleTV",@"iPod"]) {
            if (![model hasPrefix:prefix]) continue;
            families[key]=[prefix isEqual:@"Watch"]?@"Apple Watch":prefix;
            if ([key isEqual:self.selection] && eligibleFamily(families[key]))
                [NSUserDefaults.standardUserDefaults setObject:families[key] forKey:walkingFamilyKey];
            break;
        }
    }
    // Apply the policy immediately even if the picker is cancelled before
    // the other model requests complete.
    if (!eligibleFamily(families[key])) {
        [self clearIneligibleSelection];
        NSMutableDictionary *eligible=[_devices mutableCopy];
        [eligible removeObjectForKey:key];
        [self publishDevices:eligible];
    }
    [self finishedPeer:peer];
}
@end
