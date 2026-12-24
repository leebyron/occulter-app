#import <Cocoa/Cocoa.h>
#import "Mask.h"

// One quarter-second per step, with the same fully open pose at and above 1:00.
enum { EyeSteps = 240, CloseSteps = 4 };
static int alertPose(double awakeRemaining,double idleRemaining) {
    double seconds=fmin(awakeRemaining,idleRemaining);
    return seconds>=60?EyeSteps:seconds<=CloseSteps/4.?0:(int)ceil(seconds*4);
}

static CGFloat poseLevel(int pose) {
    // Leave the final blink to the spring, with the pupils still visible.
    return pose<=0?0:.33+.67*pose/EyeSteps;
}

static const double wakeDuration=.38, manualOpenDuration=.33;
static const double manualCloseDuration=.19, manualLag=.010;
static inline CGFloat openingCurve(double elapsed,double duration,CGFloat spring) {
    double u=fmin(1,fmax(0,elapsed/duration))-1;
    double progress=1+(1+spring)*u*u*u+spring*u*u;
    // Small counter-motion on the way down from the first peak.
    double phase=fmin(1,fmax(0,(u+.43)/.40));
    return progress-.095*pow(sin(M_PI*phase),2);
}
static inline CGFloat openEyesProgress(double elapsed) {
    return openingCurve(elapsed,manualOpenDuration,2.0);
}
static inline CGFloat wakeEyesProgress(double elapsed) {
    return openingCurve(elapsed,wakeDuration,2.67);
}

static const double closeDuration=CloseSteps/4.-1./3;

// Rock gently in both directions, easing in and damping each swing.
static inline CGFloat countdownTilt(double elapsed) {
    if (elapsed<=0 || elapsed>=closeDuration) return 0;
    double t=elapsed/closeDuration;
    double envelope=4*t*(1-t)*(1-t)*(1+.85*t*t);
    return -(6*M_PI/180)*envelope*sin(3*M_PI*t);
}
static inline CGFloat lidClosingLevel(CGFloat from,double elapsed,double duration) {
    // Ease into the resting arc without bending the closed lids farther.
    if (elapsed<=0) return from;
    if (elapsed>=duration) return 0;
    return from*(.5+.5*cos(M_PI*elapsed/duration));
}
static inline CGFloat manualClosingLevel(CGFloat from,double elapsed) {
    return lidClosingLevel(from,elapsed,manualCloseDuration);
}
static CGFloat closingLevel(CGFloat from,double elapsed) {
    // Stretch the lid flex and wobble together, leaving the last third at rest.
    if (elapsed<=0) return from;
    double t=elapsed/closeDuration;
    if (t<.32) return from*(.5+.5*cos(M_PI*t/.32));
    if (t>=1) return 0;
    CGFloat phase=(t-.32)/.68;
    return -.30*sin(phase*2*M_PI)*pow(1-phase,1.45);
}

static inline CGFloat previewLevel(double remaining) {
    if (remaining>CloseSteps/4.) return poseLevel(alertPose(remaining,INFINITY));
    return closingLevel(poseLevel(CloseSteps+1),CloseSteps/4.-remaining);
}

static void drawAlertEye(CGContextRef c,CGFloat level,int side) {
    // Ease the lids down early and relax the outer corners before the blink.
    CGFloat sleepy=0;
    CGFloat last=poseLevel(CloseSteps+1);
    if (level>0 && level<1) {
        CGFloat progress=(1-level)/(1-last);
        CGFloat onset=fmin(1,progress/.38);
        CGFloat release=fmin(1,level/last);
        sleepy=onset*(2-onset)*release*(2-release);
        if (level>last) level=last+(1-last)*pow(1-progress,1.65);
    }
    CGContextSaveGState(c);
    CGContextSetLineCap(c,kCGLineCapRound);
    // Shrink the whole oval first, then lower a parallel curved mask.
    CGFloat shrink=fmin(1,fmax(0,(1-level)/.20));
    CGFloat rx=1.15*(2.38-.16*shrink), ry=1.09*(3.78-.80*shrink);
    CGFloat bottom=-1.7-ry+2.65*fmax(0,.8-level);
    CGFloat gap=1.32;
    CGFloat span=3.35+.30*level, rise=4.15*level-2;
    CGFloat edge=1+2.4*level, weight=.75*(2-.35*level);
    // Lower the brow half a point at full alert, easing out as it droops.
    CGFloat t=fmin(1,fmax(0,(level-.60)/.40));
    edge-=.5*t*t*(3-2*t);
    CGFloat bend=.78*sleepy;
    rise-=bend;
    edge+=.45*bend;
    CGFloat x=5*side, slant=side*.68*sleepy;
    for(int cut=0;cut<2;cut++) {
        if (cut && level<=.075) break;
        CGContextSaveGState(c);
        CGFloat y=edge-(cut?weight/2+gap:0);
        CGContextMoveToPoint(c,x-span,y+slant);
        CGContextAddCurveToPoint(c,x-span/2,y+rise/.75+slant/2,x+span/2,y+rise/.75-slant/2,x+span,y-slant);
        if (!cut) {
            CGContextSetLineWidth(c,weight);
            CGContextStrokePath(c);
        } else {
            // A second arc follows the lid, preserving the gap.
            CGContextAddLineToPoint(c,x+span,-9);
            CGContextAddLineToPoint(c,x-span,-9);
            CGContextClosePath(c);
            CGContextClip(c);
            CGContextFillEllipseInRect(c,CGRectMake(x-side*.25-rx,bottom,2*rx,2*ry));
        }
        CGContextRestoreGState(c);
    }
    CGContextRestoreGState(c);
}

static inline void drawEyePair(CGContextRef c,CGFloat left,CGFloat right) {
    drawAlertEye(c,left,-1);
    drawAlertEye(c,right,1);
}
static inline void drawAlertEyes(CGContextRef c,CGFloat level) {
    drawEyePair(c,level,level);
}

// The curtain uses the same eye geometry as the status item.
typedef struct { CGFloat left,right; } EyePair;
static inline EyePair authPose(CGFloat peek, BOOL mirror) {
    return mirror?(EyePair){peek,0}:(EyePair){0,peek};
}
static inline EyePair moveEyes(EyePair from,EyePair to,double elapsed,BOOL closing) {
    if (closing) return (EyePair){lidClosingLevel(from.left,elapsed,.22),lidClosingLevel(from.right,elapsed,.22)};
    if (elapsed>=wakeDuration) return to;
    CGFloat p=wakeEyesProgress(elapsed);
    // Ease into the one-eye authentication peek with a gentler rebound.
    if (to.left!=to.right) {
        CGFloat u=fmin(1,fmax(0,elapsed/wakeDuration));
        CGFloat ease=1-(1-u)*(1-u)*(1-u);
        p=ease+.4*(p-ease);
    }
    // After both lids reach full height, give both eyes the same overshoot
    // regardless of how far each eye traveled from its starting pose.
    if (p>=1 && to.left==1 && to.right==1) return (EyePair){p,p};
    return (EyePair){from.left+(to.left-from.left)*p,from.right+(to.right-from.right)*p};
}
static inline EyePair curtainPose(void) { return authPose(.62,YES); }
// A single quadratic lid spans the eye at every pose. Coordinates run
// from the inner corner to the outer tip, mirrored for the other eye.
typedef struct {
    double inner,outer,center,curve,slope,width,open;
} LidGeometry;

// Hold the sharp inner edge through most of the countdown. Reveal the
// rounded end over roughly the last 18 to 4 seconds, before the blink.
static inline double innerTipReveal(double a) {
    return maskEase((.53-a)/.16);
}

static LidGeometry roundedLid(double a) {
    double open=maskEase(a/.275);
    double u=(fmax(.34,a)-.36)/.64;
    double travel=.98*maskEase((.60-a)/.325);
    double droop=fmax(0,1-a);
    double lift=1.18*fmin(1,droop/.66)+.44*travel;
    double stretch=1+.83*fmax(0,a-1);
    double peak=fmin(.33+3.65*u-.425*1.57*fmax(0,1-u)-travel,4.25-.35*u);
    double last=poseLevel(CloseSteps+1);
    double progress=fmax(0,(1-a)/(1-last));
    double onset=fmin(1,progress/.38);
    double sleepy=onset*(2-onset);
    double alertTilt=.85*maskEase(1-onset);
    double level=last+(1-last)*pow(fmax(0,1-progress),1.65);
    // Move the visible tip outward as the lid lowers. Once the blink
    // starts, keep its edge fixed as the round cap thickens.
    double span=(3.95+.28*maskEase(progress))/1.4;
    double width=1.65+open*(1.76/1.4-1.65);
    double outer=span+.5*(1.76/1.4-width);
    double curve=(2+.78*sleepy-4.15*level)*stretch/(1.4*span*span);
    // Center the resting arc between its new endpoints.
    double halfSpan=(outer+2.15)/2, mid=(outer-2.15)/2;
    double restCurve=1.18/(halfSpan*halfSpan);
    double restCenter=-.96+restCurve*mid*mid;
    double center=lift-.34*droop+(peak-1.76/2.8)*stretch;
    return (LidGeometry){
        .inner=-2.15+open*(2.15-1.95+1.32*maskEase((a-.66)/.34)+.28-.39*innerTipReveal(a)),
        .outer=outer,
        .center=restCenter+open*(center-restCenter),
        .curve=restCurve+open*(curve-restCurve),
        .slope=open*(alertTilt-1.03*sleepy)/(1.4*span)-(1-open)*2*restCurve*mid,
        .width=width,
        .open=open
    };
}

static inline double lidY(LidGeometry lid,double x) {
    return lid.center+x*(lid.slope+x*lid.curve);
}

// Evaluate the outer edge of the round stroke at a given horizontal
// coordinate. Its normal offset also shifts x when the lid is tilted.
static double lidTop(LidGeometry lid,double x) {
    double r=.5*lid.width,t=x;
    for (int i=0;i<4;i++) {
        double m=lid.slope+2*lid.curve*t, h=hypot(1,m);
        t-=(t-r*m/h-x)/(1-2*r*lid.curve/(h*h*h));
    }
    return lidY(lid,t)+r/hypot(1,lid.slope+2*lid.curve*t);
}

// Match the value, tangent and curvature of both outlines at the ends
// of the blend. A zero width restores the sharp intersection.
static double innerContour(double y,double edge,double width) {
    double d=fabs(y-edge);
    if (d>=width) return fmin(y,edge);
    double t=1-d/width;
    return fmin(y,edge)-width*t*t*t/6;
}

static void drawRoundedEye(CGContextRef c,int side,double a) {
    LidGeometry lid=roundedLid(a);
    CGContextSaveGState(c);
    CGContextTranslateCTM(c,side*(1.4*maskEyeOffset-.25),0);
    CGContextScaleCTM(c,side*1.4,1.4);
    // The body ends at the stroke's centerline. Collapse its depth
    // underneath the stroke as the lids meet, with no replacement arc.
    if (lid.open>0) {
        double u=(fmax(.34,a)-.36)/.64;
        double droop=fmax(0,1-a);
        double lift=-.34*droop+1.18*fmin(1,droop/.66)+.44*.98*maskEase((.60-a)/.325);
        double stretch=1+.83*fmax(0,a-1);
        double bottom=lift+(-3.7-.35*u)*stretch;
        double radius=1.95+.60*lid.open;
        double reveal=innerTipReveal(a);
        double smooth=maskEase((a-.72)/.19);
        for (int i=0;i<160;i++) {
            double t=i*M_PI/80;
            double x=radius*copysign(pow(fabs(cos(t)),2/2.65),cos(t));
            double y=bottom+3.975*stretch*(1+copysign(pow(fabs(sin(t)),2/2.65),sin(t)));
            double edge=lidY(lid,fmax(lid.inner,x));
            if (x<0 && reveal<1) {
                // The original cubic uses q = 1.125z - .125z³.
                double q=x/lid.outer,z=q;
                for(int k=0;k<4;k++) z=(q+.125*z*z*z)/1.125;
                double sharp=lid.center+.5*lid.width*stretch+lid.slope*x
                             +lid.curve*lid.outer*lid.outer*z*z;
                double tangent=lid.slope+2*lid.curve*x;
                double cap=lidY(lid,x)+.5*lid.width*hypot(1,tangent);
                sharp+=(cap-sharp)*maskEase((x+1.30)/1.30);
                sharp+=maskEase(lid.curve/.04)*fmax(0,cap-sharp);
                // Round the intersection progressively as the stroke emerges.
                double r=1.22*reveal;
                double inset=fmax(0,r-(x+radius));
                sharp-=r-sqrt(fmax(0,r*r-inset*inset));
                edge+=(sharp-edge)*(1-maskEase((reveal-.6)/.4));
            }
            if (x<0 && smooth>0) {
                edge+=smooth*(lidTop(lid,x)-edge);
                // Keep the blend outside the visible round cap.
                if (i<80) y+=1.25*smooth*maskEase((x+2.55)/1.65);
                y=innerContour(y,edge,1.15*smooth);
            } else y=edge+lid.open*fmin(0,y-edge);
            if (i) CGContextAddLineToPoint(c,x,y);
            else CGContextMoveToPoint(c,x,y);
        }
        CGContextFillPath(c);
    }
    double x0=lid.inner,x1=lid.outer;
    double control=lid.center+.5*lid.slope*(x0+x1)+lid.curve*x0*x1;
    CGContextSetLineCap(c,kCGLineCapRound);
    CGContextSetLineWidth(c,lid.width);
    CGContextMoveToPoint(c,x0,lidY(lid,x0));
    CGContextAddQuadCurveToPoint(c,.5*(x0+x1),control,x1,lidY(lid,x1));
    CGContextStrokePath(c);
    CGContextRestoreGState(c);
}

static inline NSImage *eyeImage(EyePair pair,CGFloat tilt,BOOL white) {
    NSImage *image=[NSImage imageWithSize:NSMakeSize(22,18) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        CGContextRef c=NSGraphicsContext.currentContext.CGContext;
        CGContextSaveGState(c);
        CGContextTranslateCTM(c,11,9);
        [(white?NSColor.whiteColor:NSColor.blackColor) set];
        CGContextRotateCTM(c,tilt);
        drawRoundedEye(c,-1,pair.left);
        drawRoundedEye(c,1,pair.right);
        CGContextRestoreGState(c);
        return YES;
    }];
    image.template=!white;
    return image;
}
