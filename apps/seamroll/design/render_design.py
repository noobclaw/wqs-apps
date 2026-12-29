"""SeamRoll design plates.

Run with Python 3.9+ and Pillow 11 on macOS using the system SF and New York
variable fonts. All outputs go beside this script. No external images are used.

The hardware renderer works at 2x scale. The iOS screens and their sample
article use 3 pixels per point before compositing onto the 2x overview.
"""
from functools import lru_cache
from math import atan2, ceil, cos, hypot, pi, sin, sqrt, tan
from pathlib import Path
from random import Random

from PIL import Image, ImageChops, ImageColor, ImageDraw, ImageFilter, ImageFont, ImageOps, ImageStat

ROOT = Path(__file__).resolve().parent
AA = 2
SIZE = 1024
L = Image.Resampling.LANCZOS
BC = Image.Resampling.BICUBIC
ORANGE = '#E25525'
INK = '#181d26'
GREY = '#666e7b'


@lru_cache(maxsize=4096)
def rgb(c):
    return ImageColor.getrgb(c) if isinstance(c, str) else c


def mix(a, b, t):
    t = min(1, max(0, t))
    return tuple(round(x + (y - x) * t) for x, y in zip(rgb(a), rgb(b)))


def ramp(stops, t):
    for (a, u), (b, v) in zip(stops, stops[1:]):
        if t <= b:
            return mix(u, v, (t - a) / (b - a))
    return rgb(stops[-1][1])


def grad(size, stops, horizontal=False):
    w, h = size
    n = w if horizontal else h
    strip = Image.new('RGB', (n, 1) if horizontal else (1, n))
    strip.putdata([ramp(stops, i / max(1, n-1)) for i in range(n)])
    return strip.resize(size)


def field(size, fn, samples=256):
    # Sample slowly varying lighting at a lower frequency than the geometry.
    w, h = size
    a, b = min(w, samples), min(h, samples)
    out = Image.new('RGB', (a, b))
    out.putdata([fn(x/(a-1), y/(b-1)) for y in range(b) for x in range(a)])
    return out.resize(size, BC)


def noise(im, strength, streak=1, seed=33):
    rng = Random(seed)
    w, h = im.size
    small = max(1, w//streak)
    n = Image.frombytes('L', (small, h), rng.randbytes(small*h))
    n = n.point([128 + round((i-128)*strength/128) for i in range(256)])
    if streak != 1:
        n = n.resize(im.size, BC)
    return ImageChops.add(im, n.convert('RGB'), offset=-128)


def blur(im, r):
    return im.filter(ImageFilter.GaussianBlur(r))


def shade(im, mask, color, radius, offset=(0, 0), opacity=1.):
    m = blur(mask, radius) if radius else mask
    if opacity != 1:
        m = m.point(lambda i: i*opacity)
    im.paste(rgb(color), (*offset, offset[0]+m.width, offset[1]+m.height), m)


def sc(values, s=AA):
    return tuple(round(i*s) for i in values)


def path(points, s=AA):
    return [sc(p, s) for p in points]


def blank(mode='L'):
    return Image.new(mode, (SIZE*AA,)*2)


def studio():
    def light(x, y):
        c = mix('#e8ecf2', '#c9d1dc', .24*x+.76*y)
        return mix(c, '#ffffff', .49*max(0, 1-hypot(x-.29,y-.25)*1.5))
    return noise(noise(field((SIZE*AA,)*2, light), 2.8, 31), 2.0)


def fillet(vertices):
    """Tangent arcs at the vertices of a clockwise cross section. Preserve normals."""
    ring = []
    for i, (x, y, r) in enumerate(vertices):
        def toward(v):
            dx, dy = v[0]-x, v[1]-y
            d = hypot(dx, dy)
            return dx/d, dy/d
        ax, ay = toward(vertices[i-1])
        bx, by = toward(vertices[(i+1) % len(vertices)])
        turn = atan2(ay*bx-ax*by, -ax*bx-ay*by)
        k = 1 if turn > 0 else -1
        cx = x+r*(ax*tan(abs(turn)/2)+k*ay)
        cy = y+r*(ay*tan(abs(turn)/2)-k*ax)
        a = atan2(ax, -ay)
        steps = ceil(abs(turn)*max(10, sqrt(r)*3))
        for j in range(steps+1):
            u = a+turn*j/steps
            nx, ny = cos(u), sin(u)
            ring.append((cx+k*r*nx, cy+k*r*ny, nx, ny))
    return ring


def rect3(box, r):
    x, y, X, Y = box
    return fillet([(x,y,r), (X,y,r), (X,Y,r), (x,Y,r)])


def contour(ring, inset=0, z=0):
    return path([(x-nx*inset, y-ny*inset+z) for x,y,nx,ny in ring])


def silhouette(ring, depth=0, inset=0):
    mask = blank()
    d = ImageDraw.Draw(mask)
    for z in range(0, depth+1, 2):
        d.polygon(contour(ring, inset, z), 255)
    return mask


def ground(im, mask, long=1):
    for dx,dy,r,alpha in [(12,35,30,.29),(3,13,11,.29),(1,4,3,.28)]:
        shade(im,mask,'#15243b',r*AA*long,sc((dx*long,dy*long)),alpha)


def shell(im, ring, depth, bevel, face, side, lip, glint=1):
    """Sweep a quarter-round bevel around the extruded profile under a strip softbox."""
    d = ImageDraw.Draw(im)
    edges = list(zip(ring, ring[1:]+ring[:1]))
    def band(t0, z0, t1, z1, shader):
        p = contour(ring,t0,z0)
        q = contour(ring,t1,z1)
        for j,(a,b) in enumerate(edges):
            i = (j+1) % len(ring)
            nx,ny = (a[2]+b[2])/2, (a[3]+b[3])/2
            color = shader(nx,ny,(a[0]+b[0])/2)
            verts = [p[j],p[i],q[i],q[j]]
            d.polygon(verts, color)
            d.line(verts+[verts[0]], color, 2)
    # Side walls have a reflected floor and a narrow polished lower return.
    for j in range(depth*AA,0,-1):
        h = j/(depth*AA)
        def wall(nx,ny,x):
            v = ramp(side,h)
            return mix(v,'#ffffff' if nx<0 else '#061229',abs(nx)*.33)
        band(0,j/AA,0,(j-1)/AA,wall)
    last = (0,0)
    steps = ceil(bevel*AA*1.65)
    for j in range(1,steps+1):
        a = j/steps*pi/2
        t,z = bevel*(1-cos(a)), -bevel*sin(a)*.42
        def edge(nx,ny,x):
            light = (-.52*nx-.86*ny)*cos(a)
            c = ramp(lip,j/steps)
            c = mix(c,'#ffffff' if light>0 else '#051536', abs(light)*.48)
            reflection = max(0, light*.76+sin(a)*.65)**15
            return mix(c,'#ffffff',glint*(reflection+.65*max(0,cos(2*a-.75))**48))
        band(*last,t,z,edge)
        last = (t,z)
    mask = blank()
    ImageDraw.Draw(mask).polygon(contour(ring,bevel-.35,last[1]),255)
    im.paste(face,(0,0),mask)


STEEL = [(0,'#344355'),(.05,'#fdfefe'),(.16,'#b6c3ce'),(.3,'#647383'),
         (.54,'#25303b'),(.85,'#485361'),(.93,'#99a7b4'),(1,'#273240')]
CHROME = [(0,'#29343e'),(.14,'#b5c5d7'),(.25,'#fff'),(.46,'#6a7888'),
          (.68,'#f2f6fb'),(1,'#a4afbe')]


def radial(im, center, radius, stops, metal=0, pitch=0):
    """Turned metal with axial reflections and radial tool marks."""
    r = round(radius*AA)
    def surface(x,y):
        x,y = 2*x-1,2*y-1
        a = atan2(y,x)
        t = hypot(x,y)
        c = ramp(stops,t)
        f = metal*(.48*cos(2*a+1.3)+.24*sin(5*a)+.35*cos(4*a-.8))
        f += .06*sin(t*pitch) if pitch else 0
        return mix(c,'#fff' if f>0 else '#050d1a',abs(f))
    disk = field((2*r,2*r),surface,2*r if pitch else 120)
    m = Image.new('L',disk.size)
    ImageDraw.Draw(m).ellipse((0,0,2*r-1,2*r-1),255)
    im.paste(disk,sc((center[0]-radius,center[1]-radius)),m)


def glass():
    im = studio()
    upper = fillet([(258,187,71),(829,187,71),(829,473,23),(258,473,23)])
    lower = fillet([(258,513,23),(829,513,23),(829,795,71),(258,795,71)])
    jaw = fillet([(170,361,38),(324,361,17),(324,417,16),(246,417,16),
                  (246,569,16),(324,569,16),(324,625,17),(170,625,38)])
    ground(im,ImageChops.lighter(silhouette(lower,44),silhouette(upper,44)))
    wall = [(0,'#305883'),(.08,'#a4dcfa'),(.19,'#2a5583'),(.38,'#132d58'),
            (.66,'#396f9a'),(.85,'#77cbf6'),(.94,'#d9fbff'),(1,'#254575')]
    rim = [(0,'#142a58'),(.09,'#a9dfff'),(.15,'#fbffff'),(.26,'#67b9f4'),
           (.42,'#366aab'),(.73,'#b6ecff'),(.89,'#e9ffff'),(1,'#7cb3df')]
    for top,ring in [(True,upper),(False,lower)]:
        def frost(x,y):
            t=(y*1024-(187 if top else 513))/282
            pal = ([(0,'#c5ecff'),(.16,'#8dcef9'),(.53,'#5196e2'),(.89,'#225cad'),(1,'#0c305c')]
                   if top else [(0,'#112c58'),(.17,'#204881'),(.57,'#346fbd'),(.9,'#72baf2'),(1,'#cef7ff')])
            c = ramp(pal,t)
            c = mix(c,'#001f52',max(0,(x-.44)*.86))
            edge = min(x*1024-286,801-x*1024,t*282-22,255-282*t)
            c = mix(c,'#d0fbff',.45*max(0,1-abs(edge)/28)**2)
            u = x+.54*y
            shine = ramp([(0,'#111'),(.55,'#999'),(.71,'#888'),(.722,'#161616'),
                          (.87,'#151515'),(.89,'#333'),(.935,'#333'),(.94,'#000'),
                          (1.05,'#080808'),(1.21,'#aaa')],u)[0]/255
            return mix(c,'#ffffff',shine*.47)
        face = noise(field(im.size,frost,448),3)
        shell(im,ring,41,24,face,wall,rim,1.4)
        # Trapped internal reflections along the inside of the polished edge.
        d = ImageDraw.Draw(im)
        for w,c in [(24,'#e0faff'),(26,'#628bb5')]:
            pts=contour(ring,w,-10)
            d.line(pts+[pts[0]], c, AA)
    d = ImageDraw.Draw(im)
    d.rounded_rectangle(sc((243,479,828,505)),AA*8,'#172235')
    beam = blank()
    ImageDraw.Draw(beam).rounded_rectangle(sc((212,484,834,500)),8*AA,255)
    for rad,c,o in [(39,'#ff3812',.95),(18,'#ff450c',1),(7,'#ff5200',1),(0,ORANGE,1)]:
        shade(im,beam,c,rad*AA,opacity=o)
    for w,c in [(10,'#ff7622'),(6,'#ffba47'),(2,'#fffbc8')]:
        d.line(sc((220,492,831,492)),c,w*AA)
    ground(im,silhouette(jaw,24),.68)
    metal = noise(noise(grad(im.size,[(.15,'#738291'),(.18,'#e2e8ef'),(.20,'#bbc5cf'),
                           (.26,'#8997a6'),(.314,'#e5e8eb')],True),9,1),9,9)
    shell(im,jaw,23,9,metal,STEEL,CHROME)
    for y in (390,596):
        radial(im,(210,y),18,[(0,'#7f8a95'),(.54,'#e8ecf1'),(.61,'#192330'),(.8,'#313843'),(1,'#fcffff')],.43)
        d.regular_polygon((*sc((210,y)),6*AA),6,rotation=15,fill='#232a36')
    d.rounded_rectangle(sc((185,453,227,531)),16*AA,'#e0e7ed')
    d.rounded_rectangle(sc((185,452,227,528)),16*AA,'#182333')
    d.rounded_rectangle(sc((197,466,215,514)),9*AA,ORANGE)
    d.rounded_rectangle(sc((201,470,211,510)),5*AA,'#ffb440')
    return im


def ceramic():
    # A dovetail key with a narrow neck and radiused internal corners.
    def key(g):
        return [(448-g,454-g,23),(370-g,318-g,24),
                (654+g,318-g,24),(576+g,454-g,23)]
    white = fillet([(224,203,60),(800,203,60),(800,454,26)]+key(0)[::-1]+[(224,454,26)])
    blue = fillet([(224,461,26)]+key(-6)+[(800,461,26),(800,745,60),(224,745,60)])
    im = studio()
    mask = silhouette(rect3((224,203,800,745),60),86)
    base = blank('RGB')
    base.paste('#102454',(0,0,*base.size))
    ivory = noise(field(im.size,lambda x,y:mix('#ffffff','#b8c6d5',.96*x+.8*y-.45)),3)
    shell(base,white,85,20,ivory,[(0,'#909da9'),(.82,'#7d8797'),(1,'#4c5260')],
          [(0,'#929ead'),(.4,'#e9eff4'),(1,'#f4f7fa')],.46)
    sapphire = noise(field(im.size,lambda x,y:mix('#4389ff','#04218e',x*.81+y*.83-.39)),4)
    # Clip the extrusion where the tenon is buried in the mortise.
    joint = base.copy()
    shell(joint,blue,85,20,sapphire,[(0,'#061f7e'),(.64,'#081d61'),(.9,'#091e65'),(1,'#051339')],
          [(0,'#0a2692'),(.46,'#5082fb'),(1,'#2353dd')],.43)
    exposed = silhouette(blue)
    ImageDraw.Draw(exposed).rectangle(sc((220,494,804,840)),255)
    base.paste(joint,(0,0),exposed)
    # Copper registration pin countersunk into the blue tenon.
    radial(base,(512,393),46,[(0,'#0a1641'),(.79,'#061437'),(.94,'#0b215c'),(1,'#729aff')],.27)
    radial(base,(512,392),36,[(0,'#ff6c24'),(.71,'#e8470e'),(.77,'#ff8b47'),(.82,'#fff3c3'),
                              (.93,'#cc3809'),(1,'#632111')],.52,115)
    base.putalpha(mask)
    obj=base.rotate(15,BC)
    ground(im,obj.getchannel('A'))
    im.paste(obj,(0,0),obj)
    return im


def roller():
    """Orthographic lathe. For each ordinate, project the near half of a cylinder."""
    body = blank('RGBA')
    squash = .39
    steel = [(0,'#192536'),(.018,'#75808d'),(.062,'#cdd6dc'),(.14,'#fff'),
             (.19,'#f2f6fa'),(.29,'#adbac6'),(.48,'#616e7d'),(.61,'#323b47'),
             (.72,'#19202a'),(.77,'#26323f'),(.92,'#a0afbb'),(.988,'#4d5a6c'),(1,'#171b25')]
    black = [(0,'#05080b'),(.038,'#242931'),(.13,'#414953'),(.25,'#252b32'),
             (.51,'#13171c'),(.83,'#020406'),(.97,'#1b2028'),(1,'#050608')]
    gold = [(0,'#67310a'),(.04,'#edae50'),(.16,'#fff7cb'),(.28,'#edb561'),
            (.55,'#a76425'),(.77,'#502810'),(.94,'#e3a755'),(1,'#63320b')]
    orange = [(0,'#96351a'),(.14,'#ffab61'),(.42,'#ff571b'),(.78,'#aa2a08'),(1,'#ff6831')]

    def turn(y, start, end, r, material, knurl=False):
        # Vary the projected x coordinate across the visible half circle.
        w,h = sc((end-start,r*2))
        tone = grad((w,h),material)
        tone = noise(tone,9 if material==steel else 4, 3)
        if knurl:
            tool = Image.new('L',(w,h))
            groove = [35,18,-38,-48,-16,-4,7,39,55,23,12,3,-4,-26,-47,-21]
            tool.putdata([128+groove[(i+int(2*r*atan2(j-h/2,sqrt(max(0,h*h/4-(j-h/2)**2)))))%16]//2
                          +groove[(i-int(2*r*atan2(j-h/2,sqrt(max(0,h*h/4-(j-h/2)**2)))))%16]//2
                          for j in range(h) for i in range(w)])
            tone = ImageChops.add(tone,tool.convert('RGB'),offset=-128)
        for j in range(h):
            v = (j+.5)*2/h-1
            x = round((start-squash*r*sqrt(1-v*v))*AA)
            body.paste(tone.crop((0,j,w,j+1)),(x,round((y-r)*AA)+j))
        # Front cap drawn as a projected ellipse.
        n = round(2*r*AA)
        cap = Image.new('RGB',(n,n))
        radial(cap,(r,r),r,[(0,'#1c2430'),(.86,'#111822'),(.94,'#313844'),
                            (.96,'#131922'),(.986,'#b1bac5'),(1,'#222933')],.4)
        m = Image.new('L',cap.size)
        ImageDraw.Draw(m).ellipse((0,0,n-1,n-1),255)
        cap.putalpha(m)
        cap = cap.resize((round(n*squash),n),L)
        body.alpha_composite(cap,sc((end-r*squash,y-r)))

    def bearing(x,y,r):
        n = 2*r*AA
        cap = Image.new('RGB',(n,n))
        radial(cap,(r,r),r,[(0,'#131b25'),(.29,'#060a0f'),(.34,'#353942'),(.364,'#0d0f15'),
                            (.39,'#f4f7f9'),(.43,'#59616b'),(.48,'#b3c0cc'),(.76,'#d9e0e3'),
                            (.8,'#5d6870'),(.83,'#10151f'),(.91,'#0c1015'),(.97,'#747f8c'),
                            (1,'#f2fbff')],.89,270)
        m = Image.new('L',cap.size)
        ImageDraw.Draw(m).ellipse((0,0,n-1,n-1),255)
        cap.putalpha(m)
        cap = cap.resize((round(n*squash),n),L)
        body.alpha_composite(cap,sc((x-r*squash,y-r)))

    for y in [377,645]:
        # A recessed arbor, turned shoulders and replaceable roller sleeves.
        turn(y,247,311,79,steel)
        turn(y,275,291,86,black)
        turn(y,292,326,123,steel)
        turn(y,309,320,124,black)
        turn(y,320,331,125,orange)
        turn(y,331,667,128,steel if y==377 else black)
        turn(y,655,675,129,black)
        if y==377:
            turn(y,667,679,130,steel)
            turn(y,679,711,130,black)
            turn(y,710,719,129,orange)
            turn(y,719,742,128,steel)
        else:
            turn(y,665,674,131,gold)
            turn(y,674,731,132,gold,True)
            turn(y,731,743,131,gold)
        bearing(743,y,111)
        turn(y,747,782,37,black)
        turn(y,779,786,36,steel)
        bearing(786,y,31)
    # Enamel fiducial sunk in the upper ring.
    d = ImageDraw.Draw(body)
    d.rounded_rectangle(sc((638,342,671,392)),AA*6,'#0a101a')
    d.rounded_rectangle(sc((641,345,668,389)),AA*4,'#fa5417')
    body=body.rotate(-30,BC)
    im=studio()
    ground(im,body.getchannel('A'))
    im.paste(body,(0,0),body)
    return im


@lru_cache(maxsize=256)
def font(px,weight,family):
    filename = {'sans':'SFNS','mono':'SFNSMono','serif':'NewYork'}[family]
    face=ImageFont.truetype('/System/Library/Fonts/'+filename+'.ttf',px)
    axes={'sans':[100,24,400,weight],'mono':[294,weight],'serif':[56,weight,0]}
    face.set_variation_by_axes(axes[family])
    return face


class Canvas:
    """Drawing coordinates are in points, using a shared optical baseline."""
    def __init__(self,w,h,bg='white',scale=3):
        self.s=scale
        self.im=Image.new('RGB',sc((w,h),scale),bg)
        self.d=ImageDraw.Draw(self.im)

    def box(self,b,r,color,edge=None,width=1):
        self.d.rounded_rectangle(sc(b,self.s),round(r*self.s),color,edge,round(width*self.s))

    def circ(self,x,y,r,c,edge=None,width=1):
        self.d.ellipse(sc((x-r,y-r,x+r,y+r),self.s),c,edge,round(width*self.s))

    def line(self,points,c,w=1):
        p=path(points,self.s)
        self.d.line(p,c,max(1,round(w*self.s)),joint='curve')

    def poly(self,points,c):
        self.d.polygon(path(points,self.s),c)

    def text(self,x,y,msg,size,c=INK,weight=450,align='l',family='sans'):
        f=font(round(size*self.s),weight,family)
        # Align labels on their cap centres, including mixed-case strings.
        cap=f.getbbox('H',anchor='ls')
        self.d.text((round(x*self.s),round(y*self.s-cap[1]/2)),msg,c,f,anchor=align+'s')

    def mono(self,x,y,msg,size,c=GREY,align='l',weight=550):
        self.text(x,y,msg,size,c,weight,align,'mono')

    def paste(self,src,b,r=0,shadow=0):
        x,y,X,Y=sc(b,self.s)
        size=X-x,Y-y
        mask=Image.new('L',size)
        ImageDraw.Draw(mask).rounded_rectangle((0,0,size[0]-1,size[1]-1),r*self.s,255)
        if shadow:
            pad=ceil(self.s*shadow*2.7)
            shade(self.im,ImageOps.expand(mask,pad),'#051122',shadow*self.s,
                  (x-pad,y-pad+round(.6*shadow*self.s)),.22)
        self.im.paste(src.resize(size,L),(x,y),mask)


def squircle(n):
    m=Image.new('L',(n*2,)*2)
    d=ImageDraw.Draw(m)
    for j in range(n*2):
        a=round(n*(1-abs((j+.5)/n-1)**5)**.2)
        if a:
            d.line((n-a,j,n+a-1,j),255)
    return m.resize((n,n),L)


def wallpaper(dark):
    def glow(x,y):
        c=mix('#10131f' if dark else '#a9d4f4','#06080c' if dark else '#ffe0d2',x*.75+y*.25)
        for i,(dx,dy,r) in enumerate([(.01,1.69,1.29),(.96,-.61,1.32),(.57,1.95,1.53)]):
            t=hypot(2.6*(x-dx),y-dy)-r
            if t<0:
                u=['#33465d','#383746','#161f2a'] if dark else ['#939fe2','#fff1db','#b9d2ef']
                c=mix(c,u[i],.77*max(0,1+t*1.7))
            else:
                c=mix(c,'#000' if dark else '#9fa1cb',.28*max(0,1-t*4))
            c=mix(c,'#8b95aa' if dark else '#fff',.34*max(0,1-abs(t)*56))
        return c
    return noise(field((2400,880),glow,540),1.6)


def compare(icons):
    c=Canvas(2400,1760,scale=1)
    for row in range(2):
        y=row*880
        c.im.paste(wallpaper(row),(0,y))
        ink,sub=('#f3f6fb','#b0bac9') if row else ('#121c2a','#414e67')
        c.text(104,y+83,'SeamRoll',49,ink,720)
        c.line([(368,y+62),(368,y+103)],sub,2)
        c.mono(406,y+83,['DAYLIGHT','OBSIDIAN'][row],26,sub)
        c.mono(2296,y+83,'APP ICON    /    512 PX  +  60 PX',23,sub,'r')
        for i,(im,title) in enumerate(zip(icons,['Optical Glass Prism','Splice Roller','Ceramic Dovetail'])):
            x=472+728*i
            for n,cy in [(512,425),(60,787)]:
                m=squircle(n)
                pos=x-n//2,y+cy-n//2
                pad=n//8
                shade(c.im,ImageOps.expand(m,pad),'#000713',n*.048,
                      (pos[0]-pad,pos[1]-pad+round(n*.026)),.34)
                c.im.paste(im.resize((n,n),L),pos,m)
            c.text(x,y+721,chr(65+i)+'   /   '+title,31,ink,590,'m')
    return c.im


# The sample screenshots form one continuous illustrated travel journal.
@lru_cache(maxsize=2)
def landscape(evening=False):
    rng=Random(172+evening)
    c=Canvas(360,400)
    sea=291
    sky=['#518bac','#b3d2da','#fae2be','#ffa56f'] if not evening else [
         '#153352','#5c9db6','#ffd797','#ff8c67']
    c.im.paste(grad(c.im.size,[(0,sky[0]),(.29,sky[1]),(.49,sky[2]),(.74,sky[3])]),(0,0))
    # Wisps of cloud at sunrise.
    haze=Image.new('L',c.im.size)
    h=ImageDraw.Draw(haze)
    for _ in range(55):
        x,y=rng.choice([28,349])+rng.gauss(0,65),rng.uniform(93,222)
        for j in range(12):
            u,v=x+rng.gauss(0,24),y+rng.gauss(0,1.2)
            w=rng.uniform(4,39)
            h.ellipse(sc((u-w,v-1,u+w,v+1.5),3),rng.randint(40,110))
    shade(c.im,haze,'#fff6de',4)
    sun=277 if not evening else 124
    c.circ(sun,136,32,'#fa693a' if not evening else '#fff2c0')

    def fractal(length,scale):
        vals=[0.]*length
        step=256
        while step:
            start=rng.uniform(-1,1)
            for x in range(0,length,step):
                end=rng.uniform(-1,1)
                for j in range(min(step,length-x)):
                    vals[x+j]+=scale*(start+(end-start)*j/step)
                start=end
            scale*=.58
            step//=2
        return vals

    def ridge(height,amp,color,foot,trees=0):
        m=Image.new('L',c.im.size)
        d=ImageDraw.Draw(m)
        ridge_noise=fractal(1080,amp)
        for j,n in enumerate(ridge_noise):
            y=3*(height(j/3)+n-rng.random()*trees)
            d.line((j,y,j,sea*3),255)
        fill=grad(c.im.size,[(.43,color),(.724,foot)])
        c.im.paste(fill,(0,0),m)

    if not evening:
        # Broken bands of snow on the sun-facing slopes of Fuji.
        rock=fractal(1080,3)
        for j,n in enumerate(rock):
            x=j/3
            slope=max(0,abs(x-152)-13)
            y=123+1.05*slope-.00245*slope*slope+n*.65
            color=mix('#234368','#cb7970',.65 if x>159 else .12)
            c.line([(x,y),(x,sea)],color,.5)
        for _ in range(2200):
            x=rng.uniform(-1,1)
            _ = rng.random()  # Keep the seeded grain independent of shading edits.
            start=152+x*14
            depth=rng.uniform(53,161)
            end=start+depth*x*1.68
            pts=[]
            for j in range(17):
                t=(j+1)/17
                u=start+(end-start)*t**1.25+rng.gauss(0,.6)*t
                v=124+depth*t
                if v<123+max(0,abs(u-152)-13)*.97-.002*abs(u-152)**2:
                    break
                pts.append((u,v))
            if len(pts)<2:
                continue
            color=mix('#203e63','#bf756c',.62 if x>.12 else rng.uniform(0,.29))
            c.line(pts,color,rng.uniform(.3,2.3))
            snow=mix('#91b3ca','#fff3df',rng.uniform(.5,.98) if x>-.16 else rng.uniform(.1,.64))
            c.line(pts[:max(2,int(17*(30+9*sin(x*31)+rng.gauss(0,8))/depth))],snow,rng.uniform(.4,1.6))
        for x in range(139,166):
            c.line([(x,122+rock[x*3]*.5+rng.random()*1.5),(x,126+rng.random()*6)],'#ffeed9' if x>151 else '#c2d5dc',1)
    ridge(lambda x:218-abs(170-x)*.19,23,'#675679','#f0a18b')
    ridge(lambda x:227+(x-180)*.16,26,'#535476','#efa893',1)
    ridge(lambda x:250-(x-155)*.21,16,'#394d6e','#df9685',1.5)
    ridge(lambda x:256+(x-140)*.19,13,'#203e57','#ae7a73',2)
    ridge(lambda x:279-abs(170-x)*.15,9,'#10283b','#314058',4)
    water=grad((1080,327),[(0,'#edac8d'),(.23,'#e2cac1'),(.53,'#7196a9'),(1,'#204669')])
    c.im.paste(water,(0,873))
    for j in range(327):
        dy=j/3
        y=sea+dy
        for i in range(9):
            x=rng.uniform(-24,360)
            color=mix('#173653','#fdd7ac',rng.random()*.61)
            c.line([(x,y),(x+rng.uniform(1,36),y)],color,.33)
        for i in range(4):
            x=sun+rng.gauss(0,6+dy*.25)
            c.line([(x,y),(x+rng.uniform(1,10),y)],rng.choice(['#ffac72','#ffe8c2']),.44)
    dark='#0c2435'
    if evening:
        # Vermilion lakeside torii.
        for x,k in [(220,1),(296,-1)]:
            c.line([(x,351),(x+k*6,213)],dark,13)
            c.line([(x+1,345),(x+1+k*6,215)],'#e64923',8)
            c.line([(x,350),(x+k,329)],dark,14)
        c.box((196,241,320,248),1,'#a5331c')
        c.poly([(185,199),(258,206),(331,199),(322,217),(194,217)],'#c74320')
        c.line([(179,196),(212,200),(258,202),(304,200),(337,196)],dark,8)
        c.box((251,210,265,243),1,'#b42e12')
        c.box((249,215,267,236),1,dark)
    for left in [False,True]:
        length=90 if left else 74
        for j in range(length):
            x=j if left else 360-j
            y=(337 if left else 376)+j*.39
            ht=(length-j)*rng.uniform(.36,1.12)+rng.random()*7
            c.line([(x,y-ht),(x,403)],dark,.9)
            for k in range(11):
                yk=y-ht+ht*k/11
                w=ht*.012*(k+1)
                c.poly([(x,yk-ht*.08),(x-w,yk+ht*.11),(x+w,yk+ht*.12)],dark)
    for x,y,w in [(74,113,6),(92,108,4),(58,101,3),(230,87,3)]:
        c.line([(x-w,y-2),(x,y),(x+w,y-3)],dark,.85)
    return noise(c.im,9)


def journal():
    c=Canvas(320,1080,'#fffaf1')
    c.text(16,21,'Waypoint',21,'#142d41',730,'l','serif')
    c.mono(300,22,'FIELD NOTES    07',9,'#5f6466','r')
    c.paste(landscape(),(0,42,320,398))
    c.mono(160,67,'Y A M A N A S H I     /     J A P A N',9,'#102e42','m',650)
    c.text(160,105,'Mount Fuji',46,'#10283b',580,'m','serif')
    c.mono(17,420,'01   /   LAKE KAWAGUCHI',10,'#a34223')
    c.text(17,451,'The northern shore',29,'#162e3e',570,'l','serif')
    for j,t in enumerate(['Before the first ferry leaves the pier,','the lake is still enough to hold a second','mountain. Follow the path through the','pines for a clear view across the water.']):
        c.text(17,483+20*j,t,14,'#38434a',420)
    c.paste(landscape(True),(17,570,303,888))
    c.mono(17,912,'02   /   AT THE WATER’S EDGE',10,'#a34223')
    c.text(17,945,'The floating gate',30,'#162e3e',570,'l','serif')
    for j,t in enumerate(['By dusk the trail is almost empty.','Across the bay, a vermilion gate catches','the last light before the valley turns blue.']):
        c.text(17,981+j*20,t,14,'#38434a',420)
    return c.im


def glyph(c, name, x, y, color, size=22, weight=1.85):
    k=size/24
    def pt(a,b):
        return x+a*k,y+b*k
    def line(*coords,w=weight):
        c.line([pt(*p) for p in coords],color,w*k)
        for p in coords:
            c.circ(*pt(*p),w*k/2,color)
    def box(a,b,u,v,r=2):
        c.box((*pt(a,b),*pt(u,v)),r*k,None,color,weight*k)
    def circ(a,b,r,filled=False):
        c.circ(*pt(a,b),r*k,color if filled else None,color,weight*k)
    if name in ('plus','minus','x'):
        if name=='x':
            line((-7,-7),(7,7))
            line((-7,7),(7,-7))
        else:
            line((-8,0),(8,0))
            if name=='plus':
                line((0,-8),(0,8))
    elif name=='check':
        line((-8,0),(-2,6),(8,-6),w=3)
    elif name in ('up','down','next'):
        if name=='next':
            line((-3,-6),(3,0),(-3,6),w=2.6)
        else:
            s=1 if name=='down' else -1
            line((-7,-3*s),(0,4*s),(7,-3*s))
    elif name in ('undo','redo'):
        a=1 if name=='undo' else -1
        line((-3*a,-9),(-9*a,-3),(-3*a,3))
        line((-9*a,-3),(3*a,-3),(7*a,-2),(9*a,1),(9*a,4),(7*a,7),(4*a,8),(-1*a,8))
    elif name=='share':
        line((-5,-3),(-9,-3),(-9,10),(9,10),(9,-3),(5,-3))
        line((0,3),(0,-11))
        line((-5,-6),(0,-11),(5,-6))
    elif name=='crop':
        line((-7,-10),(-7,7),(10,7))
        line((-10,-7),(7,-7),(7,10))
        line((-3,3),(3,-3),w=1.5)
    elif name=='blur':
        for i in range(-2,3):
            for j in range(-2,3):
                if i*i+j*j<7:
                    circ(i*4.65,j*4.65,1.54-.27*i,True)
    elif name=='card':
        box(-10,-9,10,9,3)
        circ(4,-3,1.45,True)
        line((-9,5),(-3,-1),(1,3),(4,1),(9,6))
    elif name=='gear':
        coords=[]
        for t in range(8):
            for delta,r in [(-.5,8),(-.29,8.6),(-.21,10.8),(.21,10.8),(.29,8.6)]:
                a=(t+delta)*pi/4
                coords.append((r*cos(a),r*sin(a)))
        line(*coords,coords[0],w=1.55)
        circ(0,0,4)
    elif name=='loupe':
        circ(-2,-2,7.5)
        line((3.7,3.7),(10,10),w=2.6)
        line((-5,-2),(1,-2))
        line((-2,-5),(-2,1))
    elif name=='move':
        for i in (-3,3):
            for j in (-6,0,6):
                circ(i,j,1.65,True)
    elif name=='ghost':
        box(-10,-10,4,4,3)
        box(-4,-4,10,10,3)
    elif name=='globe':
        circ(0,0,10)
        c.d.ellipse(sc((*pt(-4.3,-10),*pt(4.3,10)),c.s),None,color,round(k*weight*c.s))
        line((-9,0),(9,0))
    elif name=='shield':
        line((0,-10),(9,-7),(8,2),(6,6),(0,10),(-6,6),(-8,2),(-9,-7),(0,-10))
        line((-4,0),(-1,3),(4,-3))
    elif name=='star':
        p=[pt((10 if i%2==0 else 5)*sin(i*pi/5),-(10 if i%2==0 else 5)*cos(i*pi/5)) for i in range(10)]
        c.poly(p,color)
    elif name=='bolt':
        c.poly([pt(*p) for p in [(2,-11),(-8,2),(-1,2),(-3,11),(8,-3),(1,-3)]],color)
    elif name=='film':
        box(-10,-10,10,10)
        for i in [-6,6]:
            line((i,-9),(i,9))
            for j in [-4,0,4]:
                line((i,j),(i*1.5,j),w=1.4)
    elif name=='infinity':
        line(*[(10*cos(i*pi/32),5.2*sin(i*pi/16)) for i in range(65)],w=2.2)


def toggle(c,x,y,on=True):
    c.box((x-24,y-14,x+24,y+14),14,ORANGE if on else '#c8c9cc')
    c.circ(x+(10 if on else -10),y,12,'white')


def status(c,dark=False):
    ink='white' if dark else '#090b0e'
    c.text(57,28,'9:41',16,ink,660,'m')
    c.box((138,11,252,43),16,'#030304')
    c.circ(232,27,6,'#0c0d12')
    c.circ(232,27,3,'#121a2c')
    for j in range(4):
        c.box((277+4.2*j,33-4-j*2.4,280+4.2*j,33),1,ink)
    for r in (4,8,12):
        c.d.arc(sc((307-r,34-r,307+r,34+r),c.s),222,318,ink,7)
    c.box((323,22,347,34),3,None,ink,1)
    c.box((325,24,345,32),1.5,ink)
    c.box((348.5,26,350,30),1,ink)


def bar(c,dark=False):
    ink='white' if dark else INK
    c.box((14,56,99,92),18,'#313238' if dark else 'white')
    glyph(c,'plus',35,74,ink,19,2.2)
    c.text(52,74,'Add',16,ink,570)
    glyph(c,'undo',168,74,ink,21)
    glyph(c,'redo',215,74,'#606369' if dark else '#a9aeb7',21)
    c.box((275,56,376,92),18,'#da491b')
    glyph(c,'share',296,74,'white',17,2.1)
    c.text(313,74,'Export',16,'white',620)


def tools(c,dark=False,active=None):
    for j,(icon,text) in enumerate([('crop','Auto-Crop Bars'),('blur','Blur'),('card','Share Card'),('gear','Settings')]):
        x=[63,156,245,335][j]
        col=ORANGE if active==j else ('#e6e7eb' if dark else '#242932')
        glyph(c,icon,x,769,col,23)
        c.text(x,797,text,11.6,col,550,'m')


def dock(c,page,collapsed=False,dark=False):
    top=706 if collapsed else 583
    ink='white' if dark else INK
    bg='#212327' if dark else '#fff'
    c.box((0,top,390,865),24,bg)
    c.box((174,top+7,216,top+11),2,'#787b80' if dark else '#c6c9cf')
    glyph(c,'film',28,top+26,ink,18)
    c.text(45,top+26,'3 captures',14,ink,630)
    c.mono(335,top+26,'1179 × 3980',11,'#797f89','r')
    glyph(c,'up' if collapsed else 'down',358,top+26,ink,17,2.7)
    if not collapsed:
        for i,off in enumerate((0,298,565)):
            x=16+98*i
            y=629
            if i==0:
                c.box((x-3,y-3,x+85,y+107),11,None,ORANGE,2.4)
            snippet=page.crop(sc((0,off,320,off+406),3))
            c.paste(snippet,(x,y,x+82,y+104),8)
            c.box((x,y,x+82,y+104),8,None,'#999fa7',.5)
            c.box((x+4,y+4,x+28,y+21),5,'#151c27')
            c.mono(x+16,y+12.5,'0'+str(i+1),10.5,'white','m')
            c.circ(x+71,y+12,8,'#151c27')
            glyph(c,'x',x+71,y+12,'white',11,2.8)
            c.box((x+3,y+80,x+20,y+101),5,'#253042')
            glyph(c,'move',x+11.5,y+90,'white',16)
            if i<2:
                c.circ(x+82,y+88,10,'#218465','white',2)
                glyph(c,'check',x+82,y+88,'white',12,3)
        c.box((311,629,387,733),9,'#edf0f4')
        glyph(c,'plus',349,681,GREY,23)
    c.line([(14,747),(376,747)],'#42454c' if dark else '#dedfe4',.6)
    tools(c,dark)


def laser(c,sy,number='01'):
    c.line([(20,sy),(370,sy)],'#fc4b14',3.2)
    c.line([(20,sy),(370,sy)],'#ffb244',.95)
    c.box((6,sy-12,43,sy+12),8,'#dd4614')
    c.mono(24.5,sy,number,13,'white','m',690)
    c.circ(360,sy,19,'#dc481b','white',2)
    glyph(c,'loupe',360,sy,'white',21,2.4)


def bench(page,state):
    dark=state==2
    c=Canvas(390,844,'#101114' if dark else '#e9ecf1')
    status(c,dark)
    bar(c,dark)
    for i in range(74):
        y=112+i*8
        w=10 if i%5==0 else 5
        for x,k in [(11,1),(379,-1)]:
            c.line([(x,y),(x+k*w,y)],'#535860' if dark else '#a9b0be',.7)
    if state==2:
        crop_view(c,page)
        return c
    c.paste(page.crop((0,0,960,1860)),(35,108,355,728),6,5)
    c.box((383,161,385,298),1,'#949ba6')
    if state==0:
        laser(c,309)
        dock(c,page)
    else:
        loupe(c,page)
        dock(c,page,True)
    return c


def loupe(c,page):
    shade(c.im,Image.new('L',(1170,1800),255),'#19212e',0,(0,315),.48)
    c.box((99,122,291,154),16,'#151b24')
    c.mono(195,138,'SEAM 01 / 02    3×',13,'#ffffff','m')
    x,y=195,309
    c.circ(x,y,146,'#151b25','#eaeef4',2)
    c.circ(x,y,140,'#29323e','#697483',1)
    patch=page.crop(sc((61,157,149,245),3)).resize((792,792),BC)
    # Cyan and red displacements expose a three-pixel mismatch through the glass.
    r,g,b=patch.split()
    ghost=Image.merge('RGB',(ImageChops.offset(r,0,-9),g,ImageChops.offset(b,0,9)))
    c.paste(Image.blend(patch,ghost,.74),(63,177,327,441),132)
    for i in range(72):
        a=i*pi/36
        u=120 if i%3==0 else 129
        c.line([(x+u*cos(a),y+u*sin(a)),(x+135*cos(a),y+135*sin(a))],'#f4f6f9',1.3 if i%3==0 else .65)
    laser(c,y)
    for t in (-1,1):
        c.line([(x,y+t*5),(x,y+t*26)],'white',1.5)
        c.poly([(x-6,y+t*109),(x+6,y+t*109),(x,y+t*100)],'#fff')
    c.box((35,496,355,661),23,'#191d24')
    c.mono(195,518,'VERTICAL OFFSET',10.5,'#b8bfc8','m')
    for x,sign in [(93,'−'),(297,'+')]:
        c.box((x-45,537,x+45,581),13,'#363c46')
        c.text(x,559,sign+'1 px',17,'white',600,'m')
    c.mono(195,559,'+3 px',19,'#ff8b57','m')
    c.line([(51,595),(339,595)],'#43454a',.7)
    glyph(c,'ghost',64,627,'white')
    c.text(87,627,'Ghost overlap',16,'#fff',540)
    toggle(c,310,627)


def crop_view(c,page):
    c.paste(page.crop(sc((0,310,320,809),3)),(35,108,355,607),6)
    # Source navigation bars stay visible through the striped crop preview.
    for y in (108,565):
        c.box((35,y,355,y+42),3,'#49291f')
        for x in range(36,340,10):
            c.line([(x,y+41),(x+14,y+1)],'#773821',1.6)
        for v in (y,y+42):
            c.line([(33,v),(357,v)],'#ff7a40',1.5)
            for u in (35,355):
                c.circ(u,v,3.5,'#ff7a40')
        c.box((130,y+9,260,y+33),12,'#221610')
        c.mono(195,y+21,'− 59 PX' if y==108 else '− 34 PX',12,'#ff9c64','m')
    c.text(53,129,'9:41',13,'#ffd8be',610)
    c.box((311,124,337,134),2,None,'#ffd8be',1)
    c.box((313,126,332,132),1,'#ffd8be')
    c.box((46,581,115,587),3,'#ffd8be')
    c.box((275,581,344,587),3,'#ffd8be')
    laser(c,369,'02')
    c.box((0,610,390,863),23,'#212327')
    c.box((175,618,215,622),2,'#646870')
    c.text(19,647,'Auto-Crop Bars',19,'#fff',650)
    c.box((295,630,372,665),18,ORANGE)
    c.text(333,647,'Apply',15,'white',610,'m')
    for i,t in enumerate(['Status bars','Home indicators']):
        y=687+38*i
        c.text(20,y,t,15,'#f3f3f3',470)
        c.mono(305,y,'59 px' if not i else '34 px',12,'#bdc3cc','r')
        toggle(c,347,y)
    c.line([(15,747),(375,747)],'#41444d',.5)
    tools(c,True,0)


def settings(price):
    c=Canvas(390,844,'#f2f2f7')
    status(c)
    blue='#0064d9'
    c.text(368,74,'Done',17,blue,620,'r')
    c.text(20,114,'Settings',34,'#090a0b',710)
    c.box((16,149,374,311),14,'white')
    def row(y,symbol,color,label,value='',chevron=True):
        c.box((31,y-14,59,y+14),6.5,color)
        glyph(c,symbol,45,y,'white',20,1.95)
        c.text(72,y,label,16.5,'#101115',430)
        if value:
            c.text(338,y,value,16,'#7a7b81',410,'r')
        if chevron:
            glyph(c,'next',352,y,'#b4b6bf',17)
    row(176,'globe','#1678fc','Language','English')
    row(230,'shield','#279a73','Privacy Policy')
    row(284,'star','#ff9d00','Rate SeamRoll')
    for y in [203,257,413]:
        c.line([(72,y),(374,y)],'#d2d2d7',.55)
    c.text(31,338,'OUTPUT',12,'#73747c',520)
    c.box((16,357,374,642),14,'white')
    row(385,'film','#5755d7','Export Format',chevron=False)
    c.box((224,369,360,401),9,'#e8e8ed')
    c.box((226,371,292,399),7,'white','#d8d8dc',.55)
    c.text(259,385,'PNG',13,INK,620,'m')
    c.text(325,385,'PDF',13,INK,450,'m')
    row(441,'card','#168cb6','Share Card','Preview')
    card=Canvas(326,157,'#e0ebeb')
    card.paste(landscape(),(0,-48,326,314))
    card.box((15,13,111,33),10,'#183244')
    card.mono(63,23,'3 CAPTURES',10.5,'white','m')
    card.text(15,51,'Mount Fuji',27,'#10283b',610,'l','serif')
    card.circ(297,128,17,'#fff')
    glyph(card,'share',297,128,INK,18)
    c.paste(card.im,(32,469,358,626),10)
    c.box((16,664,374,720),14,'white')
    row(692,'bolt',ORANGE,'Unlock SeamRoll Pro',price)
    c.text(195,753,'Processed on this iPhone',13,'#71737b',470,'m')
    c.text(195,776,'SeamRoll  1.0',12,'#898b94',440,'m')
    return c


def paywall(price):
    c=Canvas(390,844,'#fcfaf6')
    status(c)
    c.mono(20,78,'SEAMROLL  /  PRO',13,'#ad3b15',weight=700)
    c.circ(354,77,16,'#eae8e3')
    glyph(c,'x',354,77,INK,16,2.5)
    c.text(18,126,'The whole story.',41,'#141e2b',620,'l','serif')
    c.text(20,168,'Stitch as many screenshots as you need.',16,'#4c5058',430)
    # Compare the same panorama across a movable split.
    panorama=landscape().crop(sc((0,59,360,400),3)).resize((1170,1108),L)
    c.paste(panorama.crop((0,0,1170,735)),(0,194,390,439))
    for i,(top,h,shift) in enumerate([(0,77,0),(83,76,15),(165,80,32)]):
        piece=panorama.crop(sc((0,top+shift,159,top+h+shift),3))
        c.paste(piece,(0,194+top,159,194+top+h))
        if i:
            c.box((0,194+top-6,159,194+top),0,'#fcfaf6')
    for x,t in [(43,'BEFORE'),(348,'AFTER')]:
        c.box((x-32,207,x+32,228),10,'#152336')
        c.mono(x,217.5,t,10,'white','m')
    c.line([(159,194),(159,439)],'#ff692e',2.5)
    c.circ(159,316,16,'#fff')
    for k in (-1,1):
        c.poly([(159+4*k,311),(159+9*k,316),(159+4*k,321)],'#d84616')
    for i,(symbol,title,detail) in enumerate([
            ('infinity','Unlimited joins','No capture limit'),
            ('film','Full resolution','PNG and PDF export'),
            ('crop','Auto-Crop Bars','Clear the screen edges'),
            ('blur','Selective blur','Hide private details')]):
        x=20+(i%2)*183
        y=475+(i//2)*100
        glyph(c,symbol,x+11,y,ORANGE,24,2)
        c.text(x,y+27,title,16,INK,640)
        c.text(x,y+50,detail,13.2,'#5e616a',420)
    c.line([(20,548),(370,548)],'#ddd9d3',.7)
    c.line([(191,463),(191,642)],'#ddd9d3',.7)
    c.box((0,658,390,844),0,'#fff')
    c.line([(0,658),(390,658)],'#d2d3d5',.6)
    c.text(195,684,'Yours forever. No subscription.',14,'#4e545d',470,'m')
    c.box((18,706,372,763),17,'#d94516')
    c.text(195,734,'Unlock Pro   ·   '+price+' One-Time',17,'white',640,'m')
    c.text(112,793,'Restore Purchases',13.5,'#3e4653',540,'m')
    c.circ(208,793,1.5,'#8a8e96')
    c.text(281,793,'Privacy Policy',13.5,'#3e4653',540,'m')
    return c


def device(board,screen,x,y,dark):
    s=board.s
    screen.box((130,831,260,836),2.5,'#fff' if dark else '#080a0c')
    shadow=Image.new('L',sc((508,962),s))
    ImageDraw.Draw(shadow).rounded_rectangle(sc((50,50,458,912),s),s*59,255)
    for radius,opacity in [(15,.24),(4,.17)]:
        shade(board.im,shadow,'#142337',radius*s,sc((x-50,y-50+radius*.64),s),opacity)
    for side,top,h in [(-1,145,32),(-1,212,60),(-1,289,60),(1,233,98)]:
        left=x-2 if side<0 else x+404
        board.box((left,y+top,left+6,y+top+h),2,'#50565e','#171b21',.75)
    rim=grad(sc((408,862),s),[(0,'#6d747b'),(.008,'#e8edf0'),(.045,'#818993'),(.11,'#282a2e'),
                             (.24,'#acb2bc'),(.56,'#444850'),(.9,'#272b31'),(.97,'#a2aab3'),(1,'#eef3fa')])
    board.paste(rim,(x,y,x+408,y+862),61)
    board.box((x,y,x+408,y+862),61,None,'#212327',1.1)
    board.box((x+2.5,y+2.5,x+405.5,y+859.5),59,'#09090b','#424348',1.1)
    board.paste(screen.im,(x+9,y+9,x+399,y+853),53)


def overview(icon,price):
    page=journal()
    board=Canvas(2256,1124,scale=2)
    board.im.paste(grad(board.im.size,[(0,'#f6f8fa'),(.65,'#e6ebf1'),(1,'#dce2e9')]),(0,0))
    board.paste(icon,(48,33,112,97),15,3)
    board.text(130,65,'SeamRoll',43,'#111923',730)
    board.line([(342,49),(342,81)],'#afb6c1',1)
    board.text(366,66,'Stitch Screenshots',25,'#495564',470)
    board.mono(2208,66,'#33    /    iOS    /    ON-DEVICE PROCESSING',15,'#4b5666','r')
    board.line([(48,127),(2208,127)],'#c9d0d9',.9)
    titles=['Optical Bench + Filmstrip','Seam Loupe + Ghost Overlap','Dark Mode + Auto-Crop Bars',
            'Settings + Share Card','SeamRoll Pro']
    for i,title in enumerate(titles):
        x=48+438*i
        board.mono(x+4,169,'0'+str(i+1),18,'#d54315',weight=670)
        board.text(x+46,169,title,22,INK,610)
        screen=bench(page,i) if i<3 else settings(price) if i==3 else paywall(price)
        device(board,screen,x,206,i==2)
    return board.im


def save_checked(im,name,dimensions):
    dest=ROOT/(name+'.png')
    im.save(dest,format='PNG',compress_level=7)
    with Image.open(dest) as saved:
        saved.load()
        stats=ImageStat.Stat(saved)
        if (saved.mode!='RGB' or saved.size!=dimensions or
                min(stats.stddev)<12 or saved.getbbox()!=(0,0,*dimensions)):
            raise ValueError('Invalid render '+name)
        print(f'{dest.name}   {saved.width} × {saved.height}   {saved.mode}   '
              f'RGB standard deviations {tuple(round(n,1) for n in stats.stddev)}',flush=True)


def main():
    store_price='$9.99'  # Sample StoreKit displayPrice shared by both purchase surfaces.
    icons=[]
    for key,render in zip('abc',(glass,roller,ceramic)):
        im=render().resize((SIZE,SIZE),L)
        save_checked(im,'icon-option-'+key,(1024,1024))
        icons.append(im)
    save_checked(compare(icons),'icon-comparison',(2400,1760))
    save_checked(overview(icons[0],store_price),'ui-overview',(4512,2248))


if __name__=='__main__':
    main()
