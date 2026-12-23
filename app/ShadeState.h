#pragma once
// Main-thread session state. Pause reasons are independent and may overlap.
// A protected session can end only via authentication or OS handoff.
typedef NS_OPTIONS(NSUInteger, PauseReason) {
    PauseLock=1, PauseSleep=2, PauseSession=4, PauseSaver=8, PauseDisplays=16
};
typedef NS_ENUM(unsigned, ShadePhase) {
    Awake, Shading, Shaded, Reconnecting, Waking, AttachmentWake,
    Authenticating, Reblanking, Revealing, PhaseCount
};
typedef NS_ENUM(unsigned, ShadeEvent) {
    StartShade, StartProtectedShade, PanelReady, PanelChanged, PanelSettled,
    WakeInput, WakeAttachment, RestoreFinished, RequestBlack, AuthAccepted,
    RevealFinished, SystemHandoff, EventCount
};
typedef struct {
    ShadePhase phase;
    PauseReason pauses;
    BOOL requiresAuth;
    BOOL temporaryAwake; // Owned by this hide until reveal, handoff or an explicit choice.
    uint64_t revision;
} ShadeState;

static const char *phaseName(ShadePhase phase) {
    static const char *names[]={"awake","shading","shaded","reconnecting","waking",
        "attachment wake","authenticating","reblanking","revealing"};
    return phase<PhaseCount?names[phase]:"unknown";
}
static BOOL advanceState(ShadeState *s, ShadeEvent event, BOOL awakeConfigured) {
    ShadePhase p=s->phase, next=p;
    switch (event) {
        case StartShade: case StartProtectedShade:
            if (p!=Awake || s->pauses) return NO;
            s->requiresAuth=event==StartProtectedShade;
            s->temporaryAwake=!awakeConfigured;
            next=Shading; break;
        case PanelReady:
            if (p!=Shading && p!=Reblanking) return NO;
            next=Shaded; break;
        case PanelChanged:
            if (p!=Shaded && p!=Shading) return NO;
            next=Reconnecting; break;
        case PanelSettled:
            if (p!=Reconnecting) return NO;
            next=Shaded; break;
        case WakeInput: case WakeAttachment:
            if (s->pauses || (p!=Shaded && p!=Shading && p!=Reconnecting)) return NO;
            if (event==WakeAttachment && (p!=Reconnecting || !s->requiresAuth)) return NO;
            next=event==WakeAttachment?AttachmentWake:Waking; break;
        case RestoreFinished:
            // Includes unexpected helper exit and failed launch.
            if (p==Awake || p==Revealing || p==Authenticating) return NO;
            next=s->requiresAuth?Authenticating:Awake; break;
        case RequestBlack: case AuthAccepted:
            if (p!=Authenticating || !s->requiresAuth || s->pauses) return NO;
            next=event==RequestBlack?Reblanking:Revealing; break;
        case RevealFinished:
            if (p!=Revealing) return NO;
            next=Awake; s->requiresAuth=NO; break;
        case SystemHandoff:
            next=Awake; s->requiresAuth=NO; break;
        default: return NO;
    }
    if (next==Awake) s->temporaryAwake=NO;
    s->phase=next;
    s->revision++;
    return YES;
}
static BOOL setPauseReason(ShadeState *s,PauseReason reason,BOOL active) {
    BOOL paused=s->pauses!=0;
    if (active) s->pauses|=reason;
    else s->pauses&=~reason;
    return paused!=(s->pauses!=0);
}
