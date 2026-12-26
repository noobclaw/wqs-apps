// Run in _gen after render_pbr.
// clang++ -std=c++17 -O2 -framework AppKit -framework CoreText -framework CoreGraphics render_ui.mm -o render_ui
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <algorithm>
#include <cmath>
using namespace std;
using Color = unsigned;
static CGContextRef g;
static CGColorSpaceRef space;
static bool night;
static constexpr Color white=0xFFFFFF,ink=0x171A1F,brass=0x9A6B10,slate=0x5E6570,canvas=0xF8F7F4;
static Color bg,surface,subtle,primary,secondary,border,accent,smallGold,good,warn,red,buttonInk;
static void theme(bool dark){
    night=dark;
    bg=dark?0x121417:canvas; surface=dark?0x1B1F25:white; subtle=dark?0x242A32:0xEFECE5;
    primary=dark?0xF3F4F6:ink; secondary=dark?0x9CA3AF:slate; border=dark?0x2E3540:0xDFDCD4;
    accent=dark?0xE3AF3C:brass; smallGold=dark?accent:0x875C0A;good=dark?0x34D399:0x1D6F42;
    warn=dark?0xFBBF24:0xB45309;red=dark?0xF87171:0xB91C1C;buttonInk=dark?0x121417:white;
}
static double channel(Color c,int s){return ((c>>s)&255)/255.;}
static CGColorRef color(Color c,double a=1){
    CGFloat rgba[]={channel(c,16),channel(c,8),channel(c,0),a};
    return CGColorCreate(space,rgba);
}
static void paint(Color c,double a=1){
    auto col=color(c,a);CGContextSetFillColorWithColor(g,col);CGContextSetStrokeColorWithColor(g,col);CGColorRelease(col);
}
static void push(){CGContextSaveGState(g);}
static void pop(){CGContextRestoreGState(g);}
static void castShadow(double y,double blur,double alpha){
    auto c=color(0x16181E,alpha);
    CGContextSetShadowWithColor(g,CGSizeMake(0,-y),blur,c);CGColorRelease(c);
}
static void rect(double x,double y,double w,double h,double r,Color c,double a=1,double pen=0){
    auto path=CGPathCreateWithRoundedRect(CGRectMake(x,y,w,h),r,r,nullptr);
    paint(c,a);CGContextAddPath(g,path);CGPathRelease(path);
    if(pen){CGContextSetLineWidth(g,pen);CGContextStrokePath(g);}else CGContextFillPath(g);
}
static void line(double x,double y,double u,double v,Color c,double width=.5,double alpha=1){
    paint(c,alpha);CGContextSetLineWidth(g,width);
    CGContextMoveToPoint(g,x,y);CGContextAddLineToPoint(g,u,v);CGContextStrokePath(g);
}
static void disk(double x,double y,double r,Color c,double a=1){
    paint(c,a);CGContextFillEllipseInRect(g,CGRectMake(x-r,y-r,r*2,r*2));
}
static void blend(CGRect frame,Color c1,Color c2,bool diagonal=false){
    push();CGContextClipToRect(g,frame);
    CGFloat c[]={channel(c1,16),channel(c1,8),channel(c1,0),1,channel(c2,16),channel(c2,8),channel(c2,0),1};
    auto grad=CGGradientCreateWithColorComponents(space,c,nullptr,2);
    CGContextDrawLinearGradient(g,grad,frame.origin,CGPointMake(diagonal?CGRectGetMaxX(frame):frame.origin.x,CGRectGetMaxY(frame)),0);
    CGGradientRelease(grad);pop();
}
static void start(int w,int h,double scale=1){
    g=CGBitmapContextCreate(nullptr,w,h,8,4*w,space,kCGImageAlphaNoneSkipLast|kCGBitmapByteOrder32Big);
    CGContextTranslateCTM(g,0,h);CGContextScaleCTM(g,scale,-scale);
    CGContextSetInterpolationQuality(g,kCGInterpolationHigh);
    rect(0,0,w/scale,h/scale,0,bg);
}
static NSURL *url(NSString *name){return [NSURL fileURLWithPath:[@"../" stringByAppendingString:name]];}
static void finish(NSString *name){
    auto im=CGBitmapContextCreateImage(g);
    auto out=CGImageDestinationCreateWithURL((__bridge CFURLRef)url(name),CFSTR("public.png"),1,nullptr);
    CGImageDestinationAddImage(out,im,nullptr);
    if(!CGImageDestinationFinalize(out))abort();
    CFRelease(out);CGImageRelease(im);CGContextRelease(g);
}
static CGImageRef load(NSString *name){
    auto src=CGImageSourceCreateWithURL((__bridge CFURLRef)url(name),nullptr);
    if(!src)abort();
    auto img=CGImageSourceCreateImageAtIndex(src,0,nullptr);CFRelease(src);return img;
}
static void image(CGImageRef im,double x,double y,double w,double h){
    push();CGContextTranslateCTM(g,x,y+h);CGContextScaleCTM(g,1,-1);
    CGContextDrawImage(g,CGRectMake(0,0,w,h),im);pop();
}
// Continuous-curvature superellipse for the home screen presentation only.
static void icon(NSString *name,double x,double y,double w){
    auto im=load(name);push();
    CGContextBeginPath(g);
    for(int i=0;i<=512;i++){
        double a=2*M_PI*i/512.;
        auto shape=[](double t){return copysign(pow(abs(t),.405),t);};
        double u=x+w*.5*(1+shape(cos(a))),v=y+w*.5*(1+shape(sin(a)));
        if(i)CGContextAddLineToPoint(g,u,v);else CGContextMoveToPoint(g,u,v);
    }
    CGContextClosePath(g);
    auto mask=CGContextCopyPath(g);
    castShadow(3,10,.145);paint(ink);CGContextFillPath(g);pop();
    push();CGContextAddPath(g,mask);CGContextClip(g);image(im,x,y,w,w);pop();
    CGPathRelease(mask);CGImageRelease(im);
}
enum Face {Body,Medium,Bold,Display,Digit,Mono,Serif,SerifBold};
enum Align {Left,Center,Right};
static void label(NSString *s,double x,double cy,double size,Color c,Face f=Body,Align align=Left,double limit=1000,double tracking=0){
    NSFont *font;
    switch(f){
        case Display:font=[NSFont fontWithName:@"BricolageGrotesque-SemiBold" size:size];break;
        case Digit:font=[NSFont monospacedDigitSystemFontOfSize:size weight:NSFontWeightMedium];break;
        case Mono:font=[NSFont monospacedSystemFontOfSize:size weight:NSFontWeightSemibold];break;
        case Serif:case SerifBold:font=[NSFont fontWithName:f==Serif?@"TimesNewRomanPSMT":@"TimesNewRomanPS-BoldMT" size:size];break;
        default:font=[NSFont systemFontOfSize:size weight:f==Bold?NSFontWeightSemibold:f==Medium?NSFontWeightMedium:NSFontWeightRegular];
    }
    if(!font)abort();
    auto col=color(c);
    NSDictionary *attr=@{NSFontAttributeName:font,NSKernAttributeName:@(tracking),(__bridge NSString*)kCTForegroundColorAttributeName:(__bridge id)col};
    NSAttributedString *str=[[NSAttributedString alloc] initWithString:s attributes:attr];
    auto run=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)str);
    CGFloat ascent,descent;
    double width=CTLineGetTypographicBounds(run,&ascent,&descent,nullptr);
    if(width>limit+.1){
        fprintf(stderr,"Type fit %.1f of %.1f pt: %s\n",width,limit,s.UTF8String);
        CFRelease(run);CGColorRelease(col);[str release];
        label(s,x,cy,size*(limit-.25)/width,c,f,align,limit,tracking);return;
    }
    x-=align==Center?width*.5:align==Right?width:0;
    push();CGContextTranslateCTM(g,x,cy+(ascent-descent)*.5);
    CGContextScaleCTM(g,1,-1);CGContextSetTextMatrix(g,CGAffineTransformIdentity);
    CGContextSetTextPosition(g,0,0);CTLineDraw(run,g);pop();
    CFRelease(run);CGColorRelease(col);[str release];
}
// Rasterize native SF Symbols into a 3x alpha mask, preserving the system weight.
static void symbol(NSString *name,double x,double y,double size,Color c,NSFontWeight weight=NSFontWeightMedium){
    NSImage *im=[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    if(!im){fprintf(stderr,"Unknown symbol %s\n",name.UTF8String);abort();}
    im=[im imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:size weight:weight]];
    double w=im.size.width,h=im.size.height;
    int side=ceil(max(w,h)*3)+6;
    auto ctx=CGBitmapContextCreate(nullptr,side,side,8,side*4,space,kCGImageAlphaPremultipliedLast);
    CGContextScaleCTM(ctx,3,3);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO]];
    [im drawInRect:NSMakeRect((side/3.-w)/2,(side/3.-h)/2,w,h) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
    [NSGraphicsContext restoreGraphicsState];
    auto col=color(c);CGContextSetBlendMode(ctx,kCGBlendModeSourceIn);CGContextSetFillColorWithColor(ctx,col);
    CGContextFillRect(ctx,CGRectMake(0,0,side,side));CGColorRelease(col);
    auto glyph=CGBitmapContextCreateImage(ctx);
    image(glyph,x-side/6.,y-side/6.,side/3.,side/3.);
    CGImageRelease(glyph);CGContextRelease(ctx);
}
static void status(){
    label(@"9:41",54,24,16,primary,Bold,Center);
    for(int i=0;i<4;i++)rect(283+i*4.5,29-5-i*2,3.3,5+i*2,1,primary);
    symbol(@"wifi",318,23,14,primary,NSFontWeightSemibold);
    rect(337,17.5,24,12,3.5,primary,.42,1);rect(338.5,19,21,9,2,primary);rect(362.5,21,1.5,5,.75,primary,.45);
}
static void panel(double x,double y,double w,double h){
    push();if(!night)castShadow(4,11,.068);rect(x,y,w,h,14,surface);pop();
    rect(x+.25,y+.25,w-.5,h-.5,14,border,1,.5);
}
static void inspection(double x,double y,double w,bool compact){
    double gap=6,h=compact?30:42,sw=(w-3*gap)/4;
    for(int i=0;i<4;i++){
        double u=x+i*(sw+gap);
        bool pending=i==3&&!compact;
        Color metal=(i==0||i==3)?accent:night?0x384350:0x29313C;
        Color fg=(night&&(i==0||i==3))?ink:white;
        if(pending){
            fg=night?warn:0x964108;
            rect(u,y,sw,h,2,night?0x342B19:0xFFF5E3);
            push();CGContextClipToRect(g,CGRectMake(u+1,y+1,sw-2,h-2));
            for(double j=0;j<sw+h;j+=7)line(u+j,y,u+j-h,y+h,warn,.8,.15);
            pop();push();CGFloat dash[]={3,2};CGContextSetLineDash(g,0,dash,2);
            rect(u+.5,y+.5,sw-1,h-1,2,warn,1,1);pop();
        }else{
            rect(u,y,sw,h,2,metal);
            line(u+1,y+1,u+sw-1,y+1,white,.65,.34);
            line(u+1,y+h-1,u+sw-1,y+h-1,ink,.75,.24);
        }
        for(int j=1;j<16;j++){
            double t=u+sw*j/16;
            line(t,y+h-1,t,y+h-(j%4?3.5:6),fg,.55,.65);
        }
        label([NSString stringWithFormat:@"%02d",i+1],u+sw*.5-10,y+h*.5-2,compact?12:14,fg,Mono,Center);
        NSString *glyph=pending?@"exclamationmark.circle":(i==0||i==3)?@"signature":@"textformat";
        symbol(glyph,u+sw*.5+13,y+h*.5-2,compact?11:13,fg);
        if(compact&&i==3)rect(u-2.5,y-2.5,sw+5,h+5,2,accent,1,1);
    }
}
static void dock(bool dark){
    theme(dark);start(780,1688,2);status();
    label(@"FormDock",19,79,37,primary,Display,Left,245,-1.3);
    symbol(@"square.and.arrow.up",299,78,21,primary);
    symbol(@"gearshape",350,79,22,primary);
    panel(18,119,354,226);
    symbol(@"scope",43,144,14,accent);
    label(@"PAGE INSPECTION",58,144,10.5,smallGold,Mono,Left,176,1);
    disk(311,144,3,warn);label(@"Draft",355,144,12,secondary,Medium,Right);
    label(@"Lease_Agreement_2026.pdf",35,176,21,primary,Display,Left,320,-.4);
    inspection(35,201,320,false);
    label(@"3/4 pages filled",35,263,13,secondary,Digit,Left,112);
    disk(147,263,1.25,secondary);
    label(@"Page 4 needs signature",158,263,13,warn,Digit,Left,197);
    rect(35,283,320,45,8,primary);
    label(@"Continue Signing",184,305.5,15.5,bg,Bold,Center);
    symbol(@"arrow.right",265,306,14,bg,NSFontWeightSemibold);
    NSArray *filters=@[@"All 4",@"Needs Sign 2",@"Signed 2"];
    double widths[]={78,144,116},x=18;
    for(int i=0;i<3;i++){
        rect(x,369,widths[i],34,17,i?subtle:primary);
        label(filters[i],x+widths[i]/2,386,14,i?primary:bg,Digit,Center);
        x+=widths[i]+8;
    }
    NSArray *names=@[@"Lease_Agreement_2026.pdf",@"Vendor_Contract.pdf",@"Studio_Release.pdf",@"Rental_Addendum.pdf"];
    NSArray *info=@[@"4 pages  ·  12 fields",@"8 pages  ·  6 fields",@"2 pages  ·  5 fields",@"3 pages  ·  9 fields"];
    for(int i=0;i<4;i++){
        double cy=453+76*i;
        bool signedFile=i>=2;
        Color mark=signedFile?good:warn;
        disk(37,cy,18,mark,night?.13:.085);
        symbol(signedFile?@"checkmark.seal.fill":@"signature",37,cy,17,mark);
        label(names[i],68,cy-11,16,primary,Bold,Left,278,-.2);
        label(info[i],68,cy+12,12.5,secondary,Digit,Left,140);
        if(i==1){
            rect(198,cy+2,123,20,2,night?0x382328:0xF9EFEA);
            symbol(@"exclamationmark.shield",210,cy+12,10.5,red);
            label(@"Cert. warning",222,cy+12,11.5,red,Bold);
        }else label(signedFile?@"Signed":@"Needs sign",345,cy+12,12.5,mark,Medium,Right);
        symbol(@"chevron.right",364,cy,12,secondary);
        if(i<3)line(68,cy+38,371,cy+38,border);
    }
    rect(0,736,390,108,0,surface);
    line(0,736,390,736,border);
    rect(18,752,195,53,8,accent);symbol(@"plus",63,778.5,15,buttonInk,NSFontWeightBold);
    label(@"Import PDF",128,778.5,16.5,buttonInk,Bold,Center);
    rect(223,752,149,53,8,subtle);
    symbol(@"tray.full",253,778.5,16,primary);
    label(@"Field Vault",310,778.5,15,primary,Bold,Center);
    rect(128,831,134,5,2.5,primary);
    finish(dark?@"ui-04-dock-dark.png":@"ui-01-dock-light.png");
}
// Build an original, selectable contract page in memory, then composite the
// FormDock annotations in page coordinates. No intermediate PDF is written.
static void lease(){
    auto screen=g;
    NSMutableData *data=[NSMutableData data];
    auto consumer=CGDataConsumerCreateWithCFData((__bridge CFMutableDataRef)data);
    CGRect paper=CGRectMake(0,0,348,466);
    g=CGPDFContextCreate(consumer,&paper,nullptr);
    CGPDFContextBeginPage(g,nullptr);
    CGContextTranslateCTM(g,0,466);CGContextScaleCTM(g,1,-1);
    rect(0,0,348,466,0,white);
    label(@"RESIDENTIAL LEASE",23,27,9,slate,Mono,Left,210,1);
    label(@"LA–2026–048",325,27,9,slate,Mono,Right);
    line(23,42,325,42,ink,.8);
    label(@"Tenant acknowledgment",23,68,22,ink,SerifBold);
    label(@"By signing below, the tenant accepts the terms of this lease",23,97,11.8,ink,Serif,Left,302);
    label(@"and confirms receipt of a copy of the agreement, including",23,113,11.8,ink,Serif,Left,302);
    label(@"all disclosures and attachments.",23,129,11.8,ink,Serif);
    label(@"Full legal name",23,160,11.5,ink,SerifBold);
    label(@"Date signed",220,160,11.5,ink,SerifBold);
    label(@"Property address",23,218,11.5,ink,SerifBold);
    label(@"I have reviewed all four pages of this agreement.",48,282,11.8,ink,Serif,Left,277);
    label(@"Tenant signature",23,320,11.5,ink,SerifBold);
    line(23,420,325,420,border,.6);
    label(@"Cedar Street Properties",23,440,10,slate,Serif);
    label(@"Page 4 of 4",325,440,9,slate,Digit,Right);
    CGPDFContextEndPage(g);CGPDFContextClose(g);CGContextRelease(g);
    CGDataConsumerRelease(consumer);g=screen;
    auto provider=CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
    auto doc=CGPDFDocumentCreateWithProvider(provider);
    push();CGContextTranslateCTM(g,0,466);CGContextScaleCTM(g,1,-1);
    CGContextDrawPDFPage(g,CGPDFDocumentGetPage(doc,1));pop();
    CGPDFDocumentRelease(doc);CGDataProviderRelease(provider);
}
static void autograph(){
    push();CGContextTranslateCTM(g,41,344);
    CGContextSetLineCap(g,kCGLineCapRound);CGContextSetLineJoin(g,kCGLineJoinRound);
    paint(0x1B324D);
    auto move=[](double x,double y){CGContextMoveToPoint(g,x,y);};
    auto curve=[](double x,double y,double u,double v,double a,double b){CGContextAddCurveToPoint(g,x,y,u,v,a,b);};
    auto stroke=[](double w){CGContextSetLineWidth(g,w);CGContextStrokePath(g);};
    move(3,39);curve(14,38,36,-3,38,3);curve(39,10,17,46,22,46);
    curve(26,44,63,-4,62,4);curve(60,13,40,42,49,39);
    curve(60,34,67,20,72,25);curve(70,19,53,39,61,37);
    curve(65,36,72,26,73,25);curve(68,42,84,26,86,21);
    curve(78,46,95,25,99,24);curve(106,25,70,67,76,47);
    curve(80,37,114,25,116,27);curve(110,20,95,38,101,37);
    curve(110,34,119,18,115,29);curve(109,39,126,31,130,29);stroke(1.85);
    move(7,25);curve(45,9,64,4,87,5);stroke(1.05);
    move(132,15);curve(145,2,191,-4,181,10);curve(176,18,155,26,145,25);
    curve(140,25,148,21,151,22);stroke(1.8);
    move(161,6);curve(150,20,143,37,133,44);stroke(2.25);
    move(188,25);curve(183,18,164,41,175,37);curve(179,36,186,29,190,23);
    curve(180,41,194,36,204,22);curve(200,27,203,29,211,24);
    curve(222,18,200,38,211,35);curve(225,32,250,-3,242,1);
    curve(237,3,226,25,219,37);curve(231,23,248,18,240,25);
    curve(234,30,225,30,230,29);curve(237,29,229,45,262,30);stroke(1.85);
    move(96,46);curve(140,36,198,44,251,39);stroke(.95);pop();
}
static void field(NSString *value,double x,double y,double w){
    rect(x,y,w,29,2,0xFAF7F0);rect(x,y,w,29,2,brass,.76,.8);
    label(value,x+8,y+14.5,13,ink,Digit,Left,w-14);
}
static void signing(){
    theme(false);start(780,1688,2);status();
    symbol(@"lock.fill",62,61,11,slate);
    label(@"Lease_Agreement_2026.pdf  ·  P.4/4",77,61,14,ink,Digit,Left,295,-.1);
    symbol(@"chevron.left",26,104,18,ink,NSFontWeightSemibold);
    symbol(@"arrow.uturn.backward",86,104,16,ink);
    symbol(@"arrow.uturn.forward",134,104,16,slate);
    rect(225,84,147,40,8,brass);
    label(@"Check & Export",298.5,104,15,white,Bold,Center);
    inspection(19,142,352,true);
    rect(0,190,390,544,0,subtle);
    for(int j=196;j<732;j+=10)for(int i=5;i<390;i+=10)disk(i,j,.6,slate,.24);
    line(0,190,390,190,border);
    push();castShadow(3,10,.19);rect(21,207,348,466,2,white);pop();
    push();CGContextTranslateCTM(g,21,207);
    lease();
    field(@"Maya Park",23,171,184);field(@"12/26/2026",220,171,105);
    field(@"48 Cedar St, Apt 4B, Portland, OR",23,229,302);
    rect(23,274,16,16,2,brass);
    symbol(@"checkmark",31,282,11,white,NSFontWeightBold);
    rect(23,332,302,71,2,0xFFFAEF);
    rect(23,332,302,71,2,brass,1,1.25);
    for(int x:{23,325})for(int y:{332,403}){disk(x,y,4.5,brass);disk(x,y,2.9,white);}
    autograph();pop();
    push();castShadow(3,8,.17);rect(92,677,206,42,21,ink);pop();
    symbol(@"square.on.square",118,698,14,white);
    label(@"Apply to All Pages",208,698,14.5,white,Bold,Center);
    rect(0,734,390,110,0,white);rect(128,831,134,5,2.5,ink);line(0,734,390,734,border);
    NSArray *tools=@[@"Vault",@"Sign",@"Text",@"Check",@"Date"];
    NSArray *icons=@[@"tray.full",@"signature",@"textformat",@"checkmark.square",@"calendar"];
    for(int i=0;i<5;i++){
        double x=43+76*i;
        if(i==1)rect(x-31,744,62,63,8,0xF8EFDE);
        symbol(icons[i],x,764,20,i==1?smallGold:ink);
        label(tools[i],x,793,12.5,i==1?smallGold:ink,Bold,Center);
    }
    finish(@"ui-02-canvas-sign.png");
}
static void paywall(){
    theme(false);start(780,1688,2);status();
    for(int x=51;x<=339;x+=12)for(int y=52;y<=160;y+=12){
        double a=1-hypot((x-195.)/143,(y-104.)/65);
        if(a>0)disk(x,y,.8,smallGold,a*.45);
    }
    for(int i:{-1,1})for(int j:{-1,1}){
        double x=195+i*47,y=102+j*46;
        line(x-4,y,x+4,y,brass,.7,.62);line(x,y-4,x,y+4,brass,.7,.62);
    }
    disk(353,69,16,subtle);symbol(@"xmark",353,69,12,ink,NSFontWeightSemibold);
    icon(@"icon-option-a.png",159,66,72);
    label(@"2/2 Free watermark-free PDFs used",195,171,13,smallGold,Digit,Center,348);
    label(@"Pay Once.",195,213,39,ink,Display,Center,350,-1.3);
    label(@"Own Forever.",195,255,39,ink,Display,Center,350,-1.3);
    NSArray *features=@[@"Unlimited Flattened PDF Exports",@"Reusable Field Vault & Multi-Signatures",@"1-Tap Multi-Page Stamp",@"100% Offline, Original PDFs Untouched"];
    NSArray *details=@[@"Save a clean, watermark-free copy every time.",@"Keep multiple profiles, signatures and initials.",@"Place a signature or date on every page.",@"Fill and sign on your device without an account."];
    NSArray *icons=@[@"infinity",@"tray.full",@"square.stack.3d.up",@"lock.shield"];
    for(int i=0;i<4;i++){
        double cy=319+62*i;
        rect(20,cy-18,36,36,8,0xF4ECDC);
        symbol(icons[i],38,cy,16,smallGold);
        label(features[i],68,cy-10,15,ink,Bold,Left,305,-.22);
        label(details[i],68,cy+11,12.6,slate,Body,Left,303,-.1);
    }
    panel(18,552,354,83);
    rect(18.5,552.5,353,82,14,brass,1,1);
    label(@"FormDock Pro",36,582,19,ink,Display,Left,175,-.4);
    label(@"Permanent unlock",36,606,13,slate);
    label(@"$14.99",354,580,26,ink,Display,Right,130,-.6);
    label(@"One-Time",354,606,13,brass,Bold,Right);
    label(@"No subscription. Your original PDFs stay",195,658,14,slate,Body,Center);
    label(@"untouched and always accessible.",195,678,14,slate,Body,Center);
    rect(18,707,354,54,8,brass);
    label(@"Unlock FormDock Forever",195,734,17,white,Bold,Center);
    label(@"Restore Purchases",111,791,14,smallGold,Bold,Center);
    disk(195,791,1.5,slate);label(@"Privacy Policy",267,791,14,smallGold,Bold,Center);
    rect(128,831,134,5,2.5,ink);
    finish(@"ui-03-paywall.png");
}
static void comparison(){
    theme(false);start(1800,960);
    label(@"FormDock",62,71,60,ink,Display,Left,530,-2);
    label(@"App icon studies",1738,69,32,slate,Display,Right);
    NSArray *titles=@[@"A   Brass nib",@"B   Glass signet",@"C   Amber caliper"];
    for(int i=0;i<3;i++)label(titles[i],470+510*i,159,25,ink,Display,Center);
    for(int j=0;j<2;j++){
        int y=192+j*384;
        Color fg=j?white:ink;
        CGRect area=CGRectMake(0,y,1800,384);
        blend(area,j?0x323B4B:0xE3EAF0,j?0x13161E:0xFAF3E6,true);
        push();CGContextClipToRect(g,area);
        for(int k=0;k<3;k++){
            paint(j?0x0C101B:white,.22);
            CGContextMoveToPoint(g,-5,y+160+k*120);
            CGContextAddCurveToPoint(g,665,y+570-k*50,1140,y-210+k*145,1805,y+50+k*115);
            CGContextAddLineToPoint(g,1805,y+390);CGContextAddLineToPoint(g,-5,y+390);CGContextFillPath(g);
        }
        pop();
        label(j?@"Dark":@"Light",58,y+170,33,fg,Display);
        label(@"Wallpaper",58,y+208,24,fg,Medium);
        for(int i=0;i<3;i++){
            NSString *name=[NSString stringWithFormat:@"icon-option-%c.png",'a'+i];
            int x=415+510*i;
            icon(name,x-110,y+60,220);
            label(@"FormDock",x,y+309,23,fg,Medium,Center);
            icon(name,x+170,y+151,60);
            label(@"FormDock",x+200,y+229,14,fg,Medium,Center);
        }
    }
    finish(@"icon-comparison.png");
}
static void overview(){
    theme(false);start(3420,2048);
    blend(CGRectMake(0,0,3420,2048),0xEAE9E5,0xD6D7D8,true);
    label(@"FormDock",78,99,84,ink,Display,Left,780,-3);
    label(@"Signing workspace",3342,102,42,slate,Display,Right);
    NSArray *names=@[@"ui-01-dock-light.png",@"ui-02-canvas-sign.png",@"ui-03-paywall.png",@"ui-04-dock-dark.png"];
    NSArray *titles=@[@"Signing Dock",@"Sign Canvas",@"Permanent Unlock",@"Signing Dock  /  Dark"];
    for(int i=0;i<4;i++){
        int x=78+i*828;
        label([NSString stringWithFormat:@"0%d",i+1],x,218,25,ink,Mono);
        label(titles[i],x+57,216,34,ink,Display);
        auto im=load(names[i]);
        push();castShadow(12,34,.13);rect(x,270,780,1688,28,white);pop();
        push();auto p=CGPathCreateWithRoundedRect(CGRectMake(x,270,780,1688),28,28,nullptr);
        CGContextAddPath(g,p);CGContextClip(g);CGPathRelease(p);
        image(im,x,270,780,1688);pop();CGImageRelease(im);
    }
    finish(@"ui-overview.png");
}
int main(){@autoreleasepool{
    space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    NSURL *font=[NSURL fileURLWithPath:@"BricolageGrotesque-SemiBold.otf"];
    CFErrorRef err=nullptr;
    if(!CTFontManagerRegisterFontsForURL((__bridge CFURLRef)font,kCTFontManagerScopeProcess,&err)){
        CFShow(err);CFRelease(err);return 1;
    }
    dock(false);signing();paywall();dock(true);comparison();overview();
    CGColorSpaceRelease(space);
}return 0;}
