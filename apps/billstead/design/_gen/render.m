// Offline renderer for the SVG subset used by the Billstead plates.
#import <AppKit/AppKit.h>
#import <ImageIO/ImageIO.h>
static CGContextRef c;
static CGColorSpaceRef space;
static NSDictionary *defs;
static NSString *art;
static int errors;
static NSString *attr(NSXMLElement *e,NSString *n){return [e attributeForName:n].stringValue;}
#define A(n) attr(e,@n)
#define V(n) [A(n) doubleValue]
static NSColor *color(NSString *s){
    unsigned x=0;
    if([s hasPrefix:@"#"]) [[NSScanner scannerWithString:[s substringFromIndex:1]] scanHexInt:&x];
    return [NSColor colorWithSRGBRed:(x>>16)/255. green:((x>>8)&255)/255. blue:(x&255)/255. alpha:1];
}
static NSXMLElement *ref(NSString *s){
    return [s hasPrefix:@"url(#"]?defs[[s substringWithRange:NSMakeRange(5,s.length-6)]]:nil;
}
static CGPathRef shape(NSXMLElement *e){
    CGRect b=CGRectMake(V("x"),V("y"),V("width"),V("height"));
    if([e.name isEqual:@"rect"])return CGPathCreateWithRoundedRect(b,V("rx"),V("rx"),NULL);
    if([e.name isEqual:@"circle"])return CGPathCreateWithEllipseInRect(CGRectMake(V("cx")-V("r"),V("cy")-V("r"),2*V("r"),2*V("r")),NULL);
    CGMutablePathRef p=CGPathCreateMutable();
    NSScanner *sc=[NSScanner scannerWithString:A("d")];
    sc.charactersToBeSkipped=[NSCharacterSet characterSetWithCharactersInString:@" ,\n\t"];
    NSString *op=nil;
    while(!sc.atEnd){
        NSString *next;
        if([sc scanCharactersFromSet:NSCharacterSet.letterCharacterSet intoString:&next])op=next;
        if([op isEqual:@"Z"]){CGPathCloseSubpath(p);op=nil;continue;}
        int n=[op isEqual:@"C"]?6:[op isEqual:@"Q"]?4:2;
        double a[6];
        for(int i=0;i<n;i++)if(![sc scanDouble:&a[i]]){NSLog(@"path %@",A("d"));exit(2);}
        if([op isEqual:@"M"]){CGPathMoveToPoint(p,0,a[0],a[1]);op=@"L";}
        else if([op isEqual:@"L"]) CGPathAddLineToPoint(p,0,a[0],a[1]);
        else if(n==6)CGPathAddCurveToPoint(p,0,a[0],a[1],a[2],a[3],a[4],a[5]);
        else if(n==4)CGPathAddQuadCurveToPoint(p,0,a[0],a[1],a[2],a[3]);
        else exit(3);
    }
    return p;
}
static void draw(NSXMLElement *e){
    if(e.kind!=NSXMLElementKind)return;
    CGContextSaveGState(c);
    if(A("transform")){
        double x,y,s;
        if(sscanf(A("transform").UTF8String,"translate(%lf %lf) scale(%lf)",&x,&y,&s)!=3)exit(4);
        CGContextTranslateCTM(c,x,y);CGContextScaleCTM(c,s,s);
    }
    if(A("opacity"))CGContextSetAlpha(c,V("opacity"));
    if(A("clip-path")){
        CGPathRef p=shape((NSXMLElement *)ref(A("clip-path")).children.firstObject);
        CGContextAddPath(c,p);CGContextClip(c);CGPathRelease(p);
    }
    if(A("filter")){
        NSXMLElement *f=(NSXMLElement *)ref(A("filter")).children.firstObject;
        double sc=CGContextGetCTM(c).a;
        CGContextSetShadowWithColor(c,CGSizeMake(0,-sc*attr(f,@"dy").doubleValue),2*sc*attr(f,@"stdDeviation").doubleValue,[color(attr(f,@"flood-color")) colorWithAlphaComponent:attr(f,@"flood-opacity").doubleValue].CGColor);
    }
    if([e.name isEqual:@"g"]){
        for(NSXMLElement *child in e.children)draw(child);
    }else if([e.name isEqual:@"text"]){
        int w=V("font-weight");CGFloat size=V("font-size");
        CGFloat weight=w>=700?NSFontWeightBold:w>=600?NSFontWeightSemibold:w>=500?NSFontWeightMedium:NSFontWeightRegular;
        NSFont *font=[A("class") isEqual:@"serif"]?[NSFont fontWithName:@"SourceSerif4-Semibold" size:size]:[A("class") isEqual:@"money"]?[NSFont monospacedDigitSystemFontOfSize:size weight:weight]:[NSFont systemFontOfSize:size weight:weight];
        if([A("class") isEqual:@"serif"]){
            NSFontDescriptor *tabular=[font.fontDescriptor fontDescriptorByAddingAttributes:@{NSFontFeatureSettingsAttribute:@[@{NSFontFeatureTypeIdentifierKey:@(kNumberSpacingType),NSFontFeatureSelectorIdentifierKey:@(kMonospacedNumbersSelector)}]}];
            font=[NSFont fontWithDescriptor:tabular size:size];
        }
        NSMutableDictionary *attrs=[@{NSFontAttributeName:font,NSForegroundColorAttributeName:color(A("fill"))} mutableCopy];
        if(V("letter-spacing"))attrs[NSKernAttributeName]=@(V("letter-spacing"));
        NSAttributedString *str=[[NSAttributedString alloc] initWithString:e.stringValue attributes:attrs];
        CTLineRef line=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)str);
        double width=CTLineGetTypographicBounds(line,NULL,NULL,NULL),x=V("x");
        if([A("text-anchor") isEqual:@"end"])x-=width;
        if([A("text-anchor") isEqual:@"middle"])x-=width*.5;
        if(V("data-max") && width>V("data-max")+.1){NSLog(@"%@ %@ %.1f exceeds %.1f",art,e.stringValue,width,V("data-max"));errors++;}
        CGContextTranslateCTM(c,x,V("y"));CGContextScaleCTM(c,1,-1);
        CGContextSetTextMatrix(c,CGAffineTransformIdentity);CGContextSetTextPosition(c,0,0);
        CTLineDraw(line,c);CFRelease(line);
    }else if([e.name isEqual:@"image"]){
        NSURL *url=[NSURL fileURLWithPath:A("href")];
        CGImageSourceRef src=CGImageSourceCreateWithURL((__bridge CFURLRef)url,NULL);
        if(!src)exit(5);
        CGImageRef img=CGImageSourceCreateImageAtIndex(src,0,NULL);
        CGContextTranslateCTM(c,V("x"),V("y")+V("height"));CGContextScaleCTM(c,1,-1);
        CGContextSetInterpolationQuality(c,kCGInterpolationHigh);
        CGContextDrawImage(c,CGRectMake(0,0,V("width"),V("height")),img);
        CGImageRelease(img);CFRelease(src);
    }else{
        CGPathRef path=shape(e);
        CGContextAddPath(c,path);
        NSXMLElement *grad=ref(A("fill"));
        if(grad){
            CGContextClip(c);
            NSMutableArray *cs=[NSMutableArray array];CGFloat loc[20];int i=0;
            for(NSXMLElement *s in grad.children){
                [cs addObject:(__bridge id)color(attr(s,@"stop-color")).CGColor];loc[i++]=attr(s,@"offset").doubleValue;
            }
            CGGradientRef g=CGGradientCreateWithColors(space,(__bridge CFArrayRef)cs,loc);
            CGContextDrawLinearGradient(c,g,CGPointMake(attr(grad,@"x1").doubleValue,attr(grad,@"y1").doubleValue),CGPointMake(attr(grad,@"x2").doubleValue,attr(grad,@"y2").doubleValue),3);
            CGGradientRelease(g);
        }else if(A("stroke")){
            CGContextSetStrokeColorWithColor(c,color(A("stroke")).CGColor);CGContextSetLineWidth(c,V("stroke-width"));
            CGContextSetLineJoin(c,kCGLineJoinRound);CGContextSetLineCap(c,kCGLineCapRound);CGContextStrokePath(c);
        }else{
            CGContextSetFillColorWithColor(c,color(A("fill")).CGColor);CGContextEOFillPath(c);
        }
        CGPathRelease(path);
    }
    CGContextRestoreGState(c);
}
int main(int argc,char **argv){@autoreleasepool{
    space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CTFontManagerRegisterFontsForURL((__bridge CFURLRef)[NSURL fileURLWithPath:@"SourceSerif4-Semibold.otf"],kCTFontManagerScopeProcess,NULL);
    for(int k=1;k<argc;k++){@autoreleasepool{
        art=[NSString stringWithUTF8String:argv[k]];
        NSError *err;
        NSXMLDocument *doc=[[NSXMLDocument alloc] initWithContentsOfURL:[NSURL fileURLWithPath:art] options:0 error:&err];
        if(!doc){NSLog(@"%@",err);return 2;}
        NSXMLElement *e=doc.rootElement;
        int w=2*V("width"),h=2*V("height");
        double scale=w/[A("viewBox") componentsSeparatedByString:@" "][2].doubleValue;
        c=CGBitmapContextCreate(NULL,w,h,8,4*w,space,(CGBitmapInfo)kCGImageAlphaNoneSkipLast);
        CGContextTranslateCTM(c,0,h);CGContextScaleCTM(c,scale,-scale);
        CGContextSetShouldSmoothFonts(c,false);
        NSMutableDictionary *map=[NSMutableDictionary dictionary];
        for(NSXMLElement *item in [(NSXMLElement*)e.children.firstObject children]) if(attr(item,@"id"))map[attr(item,@"id")]=item;
        defs=map;
        draw((NSXMLElement *)e.children.lastObject);
        CGImageRef img=CGBitmapContextCreateImage(c);
        NSURL *url=[NSURL fileURLWithPath:[@"../" stringByAppendingString:[art.lastPathComponent.stringByDeletingPathExtension stringByAppendingString:@".png"]]];
        CGImageDestinationRef dest=CGImageDestinationCreateWithURL((__bridge CFURLRef)url,CFSTR("public.png"),1,NULL);
        CGImageDestinationAddImage(dest,img,NULL);
        if(!CGImageDestinationFinalize(dest))return 4;
        CFRelease(dest);CGImageRelease(img);CGContextRelease(c);
    }}
    CGColorSpaceRelease(space);return errors?7:0;
}}
