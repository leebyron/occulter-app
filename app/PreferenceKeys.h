#pragma once
#import <Foundation/Foundation.h>

// Persisted names must remain compatible with existing installations.
static NSString *const authenticateOnRestoreKey=@"AuthenticateOnRestore";
static NSString *const blockInputWhileHiddenKey=@"BlockInputWhileHidden";
static NSString *const toggleShortcutKey=@"ToggleShortcut";
static NSString *const settingsShownVersionsKey=@"SettingsShownVersions";
static NSString *const loginDefaultAppliedKey=@"LoginDefaultApplied";

static NSString *const stayAwakeOnLaunchKey=@"StayAwakeOnLaunch";
static NSString *const awakeSessionKey=@"AwakeSession";
static NSString *const awakeUntilMinuteKey=@"AwakeUntilMinute";
static NSString *const lastAwakeMinutesKey=@"LastAwakeMinutes";
static NSString *const idleMinutesKey=@"IdleMinutes";
static NSString *const lastIdleMinutesKey=@"LastIdleMinutes";
static NSString *const walkingFamilyKey=@"WalkingDeviceFamily";
static NSString *const walkingSetupKey=@"WalkingAwayConfigured";
static NSString *const walkAwayDeviceKey=@"WalkAwayDevice";
static NSString *const authenticateWhenAwayKey=@"AuthenticateWhenAway";
