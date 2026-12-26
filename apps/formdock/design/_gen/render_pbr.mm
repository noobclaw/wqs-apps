// Run from _gen. Optional arguments: preview resolution, then a single option a/b/c.
// clang++ -O3 -ffast-math -std=c++17 -framework Accelerate -framework AppKit render_pbr.mm -o render_pbr
#import <AppKit/AppKit.h>
#import <Accelerate/Accelerate.h>
#include <algorithm>
#include <cmath>
#include <vector>
using namespace std;
using V = float __attribute__((ext_vector_type(3)));
using P = float __attribute__((ext_vector_type(2)));
static inline float dot(V a,V b){return a.x*b.x+a.y*b.y+a.z*b.z;}
static inline float dot(P a,P b){return a.x*b.x+a.y*b.y;}
static inline float len(P a){return sqrtf(dot(a,a));}
static inline V unit(V a){return a/sqrtf(max(dot(a,a),1e-14f));}
static inline float sat(float x){return min(1.f,max(0.f,x));}
static inline float sq(float x){return x*x;}
static inline float smooth(float a,float b,float x){float t=sat((x-a)/(b-a));return t*t*(3-2*t);}
static inline float noise(int x,int y){
    unsigned h=(unsigned)x*0x9e3779b1u+(unsigned)y*0x85ebca6bu;
    h=(h^(h>>16))*0x7feb352du; h=(h^(h>>15))*0x846ca68bu;
    return (h^(h>>16))*(1.f/4294967296.f)-.5f;
}
static inline float brush(float x,float y){
    int i=floorf(x),j=floorf(y);float f=smooth(0,1,x-i),g=smooth(0,1,y-j);
    return (1-g)*((1-f)*noise(i,j)+f*noise(i+1,j))+g*((1-f)*noise(i,j+1)+f*noise(i+1,j+1));
}
static inline float join(float a,float b,float r=.016f){
    float h=max(0.f,r-fabsf(a-b));return max(a,b)+.25f*h*h/r;
}
static inline float slab(float d,float z,float lo,float hi,float cut=.025f){
    float v=max(lo-z,z-hi);
    return join(join(d,v),(.70710678f)*(d+v+cut),.018f);
}
static inline float oct(P p){return max(max(fabsf(p.x),fabsf(p.y)),.70710678f*(fabsf(p.x)+fabsf(p.y)));}
static inline float capsule(P p,P a,P b){P e=b-a;return len(p-a-e*sat(dot(p-a,e)/dot(e,e)));}
enum Mat {Gold,LightGold,Graphite,Silver,Black,Ivory,Titanium,Smoke,Amber};
struct Hit {float d;Mat m;
    inline void add(float v,Mat k){if(v<d){d=v;m=k;}}
};
// Object-space spindle axis is +Y. The nib crown carries two symmetrical bevel lands.
static inline Hit nib(V p){
    float x=fabsf(p.x),y=p.y,z=p.z,r=len(p.xz);
    float base=.555f+.043f*(y+.9f);
    Hit h{slab(r-base,y,-1.06f,-.56f,.05f),Graphite};
    h.add(slab(r-.594f,y,-.66f,-.525f,.024f),Black);
    h.add(slab(r-.598f,y,-.565f,-.53f,.009f),Silver);
    h.add(slab(r-.577f,y,-.716f,-.673f,.008f),LightGold);
    h.add(slab(r-.559f,y,-1.039f,-.991f,.012f),Silver);
    h.add(slab(r-.541f,y,-1.116f,-1.045f,.022f),Black);
    float t=max(y-.32f,0.f);
    float w=min(.765f+.33f*min(y-.32f,0.f),.765f-.91f*t+.235f*t*t);
    float edge=(x-w)*.84f;
    float profile=.405f-.104f*(y+.5f)-.37f*x*x-.067f*x;
    float face=(z-profile)*.88f;
    float body=join(join(edge,y-1.545f),-.61f-y);
    float top=join(face,(face+.72f*edge+.089f)*.81f);
    float d=join(join(body,top),-face-.174f);
    d=join(d,(body+face+.043f)*.707f);
    d=join(d,(body-face-.143f)*.707f);
    // Subtract a reamed breather bore and the through-cut capillary.
    float hole=len(P{x,y-.395f})-.101f;
    d=join(d,-hole,.021f);
    d=join(d,-(hole-face-.024f)*.707f);
    float slit=max(x-.012f,.395f-y);
    d=join(d,-slit,.014f);
    h.add(d,face<-.125f?Graphite:Gold);
    return h;
}
static inline Hit signet(V p){
    float o=oct(p.xy),r=len(p.xy),z=p.z;
    Hit h{slab(o-1.048f,z,-.235f,-.025f,.047f),Graphite};
    h.add(slab(o-1.059f,z,-.154f,-.112f,.012f),LightGold);
    h.add(slab(max(o-1.075f,.877f-r),z,-.079f,.167f,.054f),Gold);
    h.add(slab(max(r-.94f,.789f-r),z,-.048f,.135f,.028f),Black);
    h.add(slab(max(r-.838f,.802f-r),z,.098f,.163f,.011f),LightGold);
    h.add(slab(r-.81f,z,-.077f,.112f,.031f),Graphite);
    h.add(slab(r-.796f,z,.112f,.208f-.044f*r*r,.049f),Smoke);
    // V-shaped die with a split point and contrasting ceramic inlays.
    float x=fabsf(p.x),y=p.y;
    float side=.8575f*x-.5145f*(y+.611f);
    float cut=.828f*(y+.031f)-.56f*x;
    float outline=max(max(side,cut),max(y-.361f,x-.542f));
    float v=slab(outline,z,.168f,.332f,.042f);
    float bore=len(P{x,y+.21f})-.048f;
    v=join(v,-min(bore,max(x-.009f,y+.21f)),.014f);
    h.add(v,Gold);
    float inset=max(max(side+.102f,cut+.062f),max(y-.284f,.09f-x));
    h.add(slab(inset,z,.319f,.35f,.011f),Ivory);
    return h;
}
// Half-space cuts for the crown, girdle and pavilion of the central stone.
static inline float stone(V p){
    float x=fabsf(p.x),y=p.y+.154f,z=p.z;
    float a=.769f*x+.639f*y-.422f,b=.854f*x-.52f*y-.464f;
    float d=max(a,b);
    float crown=max(.72f*a+.694f*(z-.134f),.83f*b+.558f*(z-.134f));
    crown=max(crown,max(.905f*x+.425f*(z-.146f)-.444f,.82f*fabsf(y-.035f)+.572f*z-.683f));
    return join(join(d,crown,.014f),max(z-.401f,.55f*d-.835f*(z+.064f)),.014f);
}
static inline Hit caliper(V p){
    float x=fabsf(p.x),y=p.y,z=p.z;
    float r=len(P{x,y-.84f});
    bool left=p.x<0;
    float u=.70710678f*(x+y),v=.70710678f*(x-y);
    float arm=max(max(u-.813f,.443f-u),max(-v-.62f,v-.933f));
    float claw=max(max(v-.963f,.698f-v),max(u-.689f,-.403f-u));
    float joint=max(min(arm,claw),x-1.096f);
    float tip=max(max(v-.942f,.776f-v),max(u+.353f,-.502f-u));
    float front=left?.211f:.183f;
    Hit h{slab(joint,z,-.111f,front,.046f),left?Titanium:Ivory};
    h.add(slab(tip,z,-.066f,front-.009f,.019f),LightGold);
    float slot=capsule(P{u,v},P{.63f,-.207f},P{.63f,.479f});
    h.add(slab(slot-.061f,z,front-.018f,front+.028f,.014f),Graphite);
    h.add(slab(slot-.023f,z,front+.017f,front+.035f,.005f),left?Silver:LightGold);
    h.add(slab(r-.292f,z,-.147f,.263f,.039f),Black);
    h.add(slab(r-.245f,z,.207f,.31f,.025f),Titanium);
    h.add(slab(r-.176f,z,.288f,.353f,.019f),Gold);
    h.add(slab(r-.112f,z,.338f,.368f,.012f),Graphite);
    h.add(slab(oct(P{x,y-.84f})-.066f,z,.36f,.39f,.009f),Silver);
    h.add(stone(p),Amber);
    return h;
}
template<int K> static inline Hit scene(V p){
    if constexpr(K==0)return nib(p);
    if constexpr(K==1)return signet(p);
    return caliper(p);
}
template<int K> static inline V local(V p){
    if constexpr(K==0)p.xy=P{.70710678f*(p.x-p.y),.70710678f*(p.x+p.y)};
    constexpr float s=K==0?.36f:K==1?.195f:.11f;
    float c=sqrtf(1-s*s);
    return V{p.x,c*p.y+s*p.z,c*p.z-s*p.y};
}
template<int K> static inline V world(V p){
    constexpr float s=K==0?.36f:K==1?.195f:.11f;
    float c=sqrtf(1-s*s);
    V q={p.x,c*p.y-s*p.z,c*p.z+s*p.y};
    if constexpr(K==0)q.xy=P{.70710678f*(q.x+q.y),.70710678f*(q.y-q.x)};
    return q;
}
template<int K> static inline Hit trace(P uv,V &p){
    V dir=local<K>(V{0,0,-1});
    p=local<K>(V{uv.x,uv.y,1.32});
    for(int i=0;i<100 && p.z>-1.14f;i++){
        Hit h=scene<K>(p);
        if(h.d<.00012f)return h;
        p+=dir*(h.d*.86f);
    }
    return {10,Black};
}
template<int K> static inline V surfaceNormal(V p){
    const V x={.00023,0,0},y=x.zxy,z=x.yzx;
    return unit(V{scene<K>(p+x).d-scene<K>(p-x).d,scene<K>(p+y).d-scene<K>(p-y).d,scene<K>(p+z).d-scene<K>(p-z).d});
}
template<int K> static inline float ao(V p,V n){
    float d=.012f,w=.29f,occ=0;
    for(int i=0;i<6;i++,d*=2.25f,w*=.87f)
        occ+=w*sat(1-scene<K>(p+d*n).d/d);
    return sat(1-occ);
}
template<int K> static inline float visibility(V p,V l){
    float t=.009f,k=1;
    for(int i=0;i<20 && t<1.42f;i++){
        float d=scene<K>(p+t*l).d;
        k=min(k,3.5f*d/t);if(k<.01f)return 0;
        t+=max(.007f,d*.86f);
    }
    return sat(k);
}
static inline V reflect(V i,V n){return i-2*dot(i,n)*n;}
static inline V refract(V i,V n,float eta){
    float a=-dot(i,n),k=1-eta*eta*(1-a*a);
    return k<0?V{0,0,0}:eta*i+(eta*a-sqrtf(k))*n;
}
static inline V fresnel(V f,float c){float x=1-sat(c);return f+(1-f)*(sq(sq(x))*x);}
// Analytically blurred rectangular emitters in a black studio. The lateral
// softboxes are elongated across the brushing direction.
static inline V studio(V r,V p,float ax,float ay){
    r=unit(r+p*.225f);
    float u=.921f*r.x+.39f*r.y,v=-.39f*r.x+.921f*r.y;
    auto panel=[&](float x,float y,float w,float h){
        return smooth(w+ax,w-ax,fabsf(u-x))*smooth(h+ay,h-ay,fabsf(v-y));
    };
    float gate=smooth(-.42f,.18f,r.z);
    float soft=gate*(panel(-.39f,.31f,.174f,.78f)*1.6f+panel(.43f,.09f,.068f,.65f)*1.13f
        +panel(-.079f,.71f,.46f,.123f)*2.1f+.35f*panel(.1f,.3f,.49f,.41f));
    float rim=2.1f*smooth(.78f,.976f,fabsf(r.x))+.92f*smooth(.74f,.98f,-r.y)
             +1.66f*smooth(.61f,.99f,r.y);
    float floor=.045f+.099f*(r.y+1)+.146f*sat(-r.x);
    return V{1,.98,.949}*(soft+floor)+V{.83,.922,1}*rim;
}
static inline V gemstone(V p,V d,V n){
    V ray=refract(d,n,1/1.56f);
    float length=0;V sum={0,0,0};float power=1;
    for(int bounce=0;bounce<5;bounce++){
        p+=ray*.002f;
        for(int j=0;j<48;j++){
            float t=-stone(p);
            if(t<.0002f)break;
            p+=ray*t;length+=t;
        }
        V m=-surfaceNormal<2>(p);
        V out=refract(ray,m,1.56f);
        if(dot(out,out)>.5f){
            V light=studio(world<2>(out),world<2>(p),.052f,.063f);
            light+=.075f+1.8f*sq(sat(dot(out,unit(V{-.52f,.54f,-.72f}))));
            V absorption={expf(-.24f*length),expf(-1.73f*length),expf(-8.f*length)};
            sum+=power*absorption*light*V{1.96,1.02,.22};
            power*=.145f;
            if(power<.025f)break;
        }
        ray=reflect(ray,m);
    }
    return sum+V{.18,.051,.002};
}
template<int K> static inline V shade(V p,Mat m){
    V n=surfaceNormal<K>(p),N=world<K>(n),q=world<K>(p);
    V view={0,0,1},key=unit(V{-.58,.76,.73});
    float nv=sat(N.z),occ=ao<K>(p,n);
    float lit=sat(dot(N,key))*visibility<K>(p+.002f*n,local<K>(key));
    V r=reflect(-view,N);
    if(m==Amber||m==Smoke){
        float f=.042f+.958f*powf(1-nv,5);
        V a=studio(r,q,.04f,.065f)*f;
        if(m==Amber)return (a+gemstone(p,local<K>(-view),n)*(1-f))*occ;
        V ray=refract(local<K>(-view),n,.64f);
        V bottom=p+ray*((.112f-p.z)/ray.z);
        V base=V{.024,.038,.053}*(.26f+sat(.87f-bottom.y-bottom.x*.67f));
        return occ*(a*.81f+base*ao<K>(bottom,V{0,0,1}));
    }
    float u=p.x,v=p.y;
    if(K==0 && p.y<-.516f)swap(u,v);
    if(K==1){u=.916f*p.x+.401f*p.y;v=.916f*p.y-.401f*p.x;}
    if(K==2){u=.707f*(fabsf(p.x)+p.y);v=.707f*(fabsf(p.x)-p.y);}
    float grain=brush(u*462,v*5)+.45f*brush(u*733,v*22);
    V F={.92,.562,.182},albedo={.045,.024,.005};
    float ax=.245f,ay=.119f,texture=.18f;
    switch(m){
        case LightGold:F=V{.98,.724,.368};ax=.116f;ay=.075f;break;
        case Graphite:F=V{.079,.09,.109};albedo=V{.012,.015,.021};texture=.09f;break;
        case Black:F=V{.034,.042,.056};albedo=V{.005,.007,.009};ax=.17f;break;
        case Silver:F=V{.75,.806,.887};ax=.085f;ay=.052f;break;
        case Titanium:F=V{.428,.516,.62};albedo=V{.06,.066,.073};texture=.145f;break;
        case Ivory:F=V{.048,.047,.042};albedo=V{.93,.851,.666};texture=.02f;break;
        default:break;
    }
    if(nv<.969f){ax*=.49f;ay*=.59f;}
    r.x+=grain*texture*.17f;
    V spec=studio(r,q,ax,ay)*fresnel(F,nv)*(.53f+.41f*lit);
    V diff=albedo*(.24f+.95f*lit+.113f*N.y);
    return (spec+diff)*(1+grain*texture)*occ*occ;
}
static inline float transfer(float x){
    x=sat((x*(2.51f*x+.03f))/(x*(2.43f*x+.59f)+.14f));
    return x<.0031308f?12.92f*x:1.055f*powf(x,1/2.4f)-.055f;
}
static void save(const char*name,int w,const vector<unsigned char>& rgb){
    CGColorSpaceRef cs=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGDataProviderRef dp=CGDataProviderCreateWithData(nullptr,rgb.data(),rgb.size(),nullptr);
    CGImageRef cg=CGImageCreate(w,w,8,24,3*w,cs,kCGImageAlphaNone,dp,nullptr,false,kCGRenderingIntentDefault);
    NSURL *url=[NSURL fileURLWithPath:[NSString stringWithUTF8String:name]];
    CGImageDestinationRef dest=CGImageDestinationCreateWithURL((__bridge CFURLRef)url,CFSTR("public.png"),1,nullptr);
    CGImageDestinationAddImage(dest,cg,nullptr);
    if(!CGImageDestinationFinalize(dest))abort();
    CFRelease(dest);CGImageRelease(cg);CGDataProviderRelease(dp);CGColorSpaceRelease(cs);
}
struct Bounds{
    int x0=100000,y0=100000,x1=-1,y1=-1;
    void include(int x,int y){x0=min(x0,x);y0=min(y0,y);x1=max(x1,x);y1=max(y1,y);}
    int width(){return x1-x0+1;} int height(){return y1-y0+1;}
};
static Bounds bounds(const vector<unsigned char>&mask,int w){
    Bounds b;
    for(int i=0;i<w*w;i++)if(mask[i])b.include(i%w,i/w);
    return b;
}
template<int K> void render(int W){
    // Orthographic fitting pass measures all four silhouette extrema before shading.
    int M=W==1024?2048:768;
    vector<unsigned char> mask(M*M);
    auto a=mask.data();
    dispatch_apply(M,DISPATCH_APPLY_AUTO,^(size_t y){
        for(int x=0;x<M;x++){
            V p;P uv=P{x+.5f-M*.5f,M*.5f-y-.5f}*(3.4f/M);
            a[y*M+x]=trace<K>(uv,p).d<.001f;
        }
    });
    auto b=bounds(mask,M);
    P center=P{b.x0+b.x1+1.f-M,M-1.f-b.y0-b.y1}*(1.7f/M);
    float scale=3.4f/M*max(b.width(),b.height())/(W*.648f);
    // Integrate the projected visibility of the area key over a soft penumbra.
    vector<unsigned char> shadow(W*W),scratch(W*W);
    auto shadowMap=shadow.data();
    dispatch_apply(W,DISPATCH_APPLY_AUTO,^(size_t y){
        for(int x=0;x<W;x++){
            P uv=center+scale*P{x+.5f-W*.5f,W*.5f-y-.5f};
            V ground=local<K>(V{uv.x,uv.y,K==0?-.97f:K==1?-.44f:-.31f});
            float key=visibility<K>(ground,local<K>(unit(V{-.245,.331,1})));
            float amb=ao<K>(ground,local<K>(V{0,0,1}));
            float light=(K==1?.73f+.27f*key:.52f+.48f*key)*(.59f+.41f*amb);
            shadowMap[y*W+x]=lroundf(255*light);
        }
    });
    vImage_Buffer src={shadowMap,size_t(W),size_t(W),size_t(W)},dst=src;
    dst.data=scratch.data();
    unsigned k=2*int(W*(K==1?.013f:.025f))+1;
    for(int i=0;i<4;i++){
        if(vImageBoxConvolve_Planar8(&src,&dst,nullptr,0,0,k,k,255,kvImageEdgeExtend))abort();
        swap(src,dst);
    }
    int ss=W==1024?4:2;
    vector<unsigned char> rgb(W*W*3),coverage(W*W);
    auto pixels=rgb.data(),cov=coverage.data();
    V bg0=K==0?V{17,21,27}:K==1?V{229,224,212}:V{24,21,18};
    V bg1=K==0?V{31,38,48}:K==1?V{246,244,238}:V{43,37,30};
    dispatch_apply(W,DISPATCH_APPLY_AUTO,^(size_t y){
        for(int x=0;x<W;x++){
            P screen=P{x+.5f-W*.5f,W*.5f-y-.5f};
            P uv=center+scale*screen;
            P fall=screen/W-P{-.226,.283};
            V bg=bg0+(bg1-bg0)*expf(-3.75f*dot(fall,fall));
            bg+=noise(x,y)*(K==1?1.15f:2.18f);
            V color={0,0,0};int hits=0;
            for(int j=0;j<ss;j++)for(int i=0;i<ss;i++){
                V p;P st=uv+scale*(P{i+.5f,j+.5f}/ss-.5f);
                Hit h=trace<K>(st,p);
                if(h.d>.001f)continue;
                hits++;color+=shade<K>(p,h.m);
            }
            bg*=shadowMap[y*W+x]/255.f;
            if(hits){
                color/=float(hits);
                color=V{transfer(color.x),transfer(color.y),transfer(color.z)}*255;
                bg+=(color-bg)*(float(hits)/(ss*ss));
            }
            int k=y*W+x;
            cov[k]=hits;
            for(int i=0;i<3;i++)pixels[k*3+i]=min(255.f,max(0.f,bg[i]+.5f));
        }
    });
    b=bounds(coverage,W);
    fprintf(stderr,"%c %dx%d  box [%d,%d]-[%d,%d] %dx%d (%.2f%% x %.2f%%), center delta (%+.2f,%+.2f) px\n",
        'a'+K,W,W,b.x0,b.y0,b.x1,b.y1,b.width(),b.height(),100.*b.width()/W,100.*b.height()/W,
        .5*(b.x0+b.x1+1-W),.5*(b.y0+b.y1+1-W));
    char name[80];snprintf(name,sizeof name,W==1024?"../icon-option-%c.png":"proof-%c.png",'a'+K);
    save(name,W,rgb);
}
int main(int argc,char **argv){@autoreleasepool{
    int w=argc>1?atoi(argv[1]):1024;
    char variant=argc>2?argv[2][0]:0;
    if(!variant || variant=='a')render<0>(w);
    if(!variant || variant=='b')render<1>(w);
    if(!variant || variant=='c')render<2>(w);
}return 0;}
