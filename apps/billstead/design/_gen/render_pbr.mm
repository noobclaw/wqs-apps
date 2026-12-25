// From design/ : TMPDIR=$PWD/_gen clang++ -std=c++17 -O3 -ffast-math -framework Accelerate -framework AppKit _gen/render_pbr.mm -o _gen/render_pbr && _gen/render_pbr
// Orthographic studio, +Z toward the eye, dimensions in output pixels.
// March each solid within its Z slab. Keep radiance linear until resolving SSAA.
#import <AppKit/AppKit.h>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>

using namespace std;
using V=float __attribute__((ext_vector_type(3)));
using P=float __attribute__((ext_vector_type(2)));
constexpr float R=.707106781f;
inline float sat(float x){return clamp(x,0.f,1.f);}
inline float sq(float x){return x*x;}
inline float fifth(float x){return x*sq(sq(x));}
inline float sm(float a,float b,float x){float u=sat((x-a)/(b-a));return u*u*(3-2*u);}
template<class T> inline T mix(T a,T b,float w){return a+(b-a)*w;}
inline float dot(V a,V b){return a.x*b.x+a.y*b.y+a.z*b.z;}
inline V unit(V a){return a/sqrtf(dot(a,a));}
inline float len(float x,float y){return sqrtf(x*x+y*y);}
inline float length(P a){return len(a.x,a.y);}
inline P rotate(P p,float angle){float s=sinf(angle),c=cosf(angle);return {c*p.x-s*p.y,s*p.x+c*p.y};}
inline float join(float a,float b){return min(max(a,b),0.f)+len(max(a,0.f),max(b,0.f));}
inline float roundedMax(float a,float b,float k){
    return max(a,b)+.25f/k*sq(max(0.f,k-fabsf(a-b)));
}
inline float box(P p,float w,float h,float r){return join(fabsf(p.x)-w+r,fabsf(p.y)-h+r)-r;}
inline float noise(int x,int y){
    unsigned h=unsigned(x)*0x7feb352du+unsigned(y)*0x95a326f1u;
    h^=h>>16;h*=0x846ca68bu;h^=h>>16;
    return float(h)*(1.f/4294967296.f)-.5f;
}
// Pixel-space bevel widths measured on a 1024 unit canvas. A straight
// 45-degree land with a small radius at either shoulder of the chamfer.
float mill(float d,float z,float lo,float hi,float b){
    float cap=max(z-hi,lo-z);
    return roundedMax(max(d,cap),(d+cap+b)*R,b*.30f);
}
enum Part {Floor,Slate,Ivory,Spine,Dial,Bezel,LinkGold,LinkIvory,Petrol,Jade,Tile,Inlay};
constexpr float tops[]={0,111,127,100,42,81,101,101,44,89,137,137};
constexpr float bases[]={0,2,2,1,1,1,42,42,1,45,90,121};
constexpr Part first[]={Slate,Dial,Petrol},last[]={Spine,LinkIvory,Inlay};
P local(Part id,P p){
    if(id>=Slate && id<=Spine)p+=P{1,-2};
    if(id>=Dial && id<=LinkIvory)p+=P{1.6f,5.5f};
    if(id>=Petrol)p+=P{-1,.5f};
    if(id==Petrol)return rotate(p-P{-114,-118},.13962634f);
    if(id==Jade)return p;
    if(id>=Tile)return rotate(p-P{119,126},-.10471976f);
    if(id==LinkGold||id==LinkIvory)return rotate(p,.21f);
    return p;
}
float wing(Part id,P p){
    float x=id==Slate?-p.x:p.x;
    float slope=.358f;
    float y=p.y+slope*(x-171);
    return join(fabsf(x-177)-153+26,(fabsf(y)-269)*.941f+26)-26;
}
float ribbon(Part id,P p){
    // Two opposed diamond ribbons, weaving at their diagonal facets.
    p.x+=id==LinkGold?69:-69;
    P q={(p.x+p.y)*R,(p.x-p.y)*R};
    return fabsf(box(q,99,99,30))-28;
}
float stamp(P p){return box(p-P{136,-136},23,23,5);}
float plan(Part id,P p){
    switch(id){
        case Slate:case Ivory:return wing(id,p);
        case Spine:return box(p-P{0,43},31,270,9);
        case Dial:return length(p)-319;
        case Bezel:return fabsf(length(p)-299)-29;
        case LinkGold:case LinkIvory:return ribbon(id,p);
        case Petrol:case Jade:case Tile:return box(p,209,209,54);
        case Inlay:return stamp(p);
        default:return 1e5;
    }
}
float bridge(Part id,P p){
    return 68+33*sm(-39,39,id==LinkGold?p.y:-p.y);
}
float surface(Part id,V w){
    P p=local(id,w.xy);
    float d=plan(id,p),z=w.z;
    switch(id){
        case Slate:case Ivory:{
            float top=(id==Slate?49:65)+.185f*fabsf(p.x);
            return mill(d,z,2,top,14)*.86f;
        }
        case Spine:return mill(d,z,1,100,12.5f);
        case Dial:return mill(d,z,1,42,13);
        case Bezel:{
            float r=length(p);
            float base=mill(d,z,1,67,13);
            float ring=mill(fabsf(r-295)-25,z,43,81,12.5f);
            return -roundedMax(-base,-ring,4.5f);
        }
        case LinkGold:case LinkIvory:{
            float top=bridge(id,p);
            return mill(d,z,top-25,top,12.3f)*.73f;
        }
        case Petrol:case Jade:return mill(d,z,bases[id],tops[id],14);
        case Tile:{
            float body=mill(d,z,90,137,18.432f);
            return max(body,-join(stamp(p)-1.65f,121-z));
        }
        case Inlay:return mill(d,z,121,137,2);
        default:return 1e5;
    }
}
struct Hit{Part id; V w,n;};
const V view=unit(V{.062f,.185f,1});
V point(P pixel,float z){
    return {pixel.x+.062f*(z-64),pixel.y+.185f*(z-64),z};
}
Hit trace(int scene,P pixel){
    int lo=first[scene],hi=last[scene];
    float best=0;
    Part visible=Floor;
    for(int i=hi;i>=lo;i--){
        Part id=Part(i);
        if(tops[i]<=best)continue;
        float z=tops[i],stop=max(bases[i],best);
        V w=point(pixel,z);
        P p=local(id,w.xy);
        if(plan(id,p)>(z-stop)*.29f+.1f)continue;
        for(int j=0;j<256 && z>=stop-.01f;j++){
            float dist=surface(id,point(pixel,z));
            if(dist<.001f){
                if(z>best){best=z;visible=id;}
                break;
            }
            z-=dist*.945f;
        }
    }
    V w=point(pixel,best),n={0,0,1};
    if(best>0){
        constexpr float e=.065f;
        auto diff=[&](V a){return surface(visible,w+a)-surface(visible,w-a);};
        n=unit(V{diff(V{e,0,0}),diff(V{0,e,0}),diff(V{0,0,e})});
    }
    return {visible,w,n};
}

// Analytically filtered blocker footprints. The projected source radius grows
// with separation. Integrate both the distant lip and the near contact edge.
struct Light{
    float key=1,sky=1;
    V bounce={0,0,0};
};
void blocker(Light &l,V w,Part id,float high,float low,V albedo,float opacity=1){
    float h=high-w.z,g=max(0.f,low-w.z);
    if(h<=0)return;
    P p=local(id,w.xy);
    float d=plan(id,p);
    if(d>h*2.5f+145)return;
    P toward=local(id,w.xy-P{.37f,.58f})-p;
    float edge=plan(id,p+toward*h);
    float mid=plan(id,p+toward*((h+g)*.5f));
    float radius=2+.92f*h;
    float cover=max(sm(radius,-radius,edge),.84f*sm(radius*.66f,-radius*.66f,mid));
    float ambient=.73f*sm(2+h*1.28f,-h*.52f,d)+.33f*sm(10+g*1.7f,-6-g*.6f,d);
    l.key*=1-opacity*cover;
    l.sky*=1-opacity*ambient;
    // Diffuse radiosity from opposing surfaces, including a second return.
    float f=ambient*.46f;
    V first=f*albedo*(.4f+.6f*(1-cover));
    l.bounce+=first+first*(f*f*.73f)*albedo;
}

// Irradiance cache on the three principal receiving planes. Integrate a disk
// softbox and cosine-weighted hemisphere. The second diffuse leg returns to
// the plane, whose unoccluded irradiance is known. GGX stays per subsample.
constexpr int grid=353;
static V irradiance[grid][grid];
float obstacle(int scene,V w){
    if(scene==0)return surface(Spine,w);
    if(scene==1)return min(surface(LinkGold,w),surface(LinkIvory,w));
    return surface(Tile,w);
}
float reach(int scene,V origin,V dir){
    float limit=min(186.f,(tops[last[scene]]-origin.z)/dir.z);
    float t=.04f;
    for(int i=0;i<38 && t<limit;i++){
        float h=obstacle(scene,origin+t*dir);
        if(h<.08f)return t;
        t+=h*.92f;
    }
    return 0;
}
void precompute(int scene){
    constexpr int rays=96;
    static V temp[grid][grid];
    V (*field)[grid]=temp;
    float z=scene==0?57:scene==1?42:89;
    dispatch_apply(grid,dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^(size_t j){
        for(int i=0;i<grid;i++){
            V w={2.f*i-352,2.f*j-352,z};
            float d=obstacle(scene,w);
            field[j][i]=V{1,1,0};
            if(d>155)continue;
            if(d<=.1f){field[j][i]=V{0,0,0};continue;}
            V sum={0,0,0};
            float phase=6.283185f*noise(i,int(j));
            for(int k=0;k<rays;k++){
                float a=k*2.39996323f+phase, r=sqrtf((k+.5f)/rays);
                float x=r*cosf(a),y=r*sinf(a);
                V light=unit(V{-.54f+.81f*x,-.81f+.81f*y,1});
                sum.x+=reach(scene,w,light)==0;
                V ray={x,y,sqrtf(1-r*r)};
                float t=reach(scene,w,ray);
                if(!t){sum.y++;continue;}
                V hit=w+t*ray;
                auto diff=[&](V axis){return obstacle(scene,hit+axis)-obstacle(scene,hit-axis);};
                V normal=unit(V{diff(V{.12f,0,0}),diff(V{0,.12f,0}),diff(V{0,0,.12f})});
                // View factor to the lower plane and diffuse key on the blocker.
                float form=.5f*(1-normal.z);
                float direct=sat(dot(normal,light));
                sum.z+=.42f*direct+.32f*form*sat(1-t/190);
            }
            field[j][i]=mix(sum/float(rays),V{1,1,0},sm(112,155,d));
        }
    });
    for(int j=0;j<grid;j++)for(int i=0;i<grid;i++){
        V s={0,0,0};
        for(int a=-2;a<=2;a++)for(int b=-2;b<=2;b++)
            s+=temp[clamp(j+a,0,grid-1)][clamp(i+b,0,grid-1)]*((3-abs(a))*(3-abs(b)));
        irradiance[j][i]=s/81.f;
    }
}
void indirect(Light &l,V w,V albedo){
    P q=w.xy*.5f+176;
    int x=int(q.x),y=int(q.y);
    if(x<0||x>=grid-1||y<0||y>=grid-1)return;
    V *a=&irradiance[y][x],*b=&irradiance[y+1][x];
    V sampled=mix(mix(a[0],a[1],q.x-x),mix(b[0],b[1],q.x-x),q.y-y);
    l.key=mix(l.key,sampled.x,.68f);
    l.sky=mix(l.sky,sampled.y,.45f);
    l.bounce=l.bounce*.56f+sampled.z*albedo;
}

constexpr V bone={1.8f,1.51f,1.12f},alloy={.572f,.323f,.12f};
constexpr V petrol={.011f,.076f,.105f},jade={.009f,.19f,.119f};
Light illuminate(int scene,Hit hit,P p){
    auto [id,w,n]=hit;
    Light l;
    switch(id){
        case Floor:
            if(scene==0){
                blocker(l,w,Slate,84,2,petrol);
                blocker(l,w,Ivory,99,2,bone*.15f);
                blocker(l,w,Spine,81,1,alloy*.12f);
            }else if(scene==1){
                blocker(l,w,Dial,68,2,petrol);
                blocker(l,w,Bezel,74,1,petrol*.65f,.52f);
            }else{
                blocker(l,w,Petrol,40,1,petrol,.82f);
                blocker(l,w,Jade,82,45,jade,.85f);
                blocker(l,w,Tile,127,90,bone*.06f);
            }
            break;
        case Slate:case Ivory:
            blocker(l,w,Spine,92,1,alloy*.6f);
            indirect(l,w,alloy*.26f);
            l.sky*=.42f+.58f*sm(29,76,fabsf(p.x));
            break;
        case Dial:
            blocker(l,w,LinkGold,89,43,alloy*.28f);
            blocker(l,w,LinkIvory,89,43,bone*.11f);
            indirect(l,w,alloy*.14f);
            blocker(l,w,Bezel,78,41,petrol);
            break;
        case LinkGold:case LinkIvory:{
            Part other=id==LinkGold?LinkIvory:LinkGold;
            float top=bridge(other,p);
            blocker(l,w,other,top,top-25,other==LinkGold?alloy*.32f:bone*.16f);
            break;
        }
        case Petrol:
            blocker(l,w,Jade,87,45,jade,.86f);
            blocker(l,w,Tile,132,90,bone*.035f);
            break;
        case Jade:
            blocker(l,w,Tile,132,90,bone*.085f);
            indirect(l,w,jade);
            break;
        case Tile:
            l.sky*=.34f+.66f*sm(0,4,stamp(p));
            l.key*=.43f+.57f*sm(0,3,stamp(p));
            break;
        default:break;
    }
    return l;
}
// GGX distribution with Smith visibility, Schlick Fresnel and finite-source
// roughness broadening. NdotL and the light's solid angle are included.
V ggx(V n,V light,V f0,float alpha){
    V halfV=unit(view+light);
    float nv=max(dot(n,view),.001f),nl=sat(dot(n,light)),nh=sat(dot(n,halfV));
    float a2=alpha*alpha;
    float D=a2/(3.141593f*sq(1+nh*nh*(a2-1)));
    float G=.5f/(nl*sqrtf(nv*nv*(1-a2)+a2)+nv*sqrtf(nl*nl*(1-a2)+a2));
    V F=f0+(1-f0)*fifth(1-sat(dot(halfV,view)));
    return D*G*nl*F;
}
float card(V r,V axis,float width,float height,float blur){
    V x=unit(V{axis.z,0,-axis.x});
    V y={x.z*axis.y,x.x*axis.z-x.z*axis.x,-x.x*axis.y};
    float z=dot(r,axis);
    if(z<=0)return 0;
    float d=box(P{dot(r,x)/z,dot(r,y)/z},width,height,.07f);
    return sm(blur,-blur,d);
}

// Long diffusion panels in the studio. Sample reflected directions from
// the actual hit position to keep the strip gradients off axis.
V studio(V r,V w,float blur){
    V v=unit(r+V{w.x*.00086f,w.y*.00086f,0});
    float strip=card(v,unit(V{-.85f,-.37f,.24f}),.145f,1.5f,blur);
    float top=card(v,unit(V{-.25f,-.96f,.12f}),1.8f,.16f,blur);
    float edge=card(v,unit(V{.98f,-.21f,-.13f}),.12f,1.68f,blur);
    float low=card(v,unit(V{.21f,1,-.19f}),1.02f,.095f,blur);
    return V{.68f,.87f,1}*(strip+edge*.75f)+V{1,.96f,.86f}*(top+low*.49f);
}
V glass(Part id,P p,V w,V n,V r,Light l){
    bool green=id==Jade;
    float nv=sat(dot(n,view)),eta=1/1.493f;
    V transmit=-view*eta+n*(eta*nv-sqrtf(1-eta*eta*(1-nv*nv)));
    P q=local(id,w.xy+transmit.xy*(41/max(.26f,-transmit.z)));
    float d=-plan(id,p),exit=-plan(id,q);
    float edge=sm(20,1,d),glint=expf(-sq((exit-4)/6));
    float exposure=sat(.45f-.0015f*q.x-.00195f*q.y);
    V dye=green?V{.009f,.238f,.124f}:V{.005f,.146f,.221f};
    V scatter=green?V{.021f,.72f,.427f}:V{.022f,.445f,.74f};
    float band=sm(-54,-99,q.x+.69f*q.y);
    V body=dye*(.24f+.61f*exposure+.36f*band);
    if(green){
        // Refraction through the middle plate samples the rear glass footprint.
        P rear=local(Petrol,w.xy+transmit.xy*(44/max(.26f,-transmit.z)));
        body=mix(body,body*V{.58f,.64f,.95f},sm(9,-18,plan(Petrol,rear)));
    }
    float internal=sm(3,-4,exit);
    body*=1-.52f*edge;
    body+=scatter*(.55f*glint+.48f*internal*sm(1,7,d)+.087f*expf(-sq((d-17)/3))+.13f*expf(-sq((d-2)/2)));
    float f=.043f+.89f*fifth(1-nv);
    V lit=body*(.59f*l.key+.41f*l.sky)+l.bounce*.28f;
    V panel=studio(r,w,.21f);
    float lip=expf(-sq((d-13.5f)/1.65f));
    V caustic=scatter*(lip*.41f+.26f*expf(-sq((d-4)/3)))*(.52f+.47f*exposure);
    return lit+(panel*(f+.38f*edge)+caustic)*l.sky;
}
float aces(float x){
    return sat((x*(2.51f*x+.03f))/(x*(2.43f*x+.59f)+.14f));
}
V radiance(int scene,Hit hit,P pixel,float grain,float brush){
    auto [id,w,n]=hit;
    P p=local(id,w.xy);
    Light l=illuminate(scene,hit,p);
    float x=pixel.x/512,y=pixel.y/512;
    float pool=expf(-.82f*(sq(x+.5f)+sq(y+.68f)));
    if(id==Floor){
        V dark[]={V{.0052f,.025f,.034f},V{.897f,.76f,.574f},V{.0087f,.0122f,.015f}};
        V light[]={V{.0115f,.083f,.108f},V{2.22f,1.84f,1.32f},V{.016f,.027f,.036f}};
        V base=mix(dark[scene],light[scene],pool);
        float texture=scene==0?.038f*brush+.028f*grain:scene==1?.044f*grain:.031f*grain;
        return base*((.72f*l.key+.28f*l.sky)*(1+texture)+l.bounce);
    }
    V key=unit(V{-.57f,-.76f,1}),fill=unit(V{.93f,.28f,.57f});
    float nv=sat(dot(n,view));
    V r=2*nv*n-view;
    if(id==Jade || id==Petrol)return glass(id,p,w,n,r,l)*(1+.018f*grain);
    float nl=sat(dot(n,key)),nf=sat(dot(n,fill));
    float facing=sat(n.z);
    V panels=studio(r,w,.23f);
    V irradiance=V{1,.974f,.942f}*nl*l.key*(.239f+.97f*pool)
        +V{.251f,.274f,.306f}*(.56f+facing*.44f+nf*.56f)*l.sky+l.bounce;
    bool gold=id==Spine||id==LinkGold||id==Inlay;
    if(gold){
        float u=id==Spine?p.y/270:id==Inlay?(p.x-137)/25:(p.x+p.y)/211;
        float across=id==Spine?p.x/31:id==Inlay?(p.y+137)/23:p.y/155;
        // Brushed champagne brass with a broad reflected key and soft negative fill.
        float sweep=.39f+.64f*expf(-sq((u+.57f+.19f*across)/.39f))
                        +.44f*expf(-sq((u-.81f)/.31f))-.17f*across;
        V reflected=V{.87f,.94f,1}*(.09f+.23f*nf)+panels*1.69f+sweep*facing*l.key;
        V spec=ggx(n,key,alloy,.43f)*.4f*l.key;
        V sheen=alloy*reflected+spec;
        return sheen*(1+.053f*brush+.038f*grain)*(.24f+.76f*l.sky);
    }
    if(id==Slate||id==Bezel||id==Dial){
        float rad=length(p);
        V tint=id==Slate?V{.012f,.027f,.036f}:id==Dial?V{.005f,.032f,.044f}:petrol;
        float planar=1+.54f*sm(.4f,-.23f,x+y);
        float cut=brush;
        if(id==Bezel||id==Dial){
            float az=(p.x+p.y)*.707f/max(1.f,rad);
            planar=id==Bezel?.57f+1.17f*sq(az):.85f+.21f*sq(az);
            cut=noise(int(rad*1.31f),58);
        }
        V base=tint*irradiance*planar;
        if(id==Slate){
            float sweep=sm(-.51f,-.93f,x+.68f*y);
            base*=.71f+.39f*sweep;
            base+=V{.008f,.048f,.074f}*sm(15,0,-wing(id,p))*(.44f+.56f*facing);
            base+=V{.002f,.011f,.014f}*sm(.5f,-.85f,x+.42f*y);
        }
        float gain=id==Dial?.024f:id==Bezel?.46f:.51f;
        V rim=panels*V{.41f,.79f,1}*gain*l.sky;
        V spec=ggx(n,key,tint,.36f)*.31f*l.key;
        return (base+rim+spec)*(1+.05f*cut+.038f*grain);
    }
    V base=bone*irradiance;
    V spec=ggx(n,key,V{.036f,.036f,.036f},.43f)*l.key;
    return (base*(.73f+.27f*facing)+spec+panels*.54f*l.sky)*(1+.039f*grain);
}

CGColorSpaceRef space;
CGImageRef save(CGContextRef c,const char* path){
    CGImageRef image=CGBitmapContextCreateImage(c);
    NSURL *url=[NSURL fileURLWithPath:[NSString stringWithUTF8String:path]];
    CGImageDestinationRef dest=CGImageDestinationCreateWithURL((__bridge CFURLRef)url,CFSTR("public.png"),1,NULL);
    CGImageDestinationAddImage(dest,image,NULL);
    if(!CGImageDestinationFinalize(dest))abort();
    CFRelease(dest);CGContextRelease(c);
    return image;
}
CGContextRef canvas(int w,int h){
    return CGBitmapContextCreate(nullptr,w,h,8,w*4,space,kCGImageAlphaNoneSkipLast);
}
unsigned char encode(float c,float dither){
    float s=c<.0031308f?12.92f*c:1.055f*powf(c,1/2.4f)-.055f;
    return (unsigned char)clamp(255*s+dither+.5f,0.f,255.f);
}
// Threshold the supersampled geometry at 50% coverage, excluding the floor.
// Contrast is the ratio between mean linear luminances, with a 0.05 offset.
void audit(const unsigned char *data,const unsigned char *coverage,int size){
    int left=size,right=-1,top=size,bottom=-1;
    double sum[2]={},count[2]={};
    auto linear=[](float s){s/=255;return s<=.04045f?s/12.92f:powf((s+.055f)/1.055f,2.4f);};
    for(int y=0;y<size;y++)for(int x=0;x<size;x++){
        int i=y*size+x;
        auto rgb=data+4*i;
        int fg=coverage[i];
        if(fg){
            left=min(left,x);right=max(right,x);top=min(top,y);bottom=max(bottom,y);
        }
        sum[fg]+=.2126*linear(rgb[0])+.7152*linear(rgb[1])+.0722*linear(rgb[2]);
        count[fg]++;
    }
    float width=100.f*(right-left+1)/size,height=100.f*(bottom-top+1)/size;
    float dx=(left+right+1-size)*.5f,dy=(top+bottom+1-size)*.5f;
    double bg=sum[0]/count[0],fg=sum[1]/count[1];
    fprintf(stderr,"bounds (%d,%d)-(%d,%d), %.2f%% x %.2f%%, offset %.1f,%.1f px, Y fg/bg %.4f/%.4f, contrast %.2f:1\n",
            left,top,right,bottom,width,height,dx,dy,fg,bg,(max(fg,bg)+.05)/(min(fg,bg)+.05));
    if(left<=0||top<=0||right>=size-1||bottom>=size-1)abort();
    if(size==1024 && (min(width,height)<62||max(width,height)>68||
                       fabsf(dx)>1||fabsf(dy)>1))abort();
}
CGImageRef render(int scene,int size,int samples){
    precompute(scene);
    auto coverage=new unsigned char[size*size];
    CGContextRef c=canvas(size,size);
    auto data=(unsigned char*)CGBitmapContextGetData(c);
    dispatch_apply(size,dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^(size_t row){
        int y=int(row);
        for(int x=0;x<size;x++){
            float grain=noise(x,y)+noise(x+1700,y),brush=mix(noise(x/21,y),noise(x/21+1,y),float(x%21)/21)+noise(x/71,y)*.48f;
            int hits=0;
            V sum={0,0,0};
            for(int j=0;j<samples;j++)for(int i=0;i<samples;i++){
                P pixel=(P{float(x),float(y)}+(P{float(i),float(j)}+.5f)/samples)*(1024.f/size)-512;
                Hit h=trace(scene,pixel);
                hits+=h.id!=Floor;
                sum+=radiance(scene,h,pixel,grain,brush);
            }
            coverage[row*size+x]=2*hits>=samples*samples;
            V linear=sum/float(samples*samples);
            float d=noise(x,y+3241);
            auto out=data+4*(row*size+x);
            for(int k=0;k<3;k++)out[k]=encode(aces(linear[k]),d);
        }
    });
    audit(data,coverage,size);
    delete[] coverage;
    char name[96];
    snprintf(name,sizeof(name),size==1024?"icon-v3-%c.png":"_gen/test-%c.png",'a'+scene);
    return save(c,name);
}
void board(CGImageRef* icons);
int main(int argc,char**){@autoreleasepool{
    auto start=chrono::steady_clock::now();
    space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    bool draft=argc>1;
    CGImageRef icons[3];
    for(int scene=0;scene<3;scene++){
        icons[scene]=render(scene,draft?512:1024,draft?2:4);
        fprintf(stderr,"%c complete, cumulative %.3fs\n",'A'+scene,chrono::duration<double>(chrono::steady_clock::now()-start).count());
    }
    if(!draft)board(icons);
    for(auto icon:icons)CGImageRelease(icon);
    CGColorSpaceRelease(space);
}}

// Board coordinates are specified in pixels from the top edge.
static CGColorRef rgb(unsigned hex,float alpha=1){
    CGFloat comps[]={((hex>>16)&255)/255.,((hex>>8)&255)/255.,(hex&255)/255.,alpha};
    return CGColorCreate(space,comps);
}
static void label(CGContextRef c,NSString *s,float x,float y,float size,
                  unsigned color,int align=0,bool serif=false,float weight=.23f,float tracking=0){
    NSFont *font=serif?[NSFont fontWithName:@"SourceSerif4-Semibold" size:size]:
                      [NSFont systemFontOfSize:size weight:weight];
    CGColorRef ink=rgb(color);
    NSDictionary *attrs=@{(__bridge NSString*)kCTFontAttributeName:font,
                          (__bridge NSString*)kCTForegroundColorAttributeName:(__bridge id)ink,
                          (__bridge NSString*)kCTKernAttributeName:@(tracking)};
    NSAttributedString *string=[[NSAttributedString alloc] initWithString:s attributes:attrs];
    CTLineRef line=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)string);
    CGFloat width=CTLineGetTypographicBounds(line,nullptr,nullptr,nullptr);
    CGContextSetTextPosition(c,x-width*.5*align,960-y);
    CTLineDraw(line,c);
    CFRelease(line);CGColorRelease(ink);
}
static void swatch(CGContextRef c,CGImageRef image,int cx,int top,int side){
    // Four continuous corners, with curvature easing out along the edges.
    CGContextSaveGState(c);
    CGContextTranslateCTM(c,cx-side*.5,960-top-side);
    CGContextScaleCTM(c,side,side);
    CGMutablePathRef mask=CGPathCreateMutable();
    CGPathMoveToPoint(mask,nullptr,.5,0);
    CGAffineTransform t=CGAffineTransformIdentity;
    for(int i=0;i<4;i++){
        CGPathAddLineToPoint(mask,&t,.636,0);
        CGPathAddCurveToPoint(mask,&t,.794,0,.862,.012,.922,.071);
        CGPathAddCurveToPoint(mask,&t,.987,.134,1,.197,1,.364);
        CGPathAddLineToPoint(mask,&t,1,.5);
        t=CGAffineTransformConcat(t,CGAffineTransformMake(0,1,-1,0,1,0));
    }
    CGPathCloseSubpath(mask);
    CGColorRef shadow=rgb(0x081923,.17f);
    CGContextSaveGState(c);
    CGContextSetShadowWithColor(c,CGSizeMake(0,side>100?-5:-1),side>100?13:3,shadow);
    CGContextSetFillColorWithColor(c,shadow);
    CGContextAddPath(c,mask);
    CGContextFillPath(c);
    CGContextRestoreGState(c);
    CGContextAddPath(c,mask);
    CGContextClip(c);
    CGContextSetInterpolationQuality(c,kCGInterpolationHigh);
    CGContextDrawImage(c,CGRectMake(0,0,1,1),image);
    CGPathRelease(mask);CGColorRelease(shadow);
    CGContextRestoreGState(c);
}
static void wallpaper(CGContextRef c,int top,bool dark){
    const int width=1434,height=182;
    CGContextRef paper=canvas(width,height);
    auto data=(unsigned char*)CGBitmapContextGetData(paper);
    for(int j=0;j<height;j++)for(int i=0;i<width;i++){
        float x=float(i)/width,y=float(j)/height;
        float t=y-.66f*sinf(5.3f*x+.53f)+.23f*x;
        float s=y-1.09f+1.28f*cosf(4*x+.4f);
        float a=.5f+.43f*cosf(5*x+y);
        V base=dark?mix(V{17,36,57},V{41,93,111},a):
                    mix(V{163,202,224},V{226,241,239},a);
        V fold=dark?mix(V{9,21,41},V{57,111,126},expf(-sq((t-.8f)*1.7f))):
                    mix(V{154,197,214},V{235,247,249},expf(-sq((t-.86f)*1.81f)));
        base=mix(base,fold,sm(.71f,.74f,t));
        base+=expf(-sq((t-.733f)*37))*9;
        float f=expf(-sq((s+.82f)*2.2f));
        V curl=dark?mix(V{11,30,47},V{37,88,102},f):
                    mix(V{178,219,215},V{243,245,229},f);
        base=mix(base,curl,sm(-.95f,-.98f,s));
        base+=expf(-sq((s+.97f)*32))*6;
        float d=noise(i,j);
        for(int k=0;k<3;k++)data[4*(j*width+i)+k]=(unsigned char)clamp(base[k]+.5f+d,0.f,255.f);
    }
    CGRect bounds=CGRectMake(298,960-top-height,width,height);
    CGPathRef clip=CGPathCreateWithRoundedRect(bounds,24,24,nullptr);
    CGImageRef surface=CGBitmapContextCreateImage(paper);
    CGContextSaveGState(c);CGContextAddPath(c,clip);CGContextClip(c);
    CGContextDrawImage(c,bounds,surface);
    CGContextRestoreGState(c);
    CGImageRelease(surface);CGPathRelease(clip);CGContextRelease(paper);
}
void board(CGImageRef *icons){
    CTFontManagerRegisterFontsForURL((__bridge CFURLRef)[NSURL fileURLWithPath:@"_gen/SourceSerif4-Semibold.otf"],kCTFontManagerScopeProcess,nullptr);
    CGContextRef c=canvas(1800,960);
    CGContextSetShouldSmoothFonts(c,false);
    CGColorRef paper=rgb(0xf8f8f5),line=rgb(0xd4dad7);
    constexpr unsigned ink=0x142c33,sub=0x596d72,accent=0x096475;
    CGContextSetFillColorWithColor(c,paper);
    CGContextFillRect(c,CGRectMake(0,0,1800,960));
    CGContextSetFillColorWithColor(c,line);
    CGContextFillRect(c,CGRectMake(68,844,1664,1));
    label(c,@"Billstead",68,82,53,ink,0,true,0,-1.6);
    label(c,@"App icon studies",1732,75,24,sub,2,false,.18f,-.5);
    NSString *names[]={@"Ledger Monolith",@"Signet Seal",@"Optical Fan"};
    int xs[]={537,1015,1493};
    for(int i=0;i<3;i++){
        int x=xs[i];
        swatch(c,icons[i],x,161,220);
        label(c,[NSString stringWithFormat:@"V3  OPTION %c",'A'+i],x,423,14,accent,1,false,.4f,1.55f);
        label(c,names[i],x,462,30,ink,1,true,0,-.5f);
    }
    label(c,@"App icon",68,266,22,ink,0,false,.3f,-.5f);
    label(c,@"220 × 220 px",68,298,17,sub,0,false,.06f);
    for(int i=0;i<2;i++){
        int y=511+i*204;
        wallpaper(c,y,i);
        label(c,i?@"Dark wallpaper":@"Light wallpaper",68,y+86,22,ink,0,false,.3f,-.5f);
        label(c,@"60 × 60 px",68,y+118,17,sub,0,false,.06f);
        for(int k=0;k<3;k++){
            swatch(c,icons[k],xs[k],y+51,60);
            label(c,@"Billstead",xs[k],y+131,13,i?0xffffff:0x10252b,1,false,.23f,-.12f);
        }
    }
    CGColorRelease(paper);CGColorRelease(line);
    CGImageRelease(save(c,"icon-comparison-v3.png"));
}
