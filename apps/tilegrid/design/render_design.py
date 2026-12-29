#!/usr/bin/env python3
"""TileGrid identity studies. Run with Python 3.9+ and Pillow 11.3 on macOS.

Geometry, material maps, drawings, symbols and wallpapers are generated here.
The only external assets are system fonts. All distances in the UI are points.
"""
from functools import lru_cache
from math import cos, sin, radians, pi, hypot, sqrt, exp, floor, ceil
from pathlib import Path
from random import Random
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageStat, ImageChops

OUT = Path(__file__).resolve().parent
LZ = Image.Resampling.LANCZOS
BIC = Image.Resampling.BICUBIC
SIZE = (1024, 1024)
GLAZES = {'blue': (31, 78, 158), 'clay': (196, 87, 59), 'ivory': (242, 231, 208)}


def noise(rng, w, h, size=SIZE):
    return Image.frombytes('L', (w, h), rng.randbytes(w*h)).resize(size, BIC)


def limestone():
    rng = Random(3201)
    maps = [noise(rng, w, h).tobytes() for w, h in
            [(7, 11), (22, 91), (97, 181), (390, 500), SIZE]]
    pixels = bytearray()
    for i, (a, b, c, d, e) in enumerate(zip(*maps)):
        y, x = divmod(i, 1024)
        v = (x*.32 + y*.68) / 1024
        grain = (a-128)*.019+(b-128)*.012+(c-128)*.012+(d-128)*.018+(e-128)*.038
        grain -= max(0, c+d+e-607)*.27
        pixels.extend((int(239-18*v+grain), int(234-20*v+grain), int(225-25*v+grain)))
    return Image.frombytes('RGB', SIZE, bytes(pixels))


def shadow(im, mask, specs, color=(54, 31, 15)):
    for x, y, blur, strength in specs:
        a = mask.filter(ImageFilter.GaussianBlur(blur)).point(lambda p: p*strength)
        im.paste(color, (x, y, x+mask.width, y+mask.height), a)


def offset(pts, gap):
    """Intersect adjacent inset lines on a clockwise (in screen space) polygon."""
    lines = []
    for (x, y), (u, v) in zip(pts, pts[1:]+pts[:1]):
        length = hypot(u-x, v-y)
        a, b = (y-v)/length, (u-x)/length
        lines.append((a, b, a*x+b*y+gap))
    result = []
    for (a, b, c), (d, e, f) in zip(lines[-1:]+lines[:-1], lines):
        det = a*e-b*d
        result.append(((c*e-b*f)/det, (a*f-c*d)/det))
    return result


def rounded(pts, r):
    """Minkowski sum of an inset polygon and a disk."""
    core = offset(pts, r)
    mask = Image.new('L', (2048, 2048))
    brush = ImageDraw.Draw(mask)
    brush.polygon([(round(2*x), round(2*y)) for x, y in core], 255)
    for i, (x, y) in enumerate(core):
        u, v = core[i-1]
        dx, dy = (y-v)*r/hypot(x-u, y-v), (u-x)*r/hypot(x-u, y-v)
        brush.polygon([(round(a*2), round(b*2)) for a, b in
                       [(x+dx, y+dy), (x-dx, y-dy), (u-dx, v-dy), (u+dx, v+dy)]], 255)
        brush.ellipse(((x-r)*2, (y-r)*2, (x+r)*2, (y+r)*2), 255)
    return mask.resize(SIZE, Image.Resampling.BOX)


def tile(im, pts, glaze, depth, radius, seed):
    """Extrude a footprint. Shade the pillowed top via edge distances and normals."""
    rng = Random(100+seed)
    rgb = GLAZES[glaze]
    matte = glaze == 'ivory'
    bevel = radius*.86
    mask = rounded(pts, radius)
    corners = offset(pts, radius)
    # Sweep the bottom rim up to the glaze. Each visible run traces one side.
    xs, ys = zip(*pts)
    x0, x1 = floor(min(xs))-3, ceil(max(xs))+4
    y0, y1 = floor(min(ys))-3, ceil(max(ys))+4
    mx, my = sum(xs)/len(xs), sum(ys)/len(ys)
    width = x1-x0
    swatch = Image.new('RGB', (width, y1-y0+depth))
    alpha = Image.new('L', swatch.size)
    pix, ap = swatch.load(), alpha.load()
    mp = mask.load()
    fields = [noise(rng, n, n, swatch.size).load() for n in (6, 22, 96, 320, width)]
    cloud, wave, ripple, grit, salt = fields
    lines = []
    for (x, y), (u, v) in zip(pts, pts[1:]+pts[:1]):
        a, b = (v-y)/hypot(u-x, v-y), (x-u)/hypot(u-x, v-y)
        lines.append((a, b, a*x+b*y))
    for x in range(x0, x1):
        ix = x-x0
        end = next((y for y in range(y1-1, y0-1, -1) if mp[x, y]), None)
        if end is None:
            continue
        a, b, _ = min(lines, key=lambda l: l[2]-l[0]*x-l[1]*end)
        for u, v in corners:
            if hypot(x-u, end-v) <= radius+1.5:
                a = min(1., max(-1., (x-u)/radius))
                break
        for k in range(depth+1):
            iy = end-y0+k
            t = k/depth
            fleck = (salt[ix, iy]-128)*.05+(grit[ix, iy]-128)*.032
            br = (.69-.24*a-.13*t-.23*t**7)
            glint = (7+10*max(0, -a)) * (1-t)**3
            if .73 < t < .94:
                glint += (24+fleck)*(.9-.32*a)
            pix[ix, iy] = tuple(int(ch*br+glint+fleck) for ch in rgb)
            ap[ix, iy] = mp[x, end] if k == depth else 255
        for y in range(y0, end+1):
            coverage = mp[x, y]
            if not coverage:
                continue
            iy = y-y0
            # Smooth distance at a rounded vertex, including acute miter cuts.
            d, e = 1e5, 1e5
            for a, b, c in lines:
                q = c-a*x-b*y
                if q < d:
                    if d < 1e5:
                        ax, ay = nx, ny
                    e, d, nx, ny = d, q, a, b
                elif q < e:
                    e, ax, ay = q, a, b
            if e < 2*radius and d < radius:
                a, b = ax, ay
                dot = a*nx+b*ny
                if abs(dot) < .999 and radius-e > dot*(radius-d):
                    v = (radius-e-dot*(radius-d))/(1-dot*dot)
                    u = radius-d-v*dot
                    dx, dy = u*nx+v*a, u*ny+v*b
                    z = max(.001, hypot(dx, dy))
                    nx, ny, d = dx/z, dy/z, radius-z
            n = (cloud[ix, iy]-128)/128
            w = (wave[ix, iy]-128)/128
            r = (ripple[ix, iy]-128)/128
            f = (grit[ix, iy]-128)/128
            g = (salt[ix, iy]-128)/128
            t = max(0, (d+.44*w+.23*r+.11*f)/bevel)
            light = -.59*nx-.81*ny
            key = max(0, light)
            bounce = max(0, -light)
            slope = exp(-2.6*t)
            px, py = (x-mx)/width, (y-my)/(y1-y0)
            tone = 1.05-.18*px-.24*py+.048*n+.026*w+.012*r
            tone += (.58*light-.34)*slope - .12*exp(-((t-.95)*1.9)**2)
            # The reflected softbox has a broad falloff and a narrow rim.
            band = py+.37*px+.035*n+.012*w+.005*r
            spec = .26*exp(-((band+.43)/.19)**2)+.06*exp(-((band+.28)/.035)**2)
            spec *= max(.12, 1-.9*px)*(1-slope)
            spec += (.15+.8*key)*exp(-((t-.35)/.115)**2)
            spec += (.23+.28*key)*exp(-((t-.62)/.32)**2)
            spec += (.38*bounce+.08)*exp(-((t-.09)/.064)**2)
            spec += .16*bounce*exp(-((t-1.28)/.28)**2)
            spec *= (.84+.20*n+.065*w+.045*r) * (.72 if matte else 1)
            spec = min(1, spec)
            speck = 2.2*f+3.1*g-24*max(0, f+g+r-1.96)
            if matte:
                tone = .55+.45*tone
            pix[ix, iy] = tuple(round(ch*tone*(1-spec)+255*spec+speck) for ch in rgb)
            ap[ix, iy] = max(coverage, ap[ix, iy])
    im.paste(swatch, (x0, y0), alpha)


def footprints(option):
    # Return face, glaze, thickness as projected on screen, corner radius, lift.
    if option == 'a':
        length = 2.34
        def plank(x, y, w, h, material):
            pts = [(512+(a-b+.5)*119, 497+(a+b-(length+4)/2)*102)
                   for a, b in [(x,y), (x+w,y), (x+w,y+h), (x,y+h)]]
            return offset(pts, 5), material, 33, 20, 0
        return [plank(0,0,length,1,'clay'), plank(0,1,1,length,'blue'),
                plank(1,1,length,1,'blue'), plank(1,2,1,length,'ivory')]
    if option == 'b':
        def piece(coords, material, lift=0):
            pts = [(503+171*x+lift*.4, 495+153*y-lift) for x,y in coords]
            return offset(pts, 5), material, 43, 18, lift
        return [piece([(0,-2),(1,-1),(0,0),(-1,-1)], 'blue'),
                piece([(-1,-1),(0,0),(-1,1),(-2,0)], 'clay'),
                piece([(0,0),(1,-1),(1,1)], 'ivory'),
                piece([(0,0),(1,1),(0,2),(-1,1)], 'blue'),
                piece([(1,-1),(2,0),(1,1)], 'clay', 64)]
    def sample(cx, cy, angle, material):
        c, s = cos(radians(angle)), sin(radians(angle))
        pts = [(cx+224*(c*x-s*y), cy+167*(s*x+c*y))
               for x,y in [(-1,-1),(1,-1),(1,1),(-1,1)]]
        return pts, material, 43, 34, 0
    return [sample(447, 356, -18, 'ivory'), sample(505, 479, -3, 'clay'),
            sample(567, 595, 13, 'blue')]


def render_icon(bed, option):
    im = bed.copy()
    pieces = footprints(option)
    joined = Image.new('L', SIZE)
    for pts, _, depth, radius, lift in pieces:
        shape = rounded(pts, radius)
        if not lift:
            joined = ImageChops.lighter(joined, ImageChops.offset(shape, 0, depth))
    shadow(im, joined, [(14,29,39,.29),(7,12,15,.46),(1,3,5,.58)])
    bounds = []
    for i, (pts, glaze, depth, radius, lift) in enumerate(pieces):
        x0, y0, x1, y1 = rounded(pts, radius).getbbox()
        bounds.append((x0,y0,x1,y1+depth))
        if lift or (option == 'c' and i):
            mask = rounded(pts, radius)
            shadow(im, mask, [(10,depth+12+lift,19+lift*.15,.52),
                              (3,depth+3+lift,5+lift*.22,.56)])
        elif i:
            shadow(im, rounded(pts, radius), [(0, 1, 10, .48), (0, 2, 5, .64)], (18, 12, 10))
        tile(im, pts, glaze, depth, radius, i)
    left, top, right, bottom = zip(*bounds)
    for span in (max(right)-min(left), max(bottom)-min(top)):
        assert .56 <= span/1024 <= .68
    im.save(OUT / f'icon-option-{option}.png')
    return im


# Plan coordinates are inches. Layout, detail sheet, PDF, share card and blueprint
# use the same clipping paths, joint and origin, including the two fixture voids.
W, H = 148.5, 120
ROOM = [(0,0),(W,0),(W,80),(100.5,80),(100.5,H),(0,H)]
# Non-overlapping strips exclude the tub, vanity and southeast notch.
STRIPS = [(60,0,66.5,30), (0,30,126.5,18), (0,48,W,32), (0,80,100.5,40)]
JOINT = .125
MODULE = 8
ORIGIN = (74.25+.375, 60-.125)


def clip_rect(poly, x, y, w, h):
    for axis, edge, sign in [(0,x,1),(1,y,1),(0,x+w,-1),(1,y+h,-1)]:
        if not poly:
            return []
        out = []
        last = poly[-1]
        for cur in poly:
            a, b = last[axis]-edge, cur[axis]-edge
            if (a*sign < 0) != (b*sign < 0):
                out.append(tuple(u+(v-u)*a/(a-b) for u,v in zip(last, cur)))
            if b*sign >= 0:
                out.append(cur)
            last = cur
        poly = out
    return poly


def area(points):
    return abs(sum(a*d-b*c for (a,b),(c,d) in zip(points, points[1:]+points[:1])))/2


def herringbone(origin):
    ox, oy = origin
    def world(x, y):
        return ox+(x-y)/sqrt(2), oy+(x+y)/sqrt(2)
    def components(tile):
        # Adjacent strips meet along a horizontal segment. Cancel the shared
        # interval by walking both boundaries from its left and right ends.
        prev = []
        for strip in STRIPS:
            poly = clip_rect(tile,*strip)
            if area(poly) < .001:
                continue
            seam = strip[1]
            lo = [i for i,p in enumerate(prev) if abs(p[1]-seam)<1e-6]
            hi = [i for i,p in enumerate(poly) if abs(p[1]-seam)<1e-6]
            if len(lo)==2 and len(hi)==2 and (
                max(min(prev[i][0] for i in lo),min(poly[i][0] for i in hi)) <
                min(max(prev[i][0] for i in lo),max(poly[i][0] for i in hi))
            ):
                a = min(lo,key=lambda i:prev[i][0])
                b = max(hi,key=lambda i:poly[i][0])
                prev = prev[a:]+prev[:a]+poly[b:]+poly[:b]
            else:
                if prev:
                    yield prev
                prev = poly
        if prev:
            yield prev

    for j in range(-17,18):
        for i in range(-18,19):
            if (i+j)%6 not in (0,3):
                continue
            w, h = (24,8) if (i+j)%6 == 0 else (8,24)
            x, y = i*MODULE+JOINT/2, j*MODULE+JOINT/2
            w, h = w-JOINT, h-JOINT
            tile = [world(x,y), world(x+w,y), world(x+w,y+h), world(x,y+h)]
            for piece in components(tile):
                width = min((max(col)-min(col))/sqrt(2) for col in
                            zip(*[(u+v, v-u) for u,v in piece]))
                kind = ('whole' if abs(area(piece)-w*h) < .001
                        else 'sliver' if width < (8-JOINT)/4 else 'cut')
                yield piece, kind, width, (i*11+j*7)%5


TILES = list(herringbone(ORIGIN))
NET_FT = sum(w*h for _,_,w,h in STRIPS)/144
WHOLE = sum(k == 'whole' for _,k,_,_ in TILES)
CUT = len(TILES)-WHOLE
SLIVERS = [t for t in TILES if t[1] == 'sliver']


# Drawing primitives. The phone views use 3 samples per point.
INK, SUB, LINE = '#182536','#57677A','#DCE2E9'
CO, DEEP, PALE = '#1F54AB','#143E83','#E8F0FF'
CLAY, AMBER, GOLD = '#B94B30','#9C4B00','#FFAC1E'
BG, WHITE = '#F3F5F8','#FFFFFF'
FONTS = Path('/System/Library/Fonts')


@lru_cache(maxsize=250)
def font(size, weight, mono):
    f = ImageFont.truetype(str(FONTS/('SFNSMono.ttf' if mono else 'SFNS.ttf')), size)
    f.set_variation_by_axes([weight, weight] if mono else [100, 22, 400, weight])
    return f


class Canvas:
    def __init__(self, w=402, h=874, color=BG, scale=3):
        self.s = scale
        self.im = Image.new('RGB', (round(w*scale), round(h*scale)), color)
        self.d = ImageDraw.Draw(self.im)

    def pt(self, p):
        return tuple(round(v*self.s) for v in p)

    def box(self, x,y,w,h, fill, rad=0, edge=None, width=1):
        box = self.pt((x,y,x+w,y+h))
        self.d.rounded_rectangle(box, round(rad*self.s), fill, edge, max(1,round(width*self.s)))

    def dot(self, x,y,r, fill, edge=None, width=1):
        self.d.ellipse(self.pt((x-r,y-r,x+r,y+r)),fill,edge,max(1,round(width*self.s)))

    def line(self, points, color=INK, width=1):
        self.d.line([self.pt(p) for p in points],color, max(1,round(width*self.s)), joint='curve')

    def rule(self,x,y,end,color=LINE,width=.65):
        self.line([(x,y),(end,y)],color,width)

    def poly(self, points, fill, edge=None, width=1):
        self.d.polygon([self.pt(p) for p in points], fill)
        if edge:
            self.line(points+[points[0]],edge,width)

    def text(self, x,y, msg, size=15, color=INK, weight=500, align='l', mono=False):
        f = font(round(size*self.s),weight,mono)
        xx, yy = self.pt((x,y))
        self.d.text((xx,yy),str(msg),color,f,anchor=align+'m')

    def lift(self,x,y,w,h,r,blur=5,dy=2,amount=.15):
        b = ceil(blur*3)
        mask = Image.new('L',self.pt((w+2*b,h+2*b)))
        ImageDraw.Draw(mask).rounded_rectangle(self.pt((b,b,w+b,h+b)),round(r*self.s),round(255*amount))
        self.im.paste((22,34,52),self.pt((x-b,y-b+dy)),mask.filter(ImageFilter.GaussianBlur(blur*self.s)))

    def grid(self,x,y,w,h,step,thin,bold):
        for i in range(1,ceil(w/step)):
            self.line([(x+i*step,y),(x+i*step,y+h)],thin if i%5 else bold,.45)
        for i in range(1,ceil(h/step)):
            self.rule(x,y+i*step,x+w,thin if i%5 else bold,.45)

    def symbol(self,kind,x,y,size=20,color=CO,lw=1.8):
        s = size/24
        def path(*p):
            points = [(x+s*a,y+s*b) for a,b in p]
            self.line(points,color,lw)
            for a,b in points:
                self.dot(a,b,lw*.43,color)
        def frame(a,b,w,h,r=1):
            self.box(x+a*s,y+b*s,w*s,h*s,None,r*s,color,lw)
        def ring(a,b,r):
            self.dot(x+a*s,y+b*s,r*s,None,color,lw)
        if kind in ('right','left','up','down'):
            k = ('right','down','left','up').index(kind)*pi/2
            path(*[(a*cos(k)-b*sin(k),a*sin(k)+b*cos(k)) for a,b in [(-3,-6),(3,0),(-3,6)]])
        elif kind=='gear':
            ring(0,0,4)
            path(*[(r*cos(t*pi/16), r*sin(t*pi/16)) for t in range(33)
                   for r in [(11.3 if t%4 in (0,1) else 8.5)]])
        elif kind=='layout':
            path((-10,10),(-10,-10),(10,-10),(10,3),(3,3),(3,10),(-10,10))
            path((-4,-10),(-4,-4),(-10,-4))
            path((3,-3),(3,3),(-3,3))
        elif kind=='materials':
            path((-11,-5),(0,-11),(11,-5),(0,1),(-11,-5))
            for v in (0,5):
                path((-11,v),(0,v+6),(11,v))
        elif kind=='folder':
            path((-10,-8),(-3,-8),(0,-5),(10,-5),(10,8),(-10,8),(-10,-8))
            path((-10,-2),(10,-2))
        elif kind=='lock':
            frame(-8,-1,16,12,3)
            path((-5,-1),(-5,-6),(-4,-9),(-2,-10),(2,-10),(4,-9),(5,-6),(5,-1))
            path((0,4),(0,6))
        elif kind=='share':
            path((-5,-3),(-9,-3),(-9,10),(9,10),(9,-3),(5,-3))
            path((0,3),(0,-11))
            path((-5,-6),(0,-11),(5,-6))
        elif kind=='pdf':
            path((-8,-11),(3,-11),(9,-5),(9,11),(-8,11),(-8,-11))
            path((3,-11),(3,-5),(9,-5))
            for j in (1,5):
                path((-4,j),(4,j))
        elif kind=='plus':
            path((-8,0),(8,0))
            path((0,-8),(0,8))
        elif kind=='close':
            path((-6,-6),(6,6))
            path((6,-6),(-6,6))
        elif kind=='check':
            path((-8,0),(-2,6),(9,-7))
        elif kind=='alert':
            path((-11,9),(0,-10),(11,9),(-11,9))
            path((0,-3),(0,2))
            self.dot(x,y+5.5*s,1.15*s,color)
        elif kind=='ruler':
            frame(-11,-6,22,12,2)
            for j in range(-2,3):
                path((j*3.6,-6),(j*3.6,-1 if not j%2 else -3))
        elif kind=='expand':
            for a in [-1,1]:
                for b in [-1,1]:
                    path((a*4,b*9),(a*9,b*9),(a*9,b*4))
        elif kind=='globe':
            ring(0,0,10)
            frame(-4,-10,8,20,4)
            path((-10,0),(10,0))
        elif kind=='star':
            path(*[(cos(t*pi/5-pi/2)*r,sin(t*pi/5-pi/2)*r)
                   for t in range(11) for r in [11 if t%2==0 else 5.5]])
        elif kind=='diamond':
            path((-11,-3),(-6,-9),(6,-9),(11,-3),(0,10),(-11,-3),(11,-3))
            path((-4,-3),(0,10),(4,-3))
        elif kind=='cross':
            ring(0,0,7)
            for i in range(4):
                path(*[(r*cos(i*pi/2),r*sin(i*pi/2)) for r in (4,11)])


def status(c, dark=False):
    color = WHITE if dark else '#101318'
    c.text(77,31,'9:41',16,color,660,'m')
    c.box(139,11,124,36,'#050506',18)
    c.dot(245,29,5,'#0D1018')
    c.dot(246,28,2,'#111C30')
    for i in range(4):
        c.box(284+i*4.5,36-3-i*2.8,3,3+i*2.8,color,1)
    for r in [10,6]:
        c.d.arc(c.pt((314-r,37-r,314+r,37+r)),220,320,color,round(c.s*2.4))
    c.dot(314,35.5,1.8,color)
    c.box(331,25,24,12,None,3.5,color,1)
    c.box(333,27,20,8,color,2)
    c.box(356.5,29,1.6,4,color,1)


def tabs(c, selected):
    c.box(0,788,402,86,WHITE)
    c.rule(0,788,402)
    for i,(key,title) in enumerate([('layout','Layout'),('materials','Materials'),('folder','Projects')]):
        x = 72+i*129
        col = CO if selected == i else SUB
        if selected == i:
            c.box(x-48,795,96,51,PALE,25)
        c.symbol(key,x,811,23,col,2 if selected == i else 1.7)
        c.text(x,833,title,11.5,col,650 if selected == i else 500,'m')


def segments(c, x,y,w,h, labels, active):
    c.box(x,y,w,h,'#E6EAF0',10)
    step = w/len(labels)
    for i,label in enumerate(labels):
        if i == active:
            c.lift(x+i*step+2,y+2,step-4,h-4,8,2,1)
            c.box(x+i*step+2,y+2,step-4,h-4,WHITE,8)
        c.text(x+step*(i+.5), y+h/2,label,13,CO if i == active else INK,650 if i==active else 480,'m')


def plan(c, x,y,w, blue=False, detail=False):
    scale = w/W
    def xy(a,b):
        return x+a*scale,y+b*scale
    def rect(a,b,u,v,fill,r=0,edge=None,lw=1):
        c.box(*xy(a,b),u*scale,v*scale,fill,r*scale,edge,lw)
    stroke = '#D2E6FF' if blue else '#243D5C'
    grout = '#BDD9FF' if blue else '#FCFCFB'
    fills = (['#2056A3','#2258A8','#174C9B','#235DAE','#265CA7'] if blue else
             ['#85A9D8','#A0BFE4','#7FA5D5','#94B5DD','#B2CDE9'])
    c.poly([xy(*p) for p in ROOM],grout)
    for pts,kind,width,idx in TILES:
        fill = GOLD if kind == 'sliver' else fills[idx]
        if kind == 'cut':
            fill = '#3E75BA' if blue else '#D2E2F4'
        c.poly([xy(*p) for p in pts],fill,grout,max(.35,scale*(.53 if blue else .31)))
    fixture = '#174583' if blue else '#FCFAF5'
    detail_line = '#7FB0DF' if blue else '#8294A4'
    rect(0,0,60,30,fixture,0,stroke,.65*scale)
    rect(126.5,0,22,48,fixture,0,stroke,.65*scale)
    rect(3,3,54,24,None,8,detail_line,.5*scale)
    c.dot(*xy(10,15),1.25*scale,detail_line)
    rect(131,15,14,18,None,5,detail_line,.5*scale)
    c.dot(*xy(140,24),1.1*scale,detail_line)
    outline = [xy(*p) for p in ROOM]
    c.line(outline+outline[:1],stroke,max(1,1.18*scale))
    if detail:
        c.text(*xy(33,15),'Tub',12,stroke,560,'m')
        c.text(*xy(137.5,40),'Vanity',10,stroke,560,'m')
        for pts,_,_,_ in SLIVERS:
            a,b = (sum(col)/len(pts) for col in zip(*pts))
            c.dot(*xy(a,b),4.5,GOLD,'#9C500B',1)
        u,v = xy(*ORIGIN)
        c.line([(u-23,v),(u+23,v)],DEEP,1)
        c.line([(u,v-23),(u,v+23)],DEEP,1)
        c.dot(u,v,12,CO,WHITE,2)
        c.symbol('lock',u,v,13,WHITE,1.45)


def dimension(c,x,y,end,label,vertical=False,color=SUB,bg='#FBFBF8',size=12):
    if vertical:
        c.line([(x,y),(x,end)],color,.8)
        for yy in (y,end):
            c.rule(x-5,yy,x+8,color,.8)
            c.line([(x-3,yy+3),(x+3,yy-3)],color,1.1)
        tag = Canvas(70,18,bg,c.s)
        tag.text(35,9,label,size,color,590,'m',True)
        c.im.paste(tag.im.transpose(Image.Transpose.ROTATE_90),c.pt((x-9,(end+y)/2-35)))
    else:
        c.rule(x,y,end,color,.8)
        for xx in (x,end):
            c.line([(xx,y-5),(xx,y+7)],color,.8)
            c.line([(xx-3,y+3),(xx+3,y-3)],color,1.1)
        w = len(label)*size*.625+11
        c.box((x+end-w)/2,y-9,w,18,bg,4)
        c.text((x+end)/2,y,label,size,color,590,'m',True)


def pattern_row(c):
    c.box(15,556,372,69,'#EDF0F5',15)
    for i,label in enumerate(['Grid','Bond ½','Bond ⅓','45°','Herringbone']):
        x = [49,114,181,245,333][i]
        col = SUB if i < 4 else CO
        if i == 4:
            c.lift(x-50,559,100,63,12,3,1)
            c.box(x-50,559,100,63,WHITE,12)
        if i < 3:
            c.box(x-15,569,30,22,None,2,col,1.3)
            for j in [1,2]:
                c.rule(x-15,569+j*22/3,x+15,col,1.25)
            for j in range(3):
                for a in range(-2,2):
                    dx = a*15+([0,7.5*(j%2),5*j][i])
                    if -14 < dx < 14:
                        c.line([(x+dx,569+j*22/3),(x+dx,569+(j+1)*22/3)],col,1.25)
        elif i == 3:
            for a,b in [(0,-6),(0,6),(-6,0),(6,0)]:
                c.poly([(x+a+u,580+b+v) for u,v in [(-6,0),(0,-6),(6,0),(0,6)]],None,col,1.35)
        else:
            for a,b in [(0,0),(1,1)]:
                for dx,dy,w,h in [(a,b,2,1),(a,b+1,1,2)]:
                    points = [(x+2.7+(dx-dy+u-v)*5.5,564+(dx+dy+u+v)*5.5)
                              for u,v in [(0,0),(w,0),(w,h),(0,h)]]
                    c.poly(offset(points,.65),CO)
        c.text(x,607,label,12.2,col,630 if i==4 else 520,'m')


def layout():
    c = Canvas(color=WHITE)
    status(c)
    c.text(19,81,'Master Bath',26,INK,730)
    c.symbol('down',182,82,17,SUB,2)
    c.symbol('gear',363,81,25,INK,1.9)
    c.box(0,111,402,431,'#FBFBF8')
    c.grid(0,111,402,431,10,'#EAEDEB','#D6DEDF')
    c.rule(0,111,402)
    c.rule(0,542,402)
    # Room tools sit on the drawing, separate from the pattern control.
    c.box(15,115,372,32,WHITE,12,LINE,.7)
    for i,(x,label) in enumerate([(50,'Rectangle'),(126,'L-shape'),(200,'T-shape'),(274,'Custom')]):
        if i == 1:
            c.box(x-36,118,72,26,PALE,9)
        c.text(x,131,label,12,CO if i==1 else SUB,640 if i==1 else 500,'m')
    c.line([(309,122),(309,140)],LINE,.9)
    c.symbol('plus',322,131,12,CO,1.4)
    c.text(332,131,'Cutout',12,CO,600)
    plan(c,49,187,310,detail=True)
    dimension(c,49,166,359,"12′ 4-1/2″")
    dimension(c,24,187,437.5,"10′ 0″",True)
    dimension(c,49,458,259,"8′ 4-1/2″")
    dimension(c,259,378,359,"4′ 0″")
    dimension(c,378,187,354,"6′ 8″",True)
    c.box(276,407,107,31,'#FFF1D1',15,'#F4D59B',.8)
    c.symbol('alert',293,422,16,AMBER,1.55)
    c.text(307,422,f'{len(SLIVERS)} slivers',13,AMBER,650)
    c.lift(59,479,284,44,22)
    c.box(59,479,284,44,WHITE,22,LINE,.65)
    c.symbol('ruler',85,501,21,CO)
    c.text(105,501,'Tile  ·  Grout  ·  Room',15,CO,650)
    c.symbol('up',317,501,17,CO)
    c.symbol('expand',371,501,21,INK)
    pattern_row(c)
    c.symbol('lock',32,659,19,CO,1.9)
    c.text(51,659,'Locked origin',18,INK,665)
    segments(c,20,681,190,35,['Center','Corner'],0)
    c.text(22,741,'X  +3/8″    Y  −1/8″',13,DEEP,560,'l',True)
    c.text(22,763,'Nudges stay in place',13,SUB,450)
    c.dot(313,705,67,'#EFF4FC','#D9E5F5',1)
    for i,k in enumerate(['right','down','left','up']):
        c.symbol(k,313+48*cos(i*pi/2),705+48*sin(i*pi/2),21,CO,2.5)
    c.dot(313,705,29,CO)
    c.text(313,705,'±1/8″',15,WHITE,675,'m')
    tabs(c,0)
    return c


def picker():
    c = layout()
    c.im.paste((15,30,52),(0,0,*c.im.size),Image.new('L',c.im.size,66))
    c.box(0,287,402,631,BG,29)
    c.box(181,295,40,5,'#C2C8D1',3)
    c.text(22,329,'Dimensions',23,INK,710)
    c.text(379,329,'Done',17,CO,620,'r')
    segments(c,19,357,364,36,['Tile','Grout','Room'],0)
    c.box(18,411,366,92,WHITE,17)
    for i,(label,val) in enumerate([('Width','7 7/8″'),('Length','23 7/8″'),('Joint','1/8″')]):
        x = 79+122*i
        if i==0:
            c.box(x-56,416,112,82,PALE,13,CO,1.5)
        if i==2:
            c.line([(x-61,430),(x-61,483)],LINE,.8)
        c.text(x,438,label,14,CO if i==0 else SUB,560,'m')
        c.text(x,470,val,21,CO if i==0 else INK,680,'m')
    c.box(18,519,366,210,WHITE,17)
    c.text(35,543,'Tile width',16,INK,635)
    c.text(367,543,'1/16″ increments',13,SUB,475,'r')
    c.rule(34,562,368)
    c.box(28,626,346,43,'#EAF1FA',10)
    for i,frac in enumerate(['3/4','13/16','7/8','15/16','0']):
        n = 5+i
        yy = 647+[-64,-37,0,37,64][i]
        col = ['#B9C3CE','#78879B',DEEP,'#78879B','#B9C3CE'][i]
        for xx,val in [(119,n),(245,frac)]:
            c.text(xx,yy,val,[16,20,25,20,16][i],col,650 if i==2 else 480,'m')
    c.text(330,647,'in',18,DEEP,600,'m')
    c.line([(172,634),(172,660)],'#CAD6E7',1)
    c.box(18,745,366,90,'#FFF2D9',16,'#F5D192',.7)
    c.symbol('alert',43,770,22,AMBER,1.9)
    c.text(64,770,f'{len(SLIVERS)} cuts below 25% of tile width',15.5,AMBER,670)
    narrow = min(w for _,_,w,_ in SLIVERS)
    assert round(narrow*16) == 6
    c.text(64,795,'Narrowest piece is about 3/8″.',14,AMBER,460)
    c.text(64,816,'Show on layout',14,CO,640)
    c.symbol('right',181,816,13,CO,1.6)
    return c


# Example purchasing assumptions for this project.
PRICE = '$12.99'
REUSE, WASTE, PACK = 26, 10, 8
NEED = ceil((WHOLE+CUT-REUSE)*(1+WASTE/100))
BOXES = ceil(NEED/PACK)


def mini_pdf(c,x,y):
    c.lift(x,y,71,90,2,3,2,.19)
    c.box(x,y,71,90,WHITE,2)
    c.text(x+6,y+7,'MASTER BATH',5,DEEP,700)
    plan(c,x+7,y+13,56)
    c.text(x+6,y+64,'1:24    /    CUT LIST',4.4,DEEP,640)
    for j in range(4):
        for dx,w in [(6,12),(20,25),(47,17)]:
            c.box(x+dx,y+69+j*4,w,1.8,'#9DB7D8' if not j else '#D6DFEA')


def materials():
    c = Canvas()
    status(c)
    c.text(20,85,'Materials',31,INK,740)
    c.text(21,119,'Master Bath',16,CO,590)
    c.symbol('down',127,119,15,CO,1.65)
    c.text(380,119,f'{NET_FT:.1f} ft² net',15,SUB,500,'r')
    c.box(16,145,370,128,WHITE,18)
    for i,(label,val,col) in enumerate([('Whole tiles',WHOLE,CO),('Cut tiles',CUT,CLAY),('Offcuts',REUSE,'#267566')]):
        x = 78+123*i
        if i:
            c.line([(x-61,164),(x-61,254)],LINE,.7)
        if i == 0:
            c.box(x-18,162,36,18,col,3)
        elif i == 1:
            c.poly([(x-17,162),(x+1,162),(x+15,180),(x-17,180)],col)
            c.poly([(x+6,162),(x+18,162),(x+18,178)],'#E6BEAE')
        else:
            c.poly([(x-17,162),(x-3,162),(x+11,180),(x-17,180)],col)
            c.poly([(x+2,162),(x+17,162),(x+17,180)],col)
        c.text(x,204,val,30,INK,700,'m')
        c.text(x,232,label,14,INK,580,'m')
        c.text(x,251,['Full size','To place','Reusable'][i],12,SUB,460,'m')
    c.box(16,286,370,143,WHITE,18)
    c.text(32,313,'Boxes needed',18,INK,660)
    c.text(33,339,f'{NEED} tiles  ·  {PACK} per box',14,SUB,470)
    c.text(367,324,BOXES,41,CO,720,'r')
    c.rule(32,356,370)
    c.text(32,377,'Waste allowance',14,INK,555)
    c.text(368,377,f'{WASTE}%',15,CO,660,'r')
    c.box(34,401,332,5,'#DDE5EF',3)
    n = 34+332*WASTE/25
    c.box(34,401,n-34,5,CO,3)
    c.lift(n-12,391,24,24,12,3,2,.3)
    c.dot(n,403.5,12,WHITE,'#D7DFE7',.7)
    c.box(16,442,370,139,WHITE,18)
    for i,(name,note,val,sub) in enumerate([
        ('Thinset mortar','1/4″ × 3/8″ trowel notch','2 bags','50 lb each'),
        ('Grout','1/8″ joint  ·  3/8″ tile depth','1 bag','10 lb')]):
        y = 466+i*69
        c.text(32,y,name,16,INK,630)
        c.text(32,y+23,note,13,SUB,470)
        c.text(351,y,val,16,INK,640,'r')
        c.text(351,y+23,sub,13,SUB,470,'r')
        c.symbol('right',367,y+11,14,SUB,1.4)
    c.rule(32,511,370)
    c.box(16,596,370,119,'#E5EDF9',18)
    mini_pdf(c,31,610)
    c.text(119,623,'Scale layout + cut list',17,INK,655)
    c.text(119,647,'1:24  ·  Letter  ·  2 pages',13,SUB,480)
    c.box(118,665,249,36,CO,11)
    c.symbol('pdf',182,683,17,WHITE,1.6)
    c.text(200,683,'Export PDF',15,WHITE,645)
    c.box(16,727,370,46,WHITE,14,'#CFDBED',.85)
    c.symbol('share',84,749,20,CO,1.7)
    c.text(104,750,'Share Card',16,CO,620)
    c.text(318,750,'1080 × 1350',13,SUB,495,'r')
    tabs(c,1)
    return c


def projects():
    c = Canvas()
    status(c)
    c.text(20,85,'Projects',31,INK,740)
    c.dot(359,84,17,CO)
    c.symbol('plus',359,84,21,WHITE,2.2)
    c.symbol('folder',32,132,20,CO,1.7)
    c.text(51,132,'Oak Street',17,INK,645)
    c.symbol('down',152,132,15,CO,1.7)
    c.text(382,132,f'{NET_FT+36+48:.1f} ft²  ·  {BOXES+4+6} boxes',14,DEEP,615,'r')
    c.box(16,155,370,197,WHITE,18)
    for i,(name,sq,boxes) in enumerate([('Master Bath',NET_FT,BOXES),('Kitchen Backsplash',36,4),('Entry Foyer',48,6)]):
        y = 188+65*i
        c.box(31,y-21,48,42,['#EAF1FE','#FAEBE4','#E1F0ED'][i],9)
        if not i:
            plan(c,38,y-13,34)
        elif i==1:
            for j in range(4):
                for k in range(3):
                    c.box(38+11.5*k,y-12+6*j,10.5,5,'#C56644' if (j+k)%3 else '#D99276',.5)
        else:
            for j in range(-1,2):
                for k in range(-1,2):
                    c.box(41+9.7*(k+1),y-14+9.7*(j+1),8.6,8.6,'#4F9689' if (j+k)%2 else '#8AB6AE',.5)
        c.text(93,y-10,name,16,INK,600)
        c.text(93,y+12,f'{sq:.1f} ft²  ·  {boxes} boxes',13,SUB,465)
        c.symbol('right',364,y,16,'#94A0AD',1.7)
        if i<2:
            c.rule(93,y+32,385)
    c.box(16,365,370,100,WHITE,18)
    c.box(33,376,62.4,78,DEEP,4)
    c.text(38,385,'Master Bath',7,WHITE,650)
    plan(c,39,393,50,True)
    c.text(38,443,f'{NET_FT:.1f} ft²   /   {BOXES} boxes',5,WHITE,530)
    c.text(111,394,'Share Card',17,INK,640)
    c.text(111,417,'Master Bath  ·  1080 × 1350',13,SUB,480)
    c.text(111,440,'Preview',14,CO,615)
    c.symbol('share',352,414,22,CO)
    c.text(21,500,'Settings',22,INK,690)
    c.box(16,526,370,245,WHITE,18)
    for i,(icon,name,val,col) in enumerate([
        ('globe','Language','English',CO),('lock','Privacy Policy','','#4C667C'),
        ('ruler','Unit System','ft-in 1/16″  |  in-only  |  mm','#267566'),
        ('star','Rate TileGrid','','#C97914'),('diamond','Pro Unlock',f'{PRICE} once',CLAY)]):
        y = 550+i*49
        c.box(31,y-14,28,28,col,7)
        c.symbol(icon,45,y,18,WHITE,1.45)
        c.text(72,y,name,15.5,INK,510)
        if i==2:
            c.text(181,y,'ft-in 1/16″',13,CO,620)
            c.text(350,y,'|  in-only  |  mm',13,SUB,460,'r')
        elif val:
            c.text(348,y,val,14,SUB,455,'r')
        c.symbol('right',364,y,14,'#97A2AE',1.6)
        if i<4:
            c.rule(72,y+24.5,385)
    tabs(c,2)
    return c


def paywall():
    c = Canvas(color=WHITE)
    c.box(0,0,402,286,'#103E85')
    c.grid(0,0,402,286,10,'#1C4C8F','#285A9D')
    status(c,True)
    c.dot(363,78,16,'#3461A0')
    c.symbol('close',363,78,18,WHITE)
    c.text(23,70,'CUT MAP   /   01',11.5,'#C1DCFF',570,'l',True)
    x,y,w = 67,108,202
    plan(c,x,y,w,True)
    dimension(c,x,93,x+w,'12′ 4-1/2″',False,'#D8EAFF','#103E85',10)
    dimension(c,48,y,y+w*H/W,'10′ 0″',True,'#D8EAFF','#103E85',10)
    for point,end,caption in [((83,41),(304,135),'C–07'),((112,70),(304,214),'C–12')]:
        u,v = x+w*point[0]/W,y+w*point[1]/W
        a,b = end
        c.line([(u,v),(u+abs(v-b),b),(a,b)],'#FFD293',1.15)
        c.dot(u,v,3.3,GOLD,WHITE,1)
        c.text(a+6,b,caption,12,'#FFE0AA',610,'l',True)
    c.text(302,259,'1 : 24',11,'#BBD9FF',590,'l',True)
    c.text(22,319,'TileGrid Pro',30,INK,735)
    c.text(23,355,'Plan every cut. Buy the right quantity.',17,INK,490)
    c.text(23,382,'100% offline  ·  One purchase  ·  No subscription',14,SUB,455)
    c.box(282,410,98,244,PALE,15)
    for x,label in [(233,'Free'),(331,'Pro')]:
        c.text(x,433,label,16,CO if x==331 else INK,660,'m')
    c.text(24,433,'Features',14,SUB,530)
    rows = [('Saved rooms','1','Unlimited'),('Grid & running bond',True,True),
            ('45° & herringbone',False,True),('Offcut reuse',False,True),
            ('Scale PDF + cut list',False,True),('Share cards',False,True)]
    for i,(title,free,pro) in enumerate(rows):
        y = 468+i*33
        c.rule(23,y-16.5,379,'#D6E1ED',.6)
        c.text(24,y,title,14.5,INK,510)
        for x,v in [(233,free),(331,pro)]:
            if isinstance(v,str):
                c.text(x,y,v,14,CO if x==331 else INK,585,'m')
            elif v:
                c.symbol('check',x,y,17,CO if x==331 else SUB,2.15)
            else:
                c.rule(x-6,y,x+6,'#98A4B2',1.5)
    c.lift(0,691,402,200,0,10,-1,.09)
    c.box(0,691,402,190,WHITE)
    c.rule(0,691,402)
    c.box(20,710,362,58,CO,17)
    c.text(201,739,f'Unlock Pro  ·  {PRICE} One-Time',17,WHITE,660,'m')
    c.text(201,793,'Restore Purchases',15,CO,585,'m')
    c.text(201,829,'Privacy Policy',14,SUB,485,'m')
    return c


# Presentation plates --------------------------------------------------------
def squircle(size):
    # Fourth-order superellipse sampled above output resolution.
    pts = []
    for i in range(720):
        a = pi*i/360
        pts.append(tuple(2*size*(1+(1 if z>0 else -1)*sqrt(abs(z))) for z in (cos(a),sin(a))))
    mask = Image.new('L',(size*4,size*4))
    ImageDraw.Draw(mask).polygon(pts,255)
    return mask.resize((size,size),LZ)


def wallpaper(size, night):
    """Overlapping, raking bands of light in a sky or obsidian palette."""
    palettes = [
        [(240,247,255),(185,211,242),(129,175,223),(234,239,239),
         (243,219,191),(198,215,232),(149,184,220)],
        [(12,16,23),(31,39,54),(58,69,86),(14,18,27),
         (44,49,59),(8,10,15),(37,43,55)]]
    cols = palettes[int(night)]
    w, h = 820, 245
    raw = bytearray()
    for j in range(h):
        for i in range(w):
            x,y = i/w,j/h
            t = 2.5*y + 2.5*x + 1.25*sin(x*5.3+y*.8+.5) + .28
            t = min(5.999,max(0,t))
            k = int(t)
            a = (t-k)**(1.8 if k%2 else .6)
            glow = (11 if night else 22)*exp(-((t-round(t))*32)**2)
            raw.extend(min(255,round(u+(v-u)*a+glow)) for u,v in zip(cols[k],cols[k+1]))
    return Image.frombytes('RGB',(w,h),bytes(raw)).resize(size,BIC)


def heading(c,title,right):
    c.text(62,70,'TileGrid',47,INK,765)
    c.line([(272,50),(272,91)],'#B7BAB9',1.6)
    c.text(302,72,title,28,SUB,510)
    c.text(2298,73,right,18,DEEP,560,'r',True)
    c.rule(62,126,2298,'#BEC4C5',1)


def comparison(icons):
    c = Canvas(2360,1580,'#F6F5F1',1)
    heading(c,'Ceramic icon studies','32   /   iOS   /   1024 × 1024')
    cols = [430,1178,1926]
    titles = ['Herringbone interlock','Mitered diamond','Glaze samples']
    for i,(x,title) in enumerate(zip(cols,titles)):
        c.text(x,182,chr(65+i)+'    /    '+title,27,INK,615,'m')
    for night,top in enumerate([230,890]):
        pal = WHITE if night else INK
        mask = Image.new('L',(2236,626))
        ImageDraw.Draw(mask).rounded_rectangle((0,0,2235,625),36,255)
        c.im.paste(wallpaper(mask.size,night),(62,top),mask)
        c.text(100,top+38,'OBSIDIAN' if night else 'DAYLIGHT',16,pal,640,'l',True)
        c.text(2263,top+38,'480 px    /    60 px',16,pal,570,'r',True)
        for mid,im in zip(cols,icons):
            for sz,xx in [(480,mid-55),(60,mid+258)]:
                yy = top+317-(10 if sz==60 else 0)
                tx,ty = xx-sz//2,yy-sz//2
                c.lift(tx,ty,sz,sz,sz*.215,sz*.04,sz*.024,.25)
                c.im.paste(im.resize((sz,sz),LZ),(tx,ty),squircle(sz))
                if sz == 60:
                    c.text(xx,yy+47,'TileGrid',14,pal,615,'m')
    return c.im


def device(board,screen,x,y):
    """Draw the graphite rail, side keys and display at the board's scale."""
    for w,r,dy,blur,alpha in [(426,68,17,16,.17),(424,67,5,4,.16)]:
        board.lift(x-(w-402)/2,y-(w-402)/2,w,w+472,r,blur,dy,alpha)
    for a,b,h in [(-14,149,33),(-14,211,66),(-14,293,66),(411,231,96)]:
        board.box(x+a,y+b,5,h,'#4F5256',2,'#282B31',.8)
    for inset,col in [(12,'#29292A'),(11,'#8F9496'),(10,'#D5D4CF'),
                      (9,'#696A6C'),(7.5,'#1A1A1C'),(6,'#050507')]:
        board.box(x-inset,y-inset,402+2*inset,874+2*inset,col,54+inset)
    screen.box(131,860,140,5,'#14171B',3)
    scaled = screen.im.resize(board.pt((402,874)),LZ)
    mask = Image.new('L',scaled.size)
    ImageDraw.Draw(mask).rounded_rectangle((0,0,scaled.width-1,scaled.height-1),54*board.s,255)
    board.im.paste(scaled,board.pt((x,y)),mask)


def overview():
    c = Canvas(2360,1232,'#F2F1ED',2)
    heading(c,'Tile Calculator','32   /   iOS   /   OFFLINE')
    screens = [layout,picker,materials,projects,paywall]
    captions = [('Layout','Herringbone with a locked origin'),
                ('Dimensions','Fractional inches and sliver alerts'),
                ('Materials','Live quantities and scale PDF'),
                ('Projects','Room totals, share card and settings'),
                ('Pro','Blueprint and one-time unlock')]
    for i,(render,(title,note)) in enumerate(zip(screens,captions)):
        x = 64+i*457
        device(c,render(),x,179)
        c.text(x-2,1129,f'0{i+1}',20,CO,650,'l',True)
        c.text(x+43,1128,title,26,INK,680)
        c.text(x-2,1170,note,19,SUB,475)
    return c.im


def verify(filename,size):
    path = OUT/filename
    with Image.open(path) as im:
        im.verify()
    with Image.open(path) as im:
        im.load()
        assert im.format == 'PNG' and im.mode == 'RGB' and im.size == size
        stats = ImageStat.Stat(im)
        contrast = min(stats.stddev)
        assert contrast > 15 and len(im.resize((256,256)).getcolors(65536)) > 500
        print(f'{filename:22}  {im.width} × {im.height}   {path.stat().st_size:>9,} bytes'
              f'   min channel σ = {contrast:.1f}')


def main():
    bed = limestone()
    icons = [render_icon(bed,k) for k in 'abc']
    comparison(icons).save(OUT/'icon-comparison.png')
    overview().save(OUT/'ui-overview.png')
    for k in 'abc':
        verify(f'icon-option-{k}.png', SIZE)
    verify('icon-comparison.png',(2360,1580))
    verify('ui-overview.png',(4720,2464))


if __name__ == '__main__':
    main()
