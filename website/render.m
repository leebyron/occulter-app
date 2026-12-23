// Regenerate from website/ with clang -O2 -fobjc-arc -framework Cocoa render.m -o ../build/render && ../build/render
#define main iconMain
#import "../app/Artwork/Icon.m"
#undef main

static NSBitmapImageRep *bitmap(int w,int h) {
    return [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
}
static void save(NSBitmapImageRep *img,NSString *path) {
    if(![[img representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES]) exit(1);
}
// Sample the same transitions as the status item and authentication cover.
// Each row has 24 steps plus its final resting pose, drawn at Retina scale.
static void menuEyes(void) {
    const int w=44,h=36,steps=24;
    NSBitmapImageRep *img=bitmap(w*(steps+1),h*4);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:img];
    CGContextRef c=NSGraphicsContext.currentContext.CGContext;
    CGContextClearRect(c,CGRectMake(0,0,img.pixelsWide,img.pixelsHigh));
    [NSColor.whiteColor set];
    for(int i=0;i<=steps;i++) {
        double t=(double)i/steps, open=openEyesProgress(t*manualOpenDuration);
        double close=t*(manualCloseDuration+manualLag);
        EyePair poses[]={
            {open,open},
            {manualClosingLevel(1,close),manualClosingLevel(1,close-manualLag)},
            moveEyes((EyePair){0,0},curtainPose(),t*wakeDuration,NO),
            moveEyes(curtainPose(),(EyePair){1,1},t*wakeDuration,NO)
        };
        for(int row=0;row<4;row++){
            CGContextSaveGState(c);
            CGContextTranslateCTM(c,w*(i+.5),h*(3.5-row));
            CGContextScaleCTM(c,2,2);
            drawRoundedEye(c,-1,poses[row].left);
            drawRoundedEye(c,1,poses[row].right);
            CGContextRestoreGState(c);
        }
    }
    [NSGraphicsContext restoreGraphicsState];
    save(img,@"public/menu-eyes.png");
}
// Render the standard cursor with its transparent margins and native shadow.
// Report the logical dimensions and hot spot for the demo.
static void menuPointer(void) {
    [NSApplication sharedApplication];
    NSCursor *cursor=NSCursor.arrowCursor;
    NSImage *arrow=cursor.image;
    NSBitmapImageRep *img=bitmap(arrow.size.width*4,arrow.size.height*4);
    img.size=arrow.size;
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:img];
    [arrow drawAtPoint:NSZeroPoint fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1];
    [NSGraphicsContext restoreGraphicsState];
    save(img,@"public/arrow.png");
    NSLog(@"Arrow %@, hotspot %@. Check index.html and demo.js.",NSStringFromSize(arrow.size),NSStringFromPoint(cursor.hotSpot));
}
int main(void){@autoreleasepool{
    menuPointer();
    menuEyes();
    // Keep the eclipse and remove the app icon's tile. Render only the
    // halo here so the disk and the eyes can move independently on the web.
    int n=896;
    NSBitmapImageRep *halo=bitmap(n,n);
    for(int j=0;j<n;j++)for(int i=0;i<n;i++){
        double x=(i+.5-n/2.)*2, y=(n/2.-j-.5)*2;
        double t=atan2(y,x)-1.03,d=fmax(0,hypot(x,y)-306);
        double sun=.5+.5*cos(t),flare=pow(sun,16);
        double rays=1+.06*sin(39*t)+.04*sin(71*t)+.025*cos(137*t);
        double light=exp(-d*rays/(60+58*sun));
        RGB color=rgb(0xb765ff)*(.32*light)+rgb(0xff6c32)*((.32+.5*sun)*light+exp(-d/25));
        color+=rgb(0xffdc91)*(.5+.7*sun)*exp(-d/9)+rgb(0xffffff)*flare*(exp(-d/52)+.9*exp(-d/14));
        unsigned char *out=halo.bitmapData+j*halo.bytesPerRow+4*i;
        for(int k=0;k<3;k++) out[k]=round(fmin(255,color[k])*sat((590-d)/180));
        out[3]=MAX(out[0],MAX(out[1],out[2]));
    }
    save(halo,@"public/corona.png");
    // 6x6 poses, level 0 through 1.25, from the actual menu bar renderer.
    const int w=240,h=180;
    NSBitmapImageRep *eyes=bitmap(w*6,h*6);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:eyes];
    CGContextRef c=NSGraphicsContext.currentContext.CGContext;
    CGContextClearRect(c,CGRectMake(0,0,6*w,6*h));
    CGContextSetRGBFillColor(c,1,.977,.925,1);
    CGContextSetRGBStrokeColor(c,1,.977,.925,1);
    for(int i=0;i<36;i++){
        CGContextSaveGState(c);
        CGContextTranslateCTM(c,w*(i%6+.5),h*(5-i/6+.5));
        CGContextScaleCTM(c,11,11);
        for(int side=-1;side<=1;side+=2)drawRoundedEye(c,side,i/28.);
        CGContextRestoreGState(c);
    }
    [NSGraphicsContext restoreGraphicsState];
    save(eyes,@"public/eyes.png");
}}
