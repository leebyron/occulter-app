#pragma once
#import <Cocoa/Cocoa.h>

static inline double maskEase(double x) {
    x=fmin(1,fmax(0,x));
    return x*x*(3-2*x);
}

// Trace the two edges of a curved lid and the round cap at either end.
// Keep the same point order as the open aperture throughout the blink.
static CGPoint lidPoint(double t) {
    double q=fabs(t-M_PI), dir=t<M_PI?1:-1;
    double z=fmin(1,fmax(-1,(q-M_PI/2)/(M_PI/4)));
    double normal=M_PI/2+atan(1.1*z);
    double angle=normal+(dir<0?M_PI:0);
    if (q<M_PI/4) angle=normal+M_PI/2-dir*2*q;
    if (q>3*M_PI/4) angle=normal-M_PI/2+dir*2*(M_PI-q);
    return CGPointMake(2.15*z+.825*cos(angle),-.62+1.18*z*z+.825*sin(angle));
}

static const CGFloat maskEyeOffset=4.0;

static inline CGFloat lidSlope(CGFloat a,int side) {
    double onset=fmin(1,fmax(0,(1-a)/.25));
    return -side*(.68/3.45)*onset*(2-onset)*maskEase(a/.34);
}

static void cutMaskEye(CGContextRef c,CGFloat a,int side) {
    // Lower the cut line across the superellipse, then continuously
    // interpolate both boundaries to the closed arc as the eye narrows.
    double u=(fmax(.34,a)-.36)/.64;
    double top=.33+u*3.65, bottom=-3.7-.35*u;
    double bend=1.57*fmax(0,1-u);
    // Keep the same superellipse behind the moving lid at every pose.
    const double power=2.0/2.65;
    // The lowest held countdown pose is above .34. Only the fast blink reaches this blend.
    double open=maskEase(a/.34);
    double lift=-.34*(1-fmin(1,fmax(0,a)));
    double stretch=1+.83*fmax(0,a-1);
    CGContextSaveGState(c);
    CGContextTranslateCTM(c,side*maskEyeOffset,lift);
    double slope=lidSlope(a,side);
    // Keep the inner corner in place as the outer edge gets sleepier.
    double outerDrop=.32*maskEase((1-a)/.40);
    for (int i=0;i<160;i++) {
        double t=i*M_PI/80;
        double x=2.55*copysign(pow(fabs(cos(t)),power),cos(t));
        double y=bottom+3.975*(1+copysign(pow(fabs(sin(t)),power),sin(t)));
        double lid=top+bend*(1.425*x*x/9-.425)+slope*x;
        lid-=outerDrop*maskEase((side*x+2.55)/5.10);
        y=fmin(y,lid)*stretch;
        if (open<1) {
            CGPoint closed=lidPoint(t);
            x=closed.x+open*(x-closed.x);
            y=closed.y+open*(y-closed.y);
        }
        if (i) CGContextAddLineToPoint(c,x,y);
        else CGContextMoveToPoint(c,x,y);
    }
    CGContextFillPath(c);
    CGContextRestoreGState(c);
}

static inline CGFloat maskHeight(CGFloat level) {
    // Hold the full silhouette for the first part of the countdown.
    if (level>=1 || level<=0) return 9+4.5*level;
    return 9+4.5*(1-pow(fmax(0,1-level/.88),1.48));
}

static inline CGRect maskGlint(CGFloat level,int side) {
    // A constant-radius bite out of the left edge rises behind the lid.
    const CGFloat radius=1.44;
    CGFloat y=1.77+1.65*maskEase((1-level)/.50);
    return CGRectMake(side*maskEyeOffset-2.40-radius,y-radius,2*radius,2*radius);
}

static inline void drawMask(CGContextRef c,CGFloat left,CGFloat right,CGFloat tilt) {
    CGFloat h=maskHeight(fmax(left,right));
    CGContextBeginTransparencyLayer(c,NULL);
    CGPathRef pill=CGPathCreateWithRoundedRect(CGRectMake(-10,-h/2,20,h),h/2,h/2,NULL);
    CGContextAddPath(c,pill);
    CGContextFillPath(c);
    CGContextAddPath(c,pill);
    CGContextClip(c);
    CGPathRelease(pill);
    CGContextSetBlendMode(c,kCGBlendModeDestinationOut);
    CGContextRotateCTM(c,tilt);
    cutMaskEye(c,left,-1);
    cutMaskEye(c,right,1);
    CGContextSetBlendMode(c,kCGBlendModeNormal);
    CGContextFillEllipseInRect(c,maskGlint(left,-1));
    CGContextFillEllipseInRect(c,maskGlint(right,1));
    CGContextEndTransparencyLayer(c);
}

// Enlarge the glint by 25%, moving its inner edge slightly outward.
static inline CGRect standaloneGlint(CGFloat level,int side) {
    CGRect original=maskGlint(level,side);
    CGFloat radius=CGRectGetWidth(original)*.625;
    CGFloat innerEdge=CGRectGetMaxX(original)-.18;
    return CGRectMake(innerEdge-2*radius,CGRectGetMidY(original)-radius,2*radius,2*radius);
}

static inline void drawStandaloneEyes(CGContextRef c,CGFloat left,CGFloat right,CGFloat tilt) {
    CGContextBeginTransparencyLayer(c,NULL);
    CGContextRotateCTM(c,tilt);
    CGContextScaleCTM(c,1.4,1.4);
    cutMaskEye(c,left,-1);
    cutMaskEye(c,right,1);
    CGContextSetBlendMode(c,kCGBlendModeDestinationOut);
    CGContextFillEllipseInRect(c,standaloneGlint(left,-1));
    CGContextFillEllipseInRect(c,standaloneGlint(right,1));
    CGContextEndTransparencyLayer(c);
}
