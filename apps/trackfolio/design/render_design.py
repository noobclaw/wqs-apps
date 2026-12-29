#!/usr/bin/env python3
"""Rebuild TrackFolio's five boards with Python 3.9+, Pillow, macOS fonts and Clang.

All geometry, terrain, graphs and symbols are procedural. The embedded CPU renderer
is compiled into a private temporary directory here, then discarded. No downloads.
"""
import os
import subprocess
import tempfile
from functools import lru_cache
from math import cos, sin, pi, tau, sqrt, hypot, exp
from pathlib import Path
from struct import Struct

from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageStat

ROOT = Path(__file__).resolve().parent
RESAMPLE = Image.Resampling.LANCZOS

# Orthographic studio renderer. Triangle BVH with interpolated normals,
# stratified softbox shadows, ambient occlusion and a brushed metal light rig.
ENGINE = r"""
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <vector>
#include <thread>
#include <atomic>
#include <cstdint>
using namespace std;
using U=unsigned char;
constexpr double PI=3.141592653589793;
struct V {
    float x,y,z;
    float operator[](int i)const{return i==0?x:i==1?y:z;}
    V operator+(V b)const{return {x+b.x,y+b.y,z+b.z};}
    V operator-(V b)const{return {x-b.x,y-b.y,z-b.z};}
    V operator*(float a)const{return {x*a,y*a,z*a};}
    V operator*(V b)const{return {x*b.x,y*b.y,z*b.z};}
    float dot(V b)const{return x*b.x+y*b.y+z*b.z;}
    V cross(V b)const{return {y*b.z-z*b.y,z*b.x-x*b.z,x*b.y-y*b.x};}
    V unit()const{return *this*(1/sqrtf(max(1e-18f,dot(*this))));}
};
V white{1,1,1};
V mix(V a,V b,float t){return a+(b-a)*t;}
V low(V a,V b){return {min(a.x,b.x),min(a.y,b.y),min(a.z,b.z)};}
V high(V a,V b){return {max(a.x,b.x),max(a.y,b.y),max(a.z,b.z)};}
float sat(float a){return clamp(a,0.f,1.f);}
struct Tri{V a,b,c,n,m,l,k;float metal;};
struct Node{V lo,hi;int begin,end,child;};
vector<Tri> mesh;
vector<Node> tree;
void split(int idx,int a,int b){
    V lo=white*1e6,hi=white*-1e6;
    for(int i=a;i<b;i++){
        auto &t=mesh[i];
        lo=low(lo,low(t.a,low(t.b,t.c))); hi=high(hi,high(t.a,high(t.b,t.c)));
    }
    tree[idx]={lo-white*.001f,hi+white*.001f,a,b,0};
    if(b-a<=6)return;
    V s=hi-lo;
    int d=s.x>s.y?0:1; if(s.z>s[d])d=2;
    int mid=(a+b)/2;
    nth_element(mesh.begin()+a,mesh.begin()+mid,mesh.begin()+b,[=](const Tri& p,const Tri& q){
        return (p.a+p.b+p.c)[d]<(q.a+q.b+q.c)[d];});
    int j=tree.size(); tree[idx].child=j;tree.resize(j+2);
    split(j,a,mid);split(j+1,mid,b);
}
struct Ray{
    V o,d,inv; float t,u=0,v=0; int hit=-1;
    Ray(V p,V q,float dist):o(p),d(q),inv{1/(q.x+1e-19f),1/(q.y+1e-19f),1/(q.z+1e-19f)},t(dist){}
    template<bool any> bool cast(int id=0){
        auto& n=tree[id];V a=(n.lo-o)*inv,b=(n.hi-o)*inv,l=low(a,b),h=high(a,b);
        if(max(max(l.x,l.y),max(0.f,l.z))>min(min(h.x,h.y),min(t,h.z)))return false;
        if(n.child){
            if(cast<any>(n.child)&&any)return true;
            return cast<any>(n.child+1);
        }
        for(int i=n.begin;i<n.end;i++){
            auto &f=mesh[i];V p=d.cross(f.c);float det=f.b.dot(p);
            if(fabsf(det)<1e-9f)continue;
            V s=o-f.a; float x=s.dot(p)/det;
            if(x<0||x>1)continue;
            V q=s.cross(f.b);float y=d.dot(q)/det;
            if(y<0||x+y>1)continue;
            float z=f.c.dot(q)/det;
            if(z>.002f&&z<t){
                t=z;hit=i;u=x;v=y;if(any)return true;
            }
        }
        return false;
    }
};
struct RNG{
    uint32_t s;
    float next(){s^=s<<13;s^=s>>17;s^=s<<5;return (s>>8)*5.960464478e-8f;}
};
template<class F> void rows(int count,F func){
    atomic<int> next{0};vector<thread> pool;
    for(int i=0;i<8;i++)pool.emplace_back([&]{int y;while((y=next++)<count)func(y);});
    for(auto& t:pool)t.join();
}
U channel(float x){return U(clamp(x+.5f,0.f,255.f));}
float glow(V n,V h,float sharp){return powf(max(0.f,n.dot(h.unit())),sharp);}
void studio(int w,float angle,int samples){
    Tri f;
    while(fread(&f,sizeof f,1,stdin)==1)mesh.push_back(f);
    tree.resize(1);split(0,0,mesh.size());
    float st=sin(angle),ct=cos(angle);
    V eye{0,-ct,st},up{0,st,ct},rt{1,0,0};
    V lo=white*1e6,hi=white*-1e6;
    for(auto &t:mesh){
        for(auto p:{t.a,t.b,t.c}){
            V a{p.x,p.dot(up),0};lo=low(lo,a);hi=high(hi,a);
        }
        t.b=t.b-t.a;t.c=t.c-t.a;
    }
    float size=max(hi.x-lo.x,hi.y-lo.y)/.662f;
    V cen=(lo+hi)*.5f;
    V key=V{-.65f,.22f,1.15f}.unit();
    vector<U> buf(w*w*4);
    rows(w,[&](int y){
        for(int x=0;x<w;x++){
            RNG rng{uint32_t(951247u+uint32_t(y*w+x)*2654435761u)};
            float a=(x+.5f)/w,b=(y+.5f)/w;
            V p=rt*(cen.x+(a-.5f)*size)+up*(cen.y+(.487f-b)*size)+eye*1600;
            Ray ray(p,eye*-1,p.z/st);
            ray.cast<false>();
            V point=p-eye*ray.t,n{0,0,1},k;
            bool floor=ray.hit<0;
            float metal=0;
            if(!floor){
                auto &t=mesh[ray.hit];k=t.k;metal=t.metal;
                n=(t.n*(1-ray.u-ray.v)+t.m*ray.u+t.l*ray.v).unit();
                if(n.dot(eye)<0)n=n*-1;
            }
            V pos=point+n*.11f;
            float shadow=0,ao=0;
            if(!floor||(fabsf(point.x)<490&&fabsf(point.y)<530)){
                float off=rng.next();
                for(int j=0;j<samples;j++){
                    float u=(j+rng.next())/samples,phi=6.2831853f*(off+.618034f*j);
                    float dx=cosf(phi)*sqrtf(u),dy=sinf(phi)*sqrtf(u);
                    V light=key+V{dx*.33f,dy*.33f,dx*.16f};
                    if(n.dot(light)>0&&Ray(pos,light,850).cast<true>())shadow+=1;
                    V dir=(V{2*dx*sqrtf(1-u),2*dy*sqrtf(1-u),1-2*u}+n).unit();
                    Ray test(pos,dir,floor?330:145);
                    if(test.cast<true>())ao+=expf(-test.t/(floor?100.f:62.f));
                }
                shadow/=samples;ao/=samples;
            }
            V col;
            float grain=(rng.next()+rng.next()+rng.next()-1.5f);
            if(floor){
                float r=sat(.02f+.5f*b+.32f*a+.18f*a*b-.12f*sinf(3.14f*a));
                col=mix({244,241,234},{226,220,208},r);
                col=col*(1-.145f*shadow-.62f*ao)+V{-7,-5,-1}*shadow+white*(grain*3);
            }else{
                float lam=sat(n.dot(key))*(1-shadow),sky=.5f+.5f*n.z;
                float fr=powf(1-sat(n.dot(eye)),3);
                V refl=n*(2*n.dot(eye))-eye;
                float left=glow(refl,{-.88f,.14f,.6f},8);
                float side=glow(refl,{.98f,.1f,.15f},16);
                float back=glow(refl,{.1f,.98f,.25f},18);
                float strip=glow(refl,{-.54f,.68f,.69f},55);
                float glint=glow(refl,{.69f,-.73f,.37f},36);
                float bounce=sat(-n.z+.2f);
                if(metal>0){
                    float v=.33f+.45f*sky+.36f*lam+.36f*sinf(8*refl.x+2*refl.z+.3f)
                            +.13f*cosf(refl.y*14)+.13f*bounce;
                    v=max(.26f,v)+.25f*sat(-n.y)*sky;
                    v+=.135f*cosf(.024f*point.x+.012f*point.z)*sat(-n.y);
                    float g=.62f*left+.78f*side+.8f*back+strip+glint+.6f*fr;
                    float brushed=grain*9+3*sinf(8*point.z+1.7f*point.y+sin(point.x/3));
                    col=k*v+V{235,204,158}*(g+.28f*sat(v-1))+white*brushed;
                }else{
                    float v=.37f+.35f*sky+.39f*lam-.12f*n.x+.12f*bounce;
                    col=k*v+V{12,15,14}*(.24f+lam)+V{27,24,20}*bounce+
                        V{218,239,238}*(.18f*left+.21f*side+.14f*back+.47f*strip+.2f*glint+.47f*fr)
                        +white*(grain*3.8f);
                }
                col=col*((1-.62f*ao)*(1-.13f*shadow));
            }
            int i=(y*w+x)*4;
            buf[i]=channel(col.x);buf[i+1]=channel(col.y);buf[i+2]=channel(col.z);buf[i+3]=floor?0:255;
        }
    });
    fwrite(buf.data(),1,buf.size(),stdout);
}
"""

TRI = Struct('=22f')
mesh = bytearray()
PINE, SAGE, COPPER, GOLD = '11553f', 'a3c7a1', 'ed7629', 'edac51'


def rgb(code):
    return tuple(bytes.fromhex(code.lstrip('#')))


def sub(p, q):
    return tuple(a-b for a, b in zip(p, q))


def cross(u, v):
    a, b, c = u
    x, y, z = v
    n = b*z-c*y, c*x-a*z, a*y-b*x
    length = max(1e-12, sqrt(sum(t*t for t in n)))
    return tuple(t/length for t in n)


def surface(grid, color, metal=False, loop=True):
    """Join successive sections of a swept surface with smooth normals."""
    normals = []
    count = len(grid[0])
    for j, row in enumerate(grid):
        prev, nxt = grid[max(0, j-1)], grid[min(len(grid)-1, j+1)]
        normals.append([
            cross(sub(row[(i+1) % count if loop else min(count-1, i+1)],
                      row[i-1 if loop else max(i-1, 0)]), sub(nxt[i], prev[i]))
            for i in range(count)])
    for j in range(1, len(grid)):
        a, b, c, d = grid[j-1], grid[j], normals[j-1], normals[j]
        col = rgb(color if isinstance(color, str) else color[j-1])
        for i in range(0 if loop else 1, count):
            mesh.extend(TRI.pack(*a[i-1], *a[i], *b[i], *c[i-1], *c[i], *d[i], *col, metal))
            mesh.extend(TRI.pack(*a[i-1], *b[i], *b[i-1], *c[i-1], *d[i], *d[i-1], *col, metal))


def lathe(profile, color, metal=False, center=(0, 0), shape=None, steps=192):
    def pt(t, r, z):
        if shape:
            return shape(t, r, z)
        return center[0]+r*cos(t), center[1]+r*sin(t), z
    surface([[pt(i*tau/steps, r, z) for i in range(steps)] for r, z in profile], color, metal)


def disk(r, z, h, bevel, color, metal=False, **kwargs):
    b = bevel
    lathe([(.001,z), (r-b,z), (r-.35*b,z+.2*b), (r,z+b), (r,z+h-b),
           (r-.18*b,z+h-.4*b), (r-.6*b,z+h-.08*b), (r-b,z+h),
           (r-1.12*b,z+h), (.001,z+h)], color, metal, **kwargs)


def hoop(r, inner, z, h, b, color, metal=False, **kwargs):
    lathe([(inner,z), (r-b,z), (r,z+b), (r,z+h-b), (r-.35*b,z+h-.15*b),
           (r-b,z+h), (r-b-.2,z+h), (inner+b+.2,z+h), (inner+b,z+h),
           (inner+.22*b,z+h-.2*b), (inner,z+h-b), (inner,z)], color, metal, **kwargs)


def medallion():
    disk(318, 0, 45, 12, '104735')
    for i, (r, col) in enumerate(zip([300, 259, 215, 169, 122, 77],
                                     ['186048','28755a','428b69','67a780','90bf96','bdd4a5'])):
        def terrace(t, radius, z):
            a = t+i*.09
            s = 1+(.062+.012*i)*sin(3*a+.8)+.046*cos(5*a+.9)+.022*sin(8*a+.6)
            return (radius*cos(t)*s*.938+i*5, radius*sin(t)*s*.937+i*4, z)
        disk(r, 44+i*30, 31, 6.8, col, shape=terrace, steps=256)
    center = 25, 20
    disk(42, 224, 6, 2.5, '154f3e', center=center)
    hoop(39, 28, 229, 5, 2, COPPER, True, center=center)
    # The marker has a round through-bore and a chamfered teardrop outline.
    def pin(t, radius, depth):
        u, v = cos(t), sin(t)
        tip = max(0, -v)**4
        drop = (radius-39)/63
        x = radius*u*(1-.67*tip*drop)
        y = radius*v-86*tip*drop
        return 25+x, 20+.31*(y+184)-.951*depth, 404+.951*y+.31*depth
    hoop(102, 39, -29, 58, 10, COPPER, True, shape=pin, steps=256)


def compass():
    disk(321, 0, 56, 15, 'c9b694')
    hoop(320, 303, 24, 19, 4, 'ac7237', True)
    hoop(318, 254, 44, 30, 8, 'ebd7b5')
    hoop(308, 300, 72, 6, 2.4, GOLD, True)
    hoop(262, 251, 66, 13, 3.5, GOLD, True)
    disk(252, 54, 9, 3, 'c3c4a5')
    for i in range(60):
        a = tau*i/60
        major = i % 5 == 0
        length, w = (24, 5) if major else (11, 2.2)
        def tick(r, h):
            return [(x*cos(a)-y*sin(a), x*sin(a)+y*cos(a), h)
                    for x, y in [(282-length/2+r,-w+r),(282+length/2-r,-w+r),
                                 (282+length/2-r,w-r),(282-length/2+r,w-r)]]
        surface([tick(0,73),tick(0,75),tick(.8,76),tick(w-.01,76)], '254c3a')
    # Four different mountain silhouettes in a recessed dial.
    for j, (col, outline) in enumerate([
        ('56947b',[(-1,0),(-.82,.30),(-.62,.40),(-.35,.75),(-.06,.45),(.22,.53),(.6,.17),(1,0)]),
        ('1d7157',[(-1,0),(-.78,.13),(-.45,.26),(-.16,.04),(.18,.4),(.47,.15),(.75,.24),(1,0)]),
        ('135e48',[(-1,0),(-.66,-.27),(-.3,-.35),(.06,-.21),(.39,-.03),(.7,.06),(1,0)]),
        ('0a402e',[(-1,0),(-.75,-.43),(-.55,-.54),(-.2,-.65),(.13,-.54),(.48,-.31),(.68,-.27),(.91,-.16),(1,0)])]):
        edge = []
        for u in range(151):
            x = -cos(pi*u/150)
            (x0, y0), (x1, y1) = next((a,b) for a,b in zip(outline,outline[1:]) if a[0]-1e-6<=x<=b[0]+1e-6)
            y = y0+(y1-y0)*(x-x0)/(x1-x0)
            edge.append((x, y+.022*sin(x*13)*sin(pi*u/150)))
        edge.extend([(cos(pi*i/150), -sin(pi*i/150)) for i in range(1,150)])
        base = 62+24*j
        def ridge(k, h):
            return [(249*x*k,249*((y+.78)*k-.78),base+h) for x,y in edge]
        surface([ridge(1,0),ridge(1,23),ridge(.994,27),ridge(.978,29),ridge(.975,29),
                 ridge(.7,29),ridge(.42,29),ridge(.2,29),ridge(.001,29)],col)
    # Faceted compass needle, separately machined on either side of the spindle.
    for side, color in [(1, COPPER), (-1, 'f4ce84')]:
        def needle(x, y, z):
            return (x*.85+y*.527*side, -x*.527+y*.85*side, z+181)
        for sign in [-1,1]:
            surface([[needle(sign*x*k, (1-k)*271, z*k) for x,z in
                      [(60,-4),(60,10),(56,16),(54,17),(.01,41)]]
                     for k in [1,.88,.1,.001]],color,True,False)
    disk(46,206,23,6,'173e32')
    disk(36,228,17,6,GOLD,True)
    disk(17,244,5,2,'244c40')


def ribbon():
    curves = [
        ((141,259), (24,277), (-248,255), (-211,105)),
        ((-211,105), (-174,-45), (199,130), (199,-43)),
        ((199,-43), (199,-180), (-178,-136), (-219,-330))]
    path = []
    for j,(a,b,c,d) in enumerate(curves):
        for i in range(121 if j==2 else 120):
            t=i/120
            u=1-t
            x,y=[u**3*w+3*u*u*t*r+3*u*t*t*s+t**3*v for w,r,s,v in zip(a,b,c,d)]
            dx,dy=[u*u*(r-w)+2*u*t*(s-r)+t*t*(v-s) for w,r,s,v in zip(a,b,c,d)]
            length=hypot(dx,dy)
            f=(i/120+j)/3
            h=53+185*(1-f)+38*cos(4*pi*f-.75)+67*exp(-((f-.45)/.13)**2)
            # Ease into level end caps so the vertical tangent is continuous.
            h+=32*(1-f)*exp(-((1-f)/.06)**2)*9
            path.append((x,y,-dy/length,dx/length,h))
    def sweep(cut, color, metal=False):
        def section(p, scale=1):
            x,y,dx,dy,h=p
            return [(x+dx*w*scale, y+dy*w*scale, h/2+((h if top else 0)+z-h/2)*scale)
                    for w,z,top in cut]
        rows=[section(p) for p in path]
        if not metal:
            # Subdivide the crown across the bend to keep the shading continuous.
            for row in rows:
                a,b=row[7:9]
                row[8:8]=[tuple(u+(v-u)*k/10 for u,v in zip(a,b)) for k in range(1,10)]
        surface(rows,color,metal,False)
        if not metal:
            for sign,p in [(-1,path[0]),(1,path[-1])]:
                x,y,dx,dy,h=p
                def cap(t):
                    return [(x,y,h)] + [(x+w*(dx*cos(t)+sign*dy*sin(t)),
                             y+w*(dy*cos(t)-sign*dx*sin(t)), (h if top else 0)+z)
                            for w,z,top in cut[8:-1]] + [(x,y,0)]
                surface([cap(i*pi/80) for i in range(81)],color,metal,False)
    sweep([(-69,0,0),(-76,4,0),(-79,12,0),(-79,-14,1),(-77,-6,1),
           (-72,-1,1),(-65,0,1),(-64,0,1),(64,0,1),(65,0,1),(72,-1,1),
           (77,-6,1),(79,-14,1),(79,12,0),(76,4,0),(69,0,0),(-69,0,0)],PINE)
    sweep([(-10,-1,1),(-10,2,1),(-7,4,1),(7,4,1),(10,2,1),(10,-1,1)],GOLD,True)
    x,y,_,_,h=path[-1]
    disk(35,h-5,11,4,'11462f',center=(x,y))
    hoop(28,15,h+5,8,3,GOLD,True,center=(x,y))
    x,y,_,_,h=path[0]
    disk(61,h-24,35,6,'093b30',center=(x,y))
    disk(54,h+10,71,10,COPPER,True,center=(x,y))
    disk(40,h+80,6,2,'984517',True,center=(x,y))
    disk(32,h+84,12,5,GOLD,True,center=(x,y))


def render_icon(engine, model, angle, width=2048, samples=12):
    mesh.clear()
    model()
    raw = subprocess.check_output([engine, 'icon', str(width), str(angle*pi/180), str(samples)], input=mesh)
    out = Image.frombytes('RGBA',(width,width),raw)
    mask = out.getchannel('A')
    l,t,r,b = mask.getbbox()
    extent=max(r-l,b-t)/width
    assert .56 < extent < .68
    print(f'{model.__name__}   subject span {extent:.1%}',flush=True)
    bg = out.convert('RGB')
    # Denoise only the ceramic floor. Keep the actual contact edge sharp.
    bg = Image.composite(bg, bg.filter(ImageFilter.GaussianBlur(width*.0038)),
                         mask.filter(ImageFilter.MaxFilter(5)))
    return bg.resize((1024,1024),RESAMPLE)


MAIN = r"""
int main(int argc,char** argv){
    if(argv[1][0]=='i')studio(atoi(argv[2]),atof(argv[3]),atoi(argv[4]));
    else if(argv[1][0]=='a')alpine(1170,1395);
    else terrain(argc,argv);
}
"""


def compile_engine(folder):
    exe = Path(folder)/'studio'
    env = dict(os.environ, TMPDIR=folder, CLANG_MODULE_CACHE_PATH=folder)
    subprocess.run(['clang++','-std=c++17','-O3','-fno-modules','-x','c++','-','-o',exe],
                   input=(ENGINE+TERRAIN+MAIN).encode(),check=True,env=env)
    return exe


# A continuous height field drives the contour interval, hillshade, forests and
# summit colors. The share print and storefront use separate lighting palettes.
TERRAIN = r"""
float lattice(int i,int j){
    uint32_t n=uint32_t(i)*1597334677u+uint32_t(j)*3812015801u;
    n=(n^(n>>16))*0x7feb352du;n=(n^(n>>15))*0x846ca68bu;
    return ((n^(n>>16))>>8)*1.1920928955078125e-7f-1;
}
float noise(float x,float y){
    int i=floorf(x),j=floorf(y);float a=x-i,b=y-j;
    a=a*a*(3-2*a);b=b*b*(3-2*b);
    return (lattice(i,j)*(1-a)+lattice(i+1,j)*a)*(1-b)
           +(lattice(i,j+1)*(1-a)+lattice(i+1,j+1)*a)*b;
}
float height(float x,float y){
    float u=x+18*noise(x/58,y/79)+5*noise(x/22+11,y/31);
    float v=y+19*noise(y/66,x/75)+4*noise(y/29,x/24);
    float z=0,amp=1;
    u=u/135+33.42f;v=v/161+7.78f;
    for(int k=0;k<7;k++){
        z+=amp*(.57f-fabsf(noise(u,v)));
        float t=u;u=1.65f*u+1.26f*v+7;v=1.65f*v-1.26f*t+13;
        amp*=.43f;
    }
    return 67*z+46*cosf(x*.021f+y*.009f+1.5f*noise(x/144,y/119))+
           27*sinf(y*.023f+.6f*noise(x/55,y/42));
}
void terrain(int argc,char** argv){
    int w=atoi(argv[2]),h=atoi(argv[3]),mode=atoi(argv[4]);
    float scale=atof(argv[5]),x0=atof(argv[6]),y0=atof(argv[7]);
    vector<float> z((w+2)*(h+2));vector<U> buf(w*h*3);
    rows(h+2,[&](int j){
        for(int i=0;i<w+2;i++)z[j*(w+2)+i]=height(x0+i/scale,y0+j/scale);
    });
    rows(h,[&](int j){
        for(int i=0;i<w;i++){
            int t=(j+1)*(w+2)+i+1;
            float x=x0+i/scale,y=y0+j/scale;
            float a=z[t],dx=(z[t+1]-z[t-1])*scale*.5f,dy=(z[t+w+2]-z[t-w-2])*scale*.5f;
            float slope=sqrtf(.08f+dx*dx+dy*dy);
            float lit=(dx*.57f+dy*.65f+1.5f)/sqrtf(4+slope*slope);
            float q=a/(mode==2?7:9),e=roundf(q);
            bool major=int(e)%5==0;
            float dist=abs(q-e)*(mode==2?7:9)/slope;
            float line=sat(.5f+(major?.44f:.225f)*scale-dist*scale);
            V col,ink;
            float brush=noise(x*.12f,y*.12f)*7+noise(x*.42f,y*.42f)*3;
            if(mode==0){
                col=mix({171,202,164},{222,227,196},sat((a+34+brush)/64));
                col=mix(col,{244,235,211},sat((a-22+brush)/28));
                col=mix(col,{255,254,246},sat((a-72)/32));
                col=col*(.895f+.176f*lit)+white*(brush*.32f);
                ink={134,119,79};
            }else if(mode==1){
                col=mix({16,42,40},{42,74,69},sat((a+46)/96));
                col=mix(col,{85,100,101},sat((a-47)/69));
                col=col*(.7f+.41f*lit)+white*(brush*.21f);
                ink={143,175,156};
            }else{
                col=mix({6,30,28},{19,83,66},sat((a+60)/107));
                col=mix(col,{81,136,102},sat((a-47)/68));
                col=col*(.58f+.68f*lit);
                ink={199,216,157};
            }
            float alpha=mode==0?.39f:mode==1?.29f:.55f;
            col=mix(col,ink,line*alpha*(major?1.f:.60f));
            col=col+white*(lattice(i,j)*2.35f);
            int idx=(j*w+i)*3;buf[idx]=channel(col.x);buf[idx+1]=channel(col.y);buf[idx+2]=channel(col.z);
        }
    });
    fwrite(buf.data(),1,buf.size(),stdout);
}
"""


def terrain(engine, w, h, mode=0, scale=3, offset=(0, 0)):
    cmd = [engine,'terrain',str(w),str(h),str(mode),str(scale),*map(str,offset)]
    return Image.frombytes('RGB',(w,h),subprocess.check_output(cmd))


INK, GREEN, ORANGE, MUTED = '#132e29', '#116448', '#df6126', '#667771'
BONE, ICE, MINT = '#f6f6f1', '#f0f5f3', '#80edbc'


def blend(a,b,t):
    return tuple(round(x+(y-x)*min(1,max(0,t))) for x,y in zip(a,b))


def gradient(size, a, b):
    w,h=size
    col=Image.new('RGB',(1,h))
    col.putdata([blend(rgb(a),rgb(b),i/max(1,h-1)) for i in range(h)])
    return col.resize((w,h))


@lru_cache(maxsize=256)
def font(px,weight=500):
    face=ImageFont.truetype('/System/Library/Fonts/SFNS.ttf',px)
    face.set_variation_by_axes([100,26,400,weight])
    return face


def rounded(size, radius):
    mask=Image.new('L',size,0)
    ImageDraw.Draw(mask).rounded_rectangle((0,0,size[0]-1,size[1]-1),radius,255)
    return mask


@lru_cache(maxsize=8)
def squircle(n):
    s=3 if n<160 else 2
    dim=n*s
    mask=Image.new('L',(dim,dim))
    def edge(f):
        return (1+(1 if f>0 else -1)*abs(f)**.4)*(dim-1)/2
    ImageDraw.Draw(mask).polygon([(edge(cos(i*tau/800)),edge(sin(i*tau/800))) for i in range(800)],255)
    return mask.resize((n,n),RESAMPLE)


class Canvas:
    def __init__(self,w,h,background,scale=3):
        self.s=scale
        self.w,self.h=w,h
        self.im=Image.new('RGB',(w*scale,h*scale),background) if isinstance(background,str) else background.copy()
        self.draw=ImageDraw.Draw(self.im,'RGBA')

    def units(self,*p):
        return tuple(round(t*self.s) for t in p)

    def box(self,x,y,w,h,r,fill,border=None,stroke=1):
        self.draw.rounded_rectangle(self.units(x,y,x+w,y+h),round(self.s*r),fill,border,max(1,round(self.s*stroke)))

    def dot(self,x,y,r,fill,border=None,stroke=1):
        self.draw.ellipse(self.units(x-r,y-r,x+r,y+r),fill,border,max(1,round(stroke*self.s)))

    def line(self,points,fill,width=1):
        self.draw.line([self.units(*p) for p in points],fill,max(1,round(width*self.s)),joint='curve')

    def poly(self,points,fill):
        self.draw.polygon([self.units(*p) for p in points],fill)

    def text(self,x,y,label,size,fill=INK,weight=500,anchor='lm',halo=None,stroke=1.5):
        self.draw.text(self.units(x,y),label,font=font(round(self.s*size),weight),fill=fill,
                       anchor=anchor,stroke_width=round(self.s*stroke) if halo else 0,stroke_fill=halo)

    def shadow(self,mask,x,y,blur=8,offset=4,alpha=50):
        pad=int(blur*self.s*3)
        m=Image.new('L',(mask.width+pad*2,mask.height+pad*2))
        m.paste(mask,(pad,pad))
        m=m.filter(ImageFilter.GaussianBlur(blur*self.s)).point(lambda a:round(alpha*a/255))
        self.im.paste((9,26,22),(round(x*self.s)-pad,round((y+offset)*self.s)-pad),m)

    def icon(self,im,x,y,n):
        size=n*self.s
        mask=squircle(size)
        self.shadow(mask,x,y,n*.04,n*.025,62)
        self.im.paste(im.resize((size,size),RESAMPLE),self.units(x,y),mask)

    def glass(self,x,y,w,h,r,dark=False,opacity=.80):
        patch=self.im.crop(self.units(x,y,x+w,y+h)).filter(ImageFilter.GaussianBlur(9*self.s))
        layer=Image.new('RGB',patch.size,'#142824' if dark else '#fffef8')
        mask=rounded(patch.size,r*self.s)
        self.shadow(mask,x,y,6,2,62)
        self.im.paste(Image.blend(patch,layer,opacity),self.units(x,y),mask)
        self.box(x,y,w-1/self.s,h-1/self.s,r,None,(255,255,255,64 if dark else 196),.75)


def mountain_wallpaper(width,height,dark):
    colors=(['10191d','43515a','38454b','27353b','18272a','0d191e','091318'] if dark else
            ['9ecce8','fff5db','d6dbcf','afc9c1','85aca8','689390','427372'])
    sky=gradient((width,height),*colors[:2])
    draw=ImageDraw.Draw(sky)
    for j,col in enumerate(colors[2:]):
        points=[]
        for x in range(width):
            t=x/width
            h=.42+.138*j+.20*sin(11*t+j*2)+.1*cos(t*17+j)
            h+=sum(.055*(.57**k)*abs(sin(t*50*2**k+j*17+k*5)) for k in range(7))
            points.append((x,round(h*height)))
        draw.polygon([(0,height),*points,(width,height)],'#'+col)
    return sky


def comparison(icons):
    board=Canvas(2400,1590,gradient((2400,1590),'faf9f5','e9e8e0'),1)
    board.text(104,100,'TrackFolio',74,INK,720)
    board.text(2296,105,'App icon studies',38,GREEN,550,'rm')
    board.line([(104,185),(2296,185)],'#c9d1ca',2)
    centers=[458,1200,1942]
    for x,im,letter,name in zip(centers,icons,'ABC',['Contour Medallion','Alpine Compass','Elevation Ribbon']):
        board.icon(im,x-312,246,624)
        badge=x-(font(39,630).getlength(name)+20)/2
        board.dot(badge,960,28,GREEN)
        board.text(badge,960,letter,30,'white',690,'mm')
        board.text(badge+49,960,name,39,INK,630)
    for y,dark in [(1052,False),(1290,True)]:
        wall=mountain_wallpaper(2192,210,dark)
        board.im.paste(wall,(104,y),rounded(wall.size,42))
        col='white' if dark else INK
        board.text(154,y+51,'Obsidian' if dark else 'Daylight',28,col,650)
        board.text(154,y+89,'60 px',23,col,520)
        for x,im in zip(centers,icons):
            board.icon(im,x-30,y+62,60)
            board.text(x,y+142,'TrackFolio',14,'white',590,'mm','#00000045',1)
    return board.im

# Each screen is designed in points on a 390 x 844 display.
def symbol(c,name,x,y,col,r=10):
    def pt(u,v):
        return x+u*r,y+v*r
    def line(*coords,sw=.18):
        c.line([pt(*p) for p in coords],col,r*sw)
    def circle(u,v,w,solid=False):
        c.dot(*pt(u,v),r*w,col if solid else None,col,.17*r)
    def box(u,v,w,h):
        c.box(*pt(u,v),w*r,h*r,r*.18,None,col,.16*r)
    if name in ('add','close'):
        if name=='add':
            line((0,-.85),(0,.85))
            line((-.85,0),(.85,0))
        else:
            line((-.61,-.61),(.61,.61))
            line((-.61,.61),(.61,-.61))
    elif name=='gear':
        circle(0,0,.73)
        circle(0,0,.28)
        for i in range(8):
            a=i*pi/4
            line((.66*cos(a),.66*sin(a)),(cos(a),sin(a)),sw=.29)
    elif name=='share':
        line((-.37,-.29),(-.76,-.29),(-.76,.85),(.76,.85),(.76,-.29),(.37,-.29))
        line((0,.38),(0,-.96))
        line((-.43,-.51),(0,-.96),(.43,-.51))
    elif name=='globe':
        circle(0,0,.95)
        line((-.92,0),(.92,0),sw=.12)
        line(*[(.43*cos(i*pi/16),.92*sin(i*pi/16)) for i in range(33)],sw=.13)
    elif name=='star':
        c.poly([pt((1 if i%2==0 else .48)*sin(i*pi/5),-(1 if i%2==0 else .48)*cos(i*pi/5)) for i in range(10)],col)
    elif name=='lock':
        box(-.72,-.13,1.44,1.04)
        line(*[(.46*cos(i*pi/16),-.15-.7*sin(i*pi/16)) for i in range(17)])
        circle(0,.34,.12,True)
    elif name=='archive':
        box(-.91,-.72,1.82,.45)
        line((-.73,-.23),(-.73,.84),(.73,.84),(.73,-.23))
        line((-.28,.12),(.28,.12))
    elif name=='pin':
        line((0,.98),*[(-.68*cos(i*pi/24),-.27-.67*sin(i*pi/24)) for i in range(-4,29)],(0,.98))
        circle(0,-.27,.22,True)
    elif name=='trim':
        for s in (-1,1):
            line((s*.37,-.84),(s*.8,-.84),(s*.8,.84),(s*.37,.84))
        line((-.36,0),(.36,0))
    elif name=='reverse':
        for s in (-1,1):
            line((-.91*s,.39*s),(.91*s,.39*s),(.5*s,.83*s))
    elif name in ('split','merge'):
        for s in (-1,1):
            q=1 if name=='split' else -1
            line((0,.89*q),(0,.14*q),(s*.81,-.77*q))
            line((s*.16,-.77*q),(s*.81,-.77*q),(s*.81,-.14*q))
    elif name=='export':
        line((-.8,.24),(-.8,.82),(.8,.82),(.8,.24))
        line((0,-.95),(0,.36))
        line((-.47,-.06),(0,.39),(.47,-.06))
    elif name=='ruler':
        box(-1,-.55,2,1.1)
        for n in range(-2,3):
            line((n*.32,-.49),(n*.32,-.18 if n%2 else .04),sw=.14)
    elif name=='chart':
        line((-.95,.76),(-.95,-.86))
        line((-.95,.76),(.99,.76))
        line((-.62,.26),(-.21,-.38),(.13,-.02),(.83,-.89))
    elif name=='layers':
        line((-.98,-.36),(0,-.9),(.98,-.36),(0,.15),(-.98,-.36))
        for dy in (.05,.46):
            line((-.9,dy),(0,.48+dy),(.9,dy))
    elif name=='mountain':
        line((-.98,.66),(-.21,-.77),(.21,-.07),(.5,-.46),(1,.66),(-.98,.66))
    elif name=='check':
        line((-.7,.01),(-.21,.51),(.76,-.55),sw=.24)


def system_ui(c,dark=False):
    col='white' if dark else '#101613'
    c.text(57,29,'9:41',16,col,670,'mm')
    c.box(138,10,114,32,16,'#030403')
    for i in range(4):
        c.box(287+4*i,33-i*2.5,2.8,3+i*2.5,1,col)
    for r in (3,6.5,10):
        c.line([(315+r*sin(i*.08),35-r*cos(i*.08)) for i in range(-9,10)],col,2.2)
    c.box(328,24,23,11,3,None,col,1)
    c.box(330,26,19,7,1.7,col)
    c.box(352,27,1.5,5,.7,col)
    c.box(129,831,132,5,2.5,col)


def catmull(points,count=6):
    out=[]
    padded=[points[0]]+points+[points[-1]]
    for i in range(len(points)-1):
        for j in range(count):
            t=j/count
            out.append(tuple(b+.5*t*(d-a+t*(2*a-5*b+4*d-e+t*(3*b-a-3*d+e)))
                             for a,b,d,e in zip(*padded[i:i+4])))
    return out+[points[-1]]


TRACK=catmull([(75,431),(84,412),(75,399),(92,385),(89,378),(119,364),
               (127,342),(116,334),(121,320),(93,315),(78,296),(85,285),
               (70,269),(87,252),(107,249),(115,227),(137,212),(128,198),
               (143,187),(149,163),(169,154),(183,169),(204,158),(226,178),
               (221,195),(239,206),(226,221),(233,230),(212,237),(210,252),
               (190,262),(182,281),(195,290),(173,304),(180,327),(205,332),
               (219,316),(234,324),(247,300),(262,297),(273,308),(267,339),
               (284,346),(287,363),(313,378),(304,395),(311,418),(299,438)])
STOPS=[(0,1150),(.063,1250),(.116,1420),(.16,1370),(.26,1670),(.326,1540),
       (20/47,2080),(.495,1880),(.56,2015),(.61,1990),(.68,1780),(.72,1810),
       (.79,1560),(.847,1650),(.92,1420),(1,1280)]
CURSOR=30/47
TRIM=(.075,.925)


def elevation(t):
    for (a,b),(d,e) in zip(STOPS,STOPS[1:]):
        if t<=d:
            detail=15*sin(t*125)+8*sin(t*245)+5*sin(t*310)
            return 249+b+(e-b)*(t-a)/(d-a)+detail*sin(pi*(t-a)/(d-a))
    return STOPS[-1][1]+249


def grade(t):
    return max(-14.2,min(14.2,(elevation(t+.015)-elevation(max(0,t-.015)))/7.44))


def tint(t,mode):
    if mode=='Speed':
        f=.52+.38*sin(18*t)+.1*cos(44*t)
        colors=['1c5577','1a8898','43a778','eea52c','ed681d']
    elif mode=='Grade':
        colors=['56def1','4ae2af','c7f286','ffc864','ff7861']
        f=(grade(t)+14.2)/28.4
    else:
        colors=['007e79','209952','dda51a','ee6b15','d73824']
        f=(elevation(t)-1399)/930
    u=min(.99999,max(0,f))*4
    return blend(rgb(colors[int(u)]),rgb(colors[int(u)+1]),u%1)


def route(c,path,mode='Elev',edit=False,width=5.5):
    dark=mode=='Grade'
    c.line(path,(0,22,21,85),width+4.3)
    c.line(path,'#11312d' if dark else '#fffdfa',width+2.9)
    for i,(a,b) in enumerate(zip(path,path[1:])):
        t=i/(len(path)-1)
        col='#a5a69b' if edit and not TRIM[0]<t<TRIM[1] else tint(t,mode)
        c.line([a,b],col,width)
        c.dot(*a,width/2,col)
    for end,(x,y) in enumerate((path[0],path[-1])):
        c.dot(x,y,10,(0,0,0,65))
        c.dot(x,y,9,'white')
        c.dot(x,y,6.8,INK if end else GREEN)
        if end:
            c.box(x-3,y-3,6,6,1.3,'white')
        else:
            c.poly([(x-2,y-3.5),(x-2,y+3.5),(x+3.5,y)],'white')


def rail(c,dark,mode):
    col='white' if dark else INK
    c.glass(14,60,280,46,23,dark)
    c.text(30,83,'Tour du Mont Blanc',16,col,680)
    c.text(185,83,'·  24.8 km',14,col,510)
    c.line([(262,80),(267,85),(272,80)],col,2)
    c.glass(319,60,57,246,28,dark)
    for j,(name,label) in enumerate(zip(['add','color','share','gear'],['Import',mode,'Share Card','Settings'])):
        y=83+j*60
        if j:
            c.line([(330,y-24),(365,y-24)],(133,143,134,109),.65)
        if name=='color':
            for k in range(70):
                a=tau*k/70
                c.dot(347+8*sin(a),y-8*cos(a),2.9,tint(k/70,mode))
        else:
            symbol(c,name,347,y,col,10.5)
        c.text(347,y+18,label,9.2 if j==2 else 10,col,600,'mm')


def cartography(c,dark,edit):
    ink='#f0f6eb' if dark else '#354439'
    halo='#19332f' if dark else '#f2f0df'
    mode='Grade' if dark else 'Speed' if edit else 'Elev'
    horizon=424 if edit else 523
    def transform(x,y):
        return (x-6,138+(y-150)*.78) if edit else (x,y)
    # Watercourses, hiking paths and a faint coordinate grid.
    for x in range(34,390,105):
        c.line([(x,0),(x,580)],(131,144,132,56),.5)
    for y in range(40,540,105):
        c.line([(0,y),(390,y)],(131,144,132,56),.5)
    for points in [[(86,-20),(106,63),(91,112),(112,132),(84,184),(37,218),(22,266),(-20,279)],
                   [(420,205),(341,261),(313,320),(322,362),(292,410),(258,429),(268,468),(238,488),(221,562)]]:
        p=catmull(points,20)
        line=[(x+2*sin(i*.73)+sin(i*1.33),y+1.4*cos(i*.76)) for i,(x,y) in enumerate(p)]
        c.line(line,'#5b9eaf' if dark else '#76b5cc',2.1)
        c.line(line,'#4a8597' if dark else '#aedcea',.95)
    for points in [[(-3,386),(48,367),(116,334),(162,341),(185,364),(239,368),(268,403),(342,419),(394,475)],
                   [(207,-5),(242,89),(244,121),(219,159),(242,246),(259,262),(330,227),(401,165)],
                   [(30,538),(87,473),(75,432),(46,364),(55,312),(70,269),(37,196),(-5,181)]]:
        pts=catmull(points,23)
        for i in range(0,len(pts)-2,3):
            c.line(pts[i:i+2],(208,208,178,153) if dark else (133,99,77,160),1)
    for x,y,title,alt in [(169,386,'Mont Tondu','3,196 m'),(52,164,'Aig. de Tré','2,727 m'),(276,135,'Tête N.','2,814 m')]:
        if edit and y>350:
            continue
        c.poly([(x-4,y),(x,y-7),(x+4,y)],ink)
        c.text(x,y+10,title,10.8,ink,610,'mm',halo,1.2)
        c.text(x,y+23,alt,9,ink,510,'mm',halo,1)
    path=[transform(*p) for p in TRACK]
    route(c,path,mode,edit)
    for j,label,offset,align in [(6,'La Balme',14,'lm'),(20,'Col du Bonhomme',0,'mm'),(40,'Les Mottets',-10,'rm')]:
        x,y=path[j*6]
        c.dot(x,y,6.5,'white')
        c.dot(x,y,4.6,'#244b3b')
        c.dot(x,y,1.8,'white')
        c.text(x+offset,y-16 if not offset else y-9,label,12.2,ink,660,align,halo,1.8)
    if edit:
        for i,t in enumerate(TRIM):
            x,y=path[round(t*(len(path)-1))]
            c.dot(x,y,13,ORANGE,'white',2)
            c.text(x,y,'B' if i else 'A',13,'white',760,'mm')
    elif not dark:
        x,y=path[round(CURSOR*(len(path)-1))]
        c.dot(x,y,16,(240,99,23,61))
        c.dot(x,y,9,ORANGE,'white',3)
        c.box(x-93,y-12,76,24,12,INK)
        c.text(x-55,y,f'{elevation(CURSOR):,.0f} m',12,'white',680,'mm')
    else:
        x,y=path[20*6]
        c.dot(x,y,13,(255,182,85,108))
        c.dot(x,y,8,'#ffad52','white',2.3)
    rail(c,dark,mode)
    x,y=351,horizon-39
    c.glass(x-21,y-21,42,42,21,dark)
    c.text(x,y-13,'N',8,ink,760,'mm')
    c.poly([(x+2,y-8),(x+4,y+5),(x-4,y+3)],ORANGE)
    c.poly([(x-2,y+15),(x+4,y+5),(x-4,y+3)],ink)
    x,y=23,horizon-24
    c.text(x,y-11,'2 km',10.5,ink,650,'lm',halo)
    c.line([(x,y-4),(x,y),(x+60,y),(x+60,y-4)],ink,1.7)
    c.line([(x+30,y),(x+30,y-4)],ink,1.7)
    if not edit:
        c.glass(115,y-23,163,29,14,dark)
        c.text(127,y-8,'−14%' if dark else '1,399',10,ink,600)
        c.text(266,y-8,'+14%' if dark else '2,329 m',10,ink,600,'rm')
        for i in range(61):
            color=blend(rgb('5bdeea' if dark else '007f73'),rgb('bee479' if dark else 'dfad21'),i/30) if i<30 else blend(rgb('bee479' if dark else 'dfad21'),rgb('ff7462' if dark else 'dd3921'),(i-30)/30)
            c.line([(161+i,y-11),(161+i,y-6)],color,1.1)


def tabs(c,y,index,dark=False):
    c.box(18,y,354,36,12,'#293d38' if dark else '#e8ece8')
    for j,name in enumerate(['Profile','Waypoints','Edit']):
        if j==index:
            c.box(20+j*117,y+2,116,32,10,'#51665d' if dark else 'white')
        c.text(78+j*117,y+18,name,14,'white' if dark else INK,670 if j==index else 510,'mm')


def metrics(c,y,dark=False):
    col='white' if dark else INK
    muted='#a2b8ae' if dark else MUTED
    for i,(x,title,value) in enumerate(zip([53,150,247,338],['Distance','Ascent','Time','Max grade'],
                                            ['24.8 km','+1,142 m','4h 18m','14.2%'])):
        if i:
            c.line([(x-46,y),(x-46,y+34)],'#435650' if dark else '#dfe5df',.7)
        c.text(x,y+7,title,11.5,muted,540,'mm')
        c.text(x,y+30,value,18,col,680,'mm')


def chart(c,x,y,w,h,trim=False):
    pts=[(x+w*i/360,y+h*(.93-.83*(elevation(i/360)-1399)/930)) for i in range(361)]
    floor=y+h
    for k in range(4):
        c.line([(x,y+h*k/3),(x+w,y+h*k/3)],'#d8e0d9',.65)
    c.poly([(x,floor),*pts,(x+w,floor)],'#c3e1cf')
    c.line(pts,GREEN,2.2)
    if trim:
        l,r=[x+w*i for i in TRIM]
        for a,b in [(x,l),(r,x+w)]:
            c.box(a,y,b-a,h,0,(247,245,241,173))
        c.box(l,y,r-l,h,5,None,ORANGE,1.6)
        for v in (l,r):
            c.box(v-7,y-2,14,h+4,5,ORANGE)
            c.box(v-1,y+h/2-10,2,20,1,'white')
    else:
        c.line([(x+w*i/240,y+h*(.64-grade(i/240)/51)) for i in range(241)],'#e77a39',1.2)
        a,b=pts[round(CURSOR*360)]
        c.line([(a,y-5),(a,floor)],INK,1.35)
        c.dot(a,b,5.7,ORANGE,'white',2)
    for i in range(5):
        c.text(x+w*i/4,floor+15,('0' if i==0 else f'{24.8*i/4:g}')+(' km' if i==4 else ''),
               11,MUTED,510,'lm' if not i else 'rm' if i==4 else 'mm')


def inspector(c,dark,edit):
    y=424 if edit else 523
    c.glass(0,y,390,880-y,31,dark,.94)
    c.box(173,y+10,44,5,2.5,'#77877e' if dark else '#c8cec9')
    if edit:
        tabs(c,451,2)
        for j,name in enumerate(['Trim','Split','Reverse','Merge','Export']):
            x=51+j*72
            if j==0:
                c.box(x-32,502,65,56,14,'#d8eee1')
            symbol(c,name.lower(),x,520,GREEN if not j else INK,11)
            c.text(x,543,name,12,GREEN if not j else INK,630,'mm')
        c.text(339,557,'GPX / KML',9,MUTED,570,'mm')
        c.text(21,584,'Trim track',20,INK,680)
        c.text(369,584,'1.86 – 22.94 km',14,ORANGE,630,'rm')
        chart(c,24,610,342,80,True)
        c.line([(20,726),(370,726)],'#d6ddd7',.75)
        symbol(c,'pin',32,747,GREEN,10)
        c.text(52,747,'Keep 3 waypoints',14,INK,550)
        c.box(326,734,43,26,13,'#28ac64')
        c.dot(356,747,10.5,'white')
        c.text(20,794,'Cancel',16,GREEN,550)
        c.box(121,774,249,41,20,GREEN)
        c.text(245,794,'Save copy  ·  21.08 km',15,'white',650,'mm')
    else:
        metrics(c,y+29,dark)
        tabs(c,608,1 if dark else 0,dark)
        if dark:
            for i,(title,n) in enumerate([('La Balme',6),('Col du Bonhomme',20),('Les Mottets',40)]):
                km,alt=f'{24.8*n/47:.1f} km',f'{elevation(n/47):,.0f} m'
                v=678+54*i
                c.dot(37,v,16,'#51412c' if i==1 else '#28453c')
                symbol(c,'mountain' if i==1 else 'pin',37,v,'#ffbc78' if i==1 else MINT,9)
                c.text(66,v-8,title,15,'white',620)
                c.text(66,v+11,alt,12,'#a8bdb4',520)
                c.text(337,v,km,13,'#dae8df',530,'rm')
                c.line([(354,v-5),(359,v),(354,v+5)],'#91a59d',1.6)
                if i<2:
                    c.line([(66,v+27),(370,v+27)],'#35443e',.7)
        else:
            c.text(21,669,'Elevation & grade',17,INK,660)
            c.text(369,669,f'{CURSOR*24.8:.2f} km',14,INK,640,'rm')
            c.dot(25,695,4,GREEN)
            c.text(36,695,f'{elevation(CURSOR):,.0f} m',14,GREEN,650)
            c.dot(116,695,4,ORANGE)
            c.text(127,695,f'{grade(CURSOR):+.1f}%',14,ORANGE,650)
            chart(c,22,715,346,74)


def workspace(engine,edit=False,dark=False):
    c=Canvas(390,844,terrain(engine,1170,2532,int(dark)))
    cartography(c,dark,edit)
    inspector(c,dark,edit)
    system_ui(c,dark)
    return c.im


def share_card(engine):
    c=Canvas(360,450,terrain(engine,1080,1350,2,3,(15,48)))
    c.box(0,0,360,450,0,(2,28,23,58))
    c.text(20,32,'Tour du Mont Blanc',28,'white',690)
    c.text(20,63,'LES CONTAMINES   /   LES CHAPIEUX',10.5,'#cdf4d0',690)
    path=[(178+(x-186)*.87,95+(y-154)*.89) for x,y in TRACK]
    c.line(path,'#1c3329',7)
    c.line(path,'#ffb152',4.2)
    for x,y in (path[0],path[-1]):
        c.dot(x,y,7,'white')
        c.dot(x,y,4,ORANGE)
    c.box(12,370,336,68,16,(7,29,23,209))
    for x,s,t in zip([67,180,292],['24.8 km','+1,142 m','4h 18m'],['Distance','Ascent','Time']):
        c.text(x,396,s,19,'white',680,'mm')
        c.text(x,421,t,12,'#bddecf',510,'mm')
    c.text(180,350,'TrackFolio',13,'white',610,'mm')
    return c.im


def settings(engine):
    c=Canvas(390,844,'#f1f2f5')
    c.box(173,55,44,5,2.5,'#c8cdc9')
    c.text(21,96,'Settings',32,INK,710)
    c.text(367,96,'Done',17,GREEN,640,'rm')
    panels=[(136,[('Language','English','globe','#4f77ca'),('Privacy Policy','','lock',GREEN),
                  ('Units','Metric · km/m','ruler','#ad6d36')]),
            (303,[('Rate TrackFolio','','star','#ef992f'),('Library ZIP Backup','','archive','#468682')])]
    for y,rows in panels:
        c.box(16,y,358,len(rows)*50,15,'white')
        for j,(title,value,name,color) in enumerate(rows):
            v=y+j*50+25
            if j:
                c.line([(67,v-25),(374,v-25)],'#dce0dd',.65)
            c.box(30,v-14,28,28,7,color)
            symbol(c,name,44,v,'white',9.5)
            c.text(70,v,title,16.4,INK,485)
            if title=='Units':
                c.box(150,v-16,211,32,10,'#ebeef0')
                c.box(152,v-14,101,28,8,'white')
                c.text(202,v,'Metric  km/m',13,GREEN,600,'mm')
                c.text(307,v,'Imperial  mi/ft',13,MUTED,510,'mm')
            else:
                c.text(340,v,value,14.5,MUTED,460,'rm')
                c.line([(351,v-5),(356,v),(351,v+5)],'#99a19d',1.8)
    c.box(16,420,358,58,15,'white')
    c.box(30,435,28,28,7,GREEN)
    symbol(c,'mountain',44,449,'white',10)
    c.text(70,449,'Unlock TrackFolio Pro',16,INK,610)
    c.box(283,434,77,30,15,'#e2f2e9')
    c.text(321,449,PRICE,14,GREEN,680,'mm')
    c.text(22,514,'Route share card',20,INK,675)
    c.box(16,538,358,264,19,'white')
    print_card=share_card(engine)
    assert print_card.size==(1080,1350)
    c.im.paste(print_card.resize((552,690),RESAMPLE),c.units(31,555),rounded((552,690),33))
    c.text(232,590,'Portrait',17,INK,650)
    c.text(232,616,'1080 × 1350',14,MUTED,500)
    c.text(232,638,'PNG',14,MUTED,530)
    c.box(230,704,125,42,21,GREEN)
    symbol(c,'share',253,724,'white',9)
    c.text(272,725,'Share',15,'white',620)
    system_ui(c)
    return c.im

# Oblique contour relief for the top of the purchase sheet. Draw from the
# distant ridge toward the camera, letting nearer slopes occlude the rear.
ENGINE += r"""
float noise(float x,float y);
float lattice(int i,int j);
float ridge(float x,float y){
    auto peak=[&](float u,float v,float sx,float sy,float amp){
        float a=(x-u)/sx,b=(y-v)/sy;
        return amp*expf(-sqrtf(a*a+b*b));
    };
    float n=noise(x/70+1.7f,y/95+2.3f)+.43f*noise(x/36,y/45)+.2f*noise(x/16,y/19)+.08f*noise(x/7,y/8);
    float h=peak(252,30,108,122,186)+peak(322,79,74,104,68)+peak(115,78,100,88,94)
           +peak(45,89,53,75,51)+peak(140,182,73,80,53)+peak(192,48,51,90,60);
    return h*(1+.14f*n)+13*n;
}
float trail(float y){
    return 252-(y-30)*.87f+(32*sinf(y*.076f)+7*cosf(y*.19f))*sat((y-30)/60);
}
void alpine(int w,int h){
    vector<U> buf(w*h*3);
    rows(w,[&](int i){
        float x=i/3.f;
        for(int j=0;j<h;j++){
            float t=sat(j/730.f);
            V col=mix({6,30,27},{78,135,106},t);
            float f=noise(x/107.f,j/291.f)+j/405.f;
            col=col+white*(2*lattice(i,j)+(fabsf(sinf(35*f))<.055f?11:0));
            int k=(j*w+i)*3; buf[k]=channel(col.x);buf[k+1]=channel(col.y);buf[k+2]=channel(col.z);
        }
        for(float y=-195;y<380;y+=.125f){
            float z=ridge(x,y);
            float row=276+.67f*y-.81f*z;
            float a=(ridge(x+.35f,y)-z)/.35f,b=(ridge(x,y+.35f)-z)/.35f;
            V n=V{-a,-b,1}.unit();
            float lit=sat(n.dot(V{-.83f,-.28f,.48f}));
            V base=mix({7,43,35},{55,132,94},lit);
            V col=mix(base,{162,194,135},sat((z-90)/135)*lit);
            col=mix(col,{5,30,24},sat((y-140)/350));
            float d=abs(z-8*roundf(z/8))/sqrtf(.06f+a*a+b*b);
            float line=sat(1.4f-d*2.5f);
            col=mix(col,{202,217,144},line*(.27f+.39f*lit));
            col=mix(col,{116,164,133},.58f*sat((40-y)/180));
            col=col+white*(lattice(i,int(y*4))*2.4f);
            if(y>=30){
                float offset=abs(trail(y)-x)/sqrtf(1+powf((trail(y+.1f)-trail(y))/.1f,2));
                col=mix(col,{255,150,46},.56f*expf(-offset*.35f));
                col=mix(col,{255,205,102},sat(2.2f-offset));
            }
            int j=int(row*3);
            for(int k=max(0,j);k<min(h,j+6);k++){
                int idx=(k*w+i)*3;
                buf[idx]=channel(col.x);buf[idx+1]=channel(col.y);buf[idx+2]=channel(col.z);
            }
        }
    });
    fwrite(buf.data(),1,buf.size(),stdout);
    int peak=roundf((276+.67f*30-.81f*ridge(252,30))*3);
    fwrite(&peak,4,1,stdout);
}
"""


PRICE='$12.99'


def paywall(engine):
    raw=subprocess.check_output([engine,'alpine'])
    art=Image.frombytes('RGB',(1170,1395),raw[:-4])
    summit=int.from_bytes(raw[-4:],'little')/3
    c=Canvas(390,844,'#f6f6ef')
    c.im.paste(art)
    for y in range(242*3,465*3):
        a=min(1,(y/3-242)/157)
        c.draw.line([(0,y),(1170,y)],(6,36,29,round(255*a*a*(3-2*a))))
    c.dot(252,summit,15,(255,186,92,48))
    c.dot(252,summit,8,'#ff9d3b','#fff7df',2.5)
    c.glass(332,58,39,39,19.5,True,.59)
    symbol(c,'close',351.5,77.5,'white',10)
    c.text(23,340,'TrackFolio Pro',43,'white',720)
    c.text(24,388,'All your routes, fully offline.',21,'#f0f7ef',550)
    c.text(24,421,'One purchase. No subscription.',16,'#b1cdc1',490)
    for i,(name,title,sub,sub2) in enumerate([
            ('layers','Library','Unlimited','GPX, KML, TCX'),('chart','Analysis','Elevation,','grade & speed'),
            ('trim','Editing','Trim, split','& merge')]):
        x=16+122*i
        c.box(x,487,114,135,21,'#e5eee5' if i!=1 else '#efebe0')
        col=GREEN if i!=1 else '#ac5823'
        symbol(c,name,x+57,514,col,13)
        c.text(x+57,549,title,16,INK,670,'mm')
        c.text(x+57,576,sub,13,'#476256',500,'mm')
        c.text(x+57,593,sub2,13,'#476256',500,'mm')
    symbol(c,'lock',77,653,GREEN,8)
    c.text(94,653,'Your files stay on this device.',15,GREEN,550)
    c.box(0,685,390,165,25,'white')
    c.text(22,720,PRICE,28,INK,710)
    c.text(23,749,'One-Time',14,MUTED,560)
    c.box(144,706,225,55,28,GREEN)
    c.text(256,733,'Unlock Pro',18,'white',650,'mm')
    c.text(105,795,'Restore Purchases',14,GREEN,560,'mm')
    c.dot(205,795,1.8,'#9caaa0')
    c.text(292,795,'Privacy Policy',14,GREEN,560,'mm')
    system_ui(c,True)
    c.box(129,831,132,5,2.5,INK)
    return c.im


def phone(board,im,x,y):
    """Inset glass display with a brushed titanium rim and side buttons."""
    scale=board.s
    mask=rounded((410*scale,864*scale),64*scale)
    board.shadow(mask,x,y,16,14,79)
    for dx,dy,h in [(-2,156,32),(-2,222,61),(-2,300,61),(408,250,99)]:
        board.box(x+dx,y+dy,4,h,2,'#6d7370','#373936',.65)
    for k,color in [(0,'#3f4642'),(1,'#bdbeb5'),(2,'#7a7c75'),(3,'#171b1a'),(4,'#060807')]:
        board.box(x+k,y+k,410-2*k,864-2*k,64-k,color)
    screen=rounded(im.size,54*scale)
    board.im.paste(im,board.units(x+10,y+10),screen)


def overview(engine,brand):
    w,h,s=2250,1120,3
    board=Canvas(w,h,gradient((w*s,h*s),'f7f7f2','e1e6df'),s)
    board.icon(brand,53,40,70)
    board.text(142,74,'TrackFolio',50,INK,710)
    board.text(402,78,'GPX Viewer',27,MUTED,500)
    board.text(2195,76,'100% offline    /    GPX  ·  KML  ·  TCX',24,GREEN,560,'rm')
    screens=[workspace(engine),workspace(engine,edit=True),workspace(engine,dark=True),
             settings(engine),paywall(engine)]
    captions=['Elevation scrub','Track editor','Night map & waypoints','Settings & share card','One-time unlock']
    for i,(screen,label) in enumerate(zip(screens,captions)):
        x=50+i*435
        phone(board,screen,x,151)
        board.text(x+10,1068,f'0{i+1}',21,GREEN,690)
        board.text(x+54,1068,label,22,INK,590)
    return board.im


def save_checked(im,name,size):
    dest=ROOT/name
    im.save(dest,'PNG',compress_level=7)
    with Image.open(dest) as check:
        check.verify()
    with Image.open(dest) as check:
        assert check.size==size and check.mode=='RGB'
        stats=ImageStat.Stat(check.convert('L'))
        assert stats.stddev[0]>20 and stats.extrema[0][1]-stats.extrema[0][0]>165
        print(f'{name}   {size[0]} × {size[1]}   {dest.stat().st_size:,} bytes   '
              f'luminance σ {stats.stddev[0]:.1f}',flush=True)


def main():
    with tempfile.TemporaryDirectory(dir=ROOT) as folder:
        engine=compile_engine(folder)
        icons=[]
        for letter,model,angle in [('a',medallion,49),('b',compass,58),('c',ribbon,34)]:
            im=render_icon(engine,model,angle)
            save_checked(im,f'icon-option-{letter}.png',(1024,1024))
            icons.append(im)
        save_checked(comparison(icons),'icon-comparison.png',(2400,1590))
        save_checked(overview(engine,icons[0]),'ui-overview.png',(6750,3360))


if __name__=='__main__':
    main()
