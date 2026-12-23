#import "../AlertEyes.h"
// Coordinates are relative to the center of a 1024 px icon.
typedef double RGB __attribute__((ext_vector_type(3)));
static RGB rgb(int n){return (RGB){n>>16,(n>>8)&255,n&255};}
static double sat(double v){return fmin(1,fmax(0,v));}
static RGB mix(RGB a,RGB b,double t){return a+(b-a)*sat(t);}
static double sq(double x){return x*x;}
static double tile(double x,double y){
    double u=fabs(x)-136,v=fabs(y)-136;
    return pow(pow(fmax(0,u),2.55)+pow(fmax(0,v),2.55),1/2.55)+fmin(0,fmax(u,v))-276;
}
static RGB shade(double x,double y,int variant){
    double r=hypot(x,y),d=r-306;
    double angle=atan2(y,x)-1.03;
    double sun=.5+.5*cos(angle),flare=pow(sun,13);
    double rays=.035*sin(34*angle)+.025*sin(53*angle)+.02*sin(87*angle);
    RGB sky=mix(rgb(0x110e26),rgb(0x463372),.48+y/810);
    RGB hot=rgb(0xff7941),light=rgb(0xffedab);
    if(variant==1){hot=rgb(0x9d78ff);light=rgb(0xb4faff);sky*=.72;}
    if(variant==2){sky=mix(rgb(0xe23f38),rgb(0xffbb46),.53+y/800); hot=rgb(0xffb24d);}
    double edge=5+10*sun+22*flare;
    double h=fmax(0,d-edge);
    RGB disk=mix(rgb(0x090917),rgb(0x302440),.43+y/630-x/1400);
    disk+=rgb(0x6a443a)*flare*exp(-fabs(d)/39);
    RGB color=sky+hot*(.31+.48*sun+.46*flare)*exp(-h/(45+53*sun)*(1+rays));
    color=mix(color,hot,.83*exp(-h/19));
    color=mix(color,light,(.32+.7*sun)*exp(-h/7));
    color=mix(color,rgb(0xfffefa),flare*exp(-h/40));
    color=mix(color,disk,sat(.5-d));
    color+=light*(.065+.76*pow(sun,95))*exp(-fabs(d)/7);
    double border=tile(x,y);
    color=mix(color,rgb(0xffffff),(.16+.13*y/412)*exp(-sq((border+3)/3)));
    color*=1-.22*exp(-sq((border+4)/7))*sat(-y/380);
    return color;
}
static NSBitmapImageRep *render(int size,int variant){
    NSBitmapImageRep *img=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:size pixelsHigh:size bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    double scale=size/1024.;
    int samples=size>=512?2:1024/size;
    for(int j=0;j<size;j++)for(int i=0;i<size;i++){
        RGB sum=0; double alpha=0;
        for(int b=0;b<samples;b++)for(int a=0;a<samples;a++){
            double x=(i+(a+.5)/samples)/scale-512,y=512-(j+(b+.5)/samples)/scale;
            double dist=tile(x,y);
            if(dist>0){alpha+=.24*exp(-sq(fmax(0,tile(x,y+14))/21));continue;}
            RGB c=shade(x,y,variant);
            for(int k=0;k<3;k++) sum[k]+=fmin(255,c[k]);
            alpha++;
        }
        unsigned char *out=img.bitmapData+j*img.bytesPerRow+4*i;
        for(int k=0;k<3;k++)out[k]=round(sum[k]/(samples*samples));
        out[3]=round(255*alpha/(samples*samples));
    }
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:img];
    CGContextRef c=NSGraphicsContext.currentContext.CGContext;
    CGContextTranslateCTM(c,size/2.,size/2.);
    double eyeScale=size<=32?21:19;
    CGContextScaleCTM(c,scale*eyeScale,scale*eyeScale);
    [[NSColor colorWithSRGBRed:1 green:.985 blue:.96 alpha:1] set];
    drawRoundedEye(c,-1,1);drawRoundedEye(c,1,1);
    [NSGraphicsContext restoreGraphicsState];
    return img;
}
int main(int argc,char **argv){@autoreleasepool{
    if(argc!=4)return 1;
    NSBitmapImageRep *image=render(atoi(argv[1]),atoi(argv[2]));
    return ![[image representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@(argv[3]) atomically:YES];
}}
