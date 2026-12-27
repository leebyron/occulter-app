#import <Cocoa/Cocoa.h>

// The shadow and corona use the same violet and apricot tones as Icon.m.
typedef double RGB __attribute__((ext_vector_type(3)));
static RGB rgb(int n) { return (RGB){n >> 16, (n >> 8) & 255, n & 255}; }
static double sq(double t) { return t*t; }
static double uniform(void) { return random() / 2147483648.; }

static const double centerY = 766, radius = 535;
static double rimDistance(double x, double y) {
    return hypot(x-300, y-centerY) - radius;
}

static RGB eclipse(double x, double y) {
    double d = rimDistance(x,y);
    double flare = exp(-sq((x-393)/19));
    double bloom = exp(-sq((x-390)/145));
    double angle = atan2(x-300,centerY-y);
    // Vary the reach of the colored corona independently of the bright limb.
    double rays = .11*sin(91*angle) + .07*cos(227*angle) + .05*sin(413*angle)
                + .06*cos(53*angle) + .03*sin(683*angle);
    double reach = fmax(0,d)*(1+.83*rays);
    RGB sky = rgb(0x100e25) + rgb(0x503f80)*exp(-reach/135);
    sky += rgb(0x763950)*exp(-sq(reach/86));
    sky += rgb(0x80341c)*exp(-reach/57)*(1+.25*bloom);
    sky += rgb(0xffb646)*exp(-fabs(d)/2.1);
    RGB disk = rgb(0x090818) + rgb(0x221933)*exp(d/27);
    RGB color = d > 0 ? sky : disk;
    color += rgb(0xffdfa0)*exp(-fabs(d)/1.15)*(1+.35*bloom);
    color += rgb(0xffc396)*flare*exp(-fabs(d)/8)*1.7;
    double flareY = centerY - sqrt(sq(radius) - sq(393-300));
    color += rgb(0xffe6cd)*exp(-sq((x-393)/2.5)-fabs(y-flareY)/22);
    return color + 3*(uniform()-.5);
}

int main(int argc, char **argv) { @autoreleasepool {
    if (argc != 3) return 1;
    int scale = atoi(argv[1]), w = 600*scale, h = 380*scale;
    NSBitmapImageRep *img = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:w pixelsHigh:h bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
        isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    srandom(42);
    for (int j=0; j<h; j++) for (int i=0; i<w; i++) {
        RGB c = eclipse((i+.5)/scale,(j+.5)/scale);
        unsigned char *p = img.bitmapData + j*img.bytesPerRow + 4*i;
        for (int k=0; k<3; k++) p[k] = round(fmin(255,c[k]));
        p[3] = 255;
    }
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:img];
    CGContextRef ctx = NSGraphicsContext.currentContext.CGContext;
    CGContextScaleCTM(ctx,scale,scale);
    srandom(17);
    for (int i=0; i<280; i++) {
        double x=uniform()*600, y=uniform()*380, r=.3+.85*pow(uniform(),5);
        if (rimDistance(x,380-y)<4 || (x>100 && x<500 && y>285)) continue;
        CGContextSetRGBFillColor(ctx,1,.94,.88,.18+.59*uniform());
        CGContextFillEllipseInRect(ctx,CGRectMake(x-r,y-r,2*r,2*r));
    }
    NSColor *ivory = [NSColor colorWithSRGBRed:1 green:.97 blue:.9 alpha:1];
    NSString *hint = @"Drag Occulter to Applications";
    NSDictionary *style = @{NSFontAttributeName:[NSFont systemFontOfSize:19 weight:NSFontWeightMedium],
                            NSForegroundColorAttributeName:ivory};
    [hint drawAtPoint:NSMakePoint(round(300-[hint sizeWithAttributes:style].width/2),318) withAttributes:style];

    // Sweep the arrow along the curve of the eclipse.
    CGContextSetStrokeColorWithColor(ctx,ivory.CGColor);
    CGContextSetLineWidth(ctx,5);
    CGContextSetLineCap(ctx,kCGLineCapRound);
    CGContextSetLineJoin(ctx,kCGLineJoinRound);
    CGContextMoveToPoint(ctx,238,238);
    CGContextAddQuadCurveToPoint(ctx,300,263,362,238);
    CGContextMoveToPoint(ctx,350,261);
    CGContextAddLineToPoint(ctx,362,238);
    CGContextAddLineToPoint(ctx,338,227);
    CGContextStrokePath(ctx);
    [NSGraphicsContext restoreGraphicsState];
    img.size = NSMakeSize(600,380);
    return ![[img representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
        writeToFile:@(argv[2]) atomically:YES];
}}
