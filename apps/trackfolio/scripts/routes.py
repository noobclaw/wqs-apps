"""Generate deterministic illustrative hikes, with dense bends between control points."""
from pathlib import Path
from math import *
from datetime import datetime,timedelta,timezone
root=Path(__file__).resolve().parents[1]

def trace(lat,lon,distance,anchors,heights):
    pts=[]
    for j in range(len(anchors)-1):
        a,b,c,d=[anchors[max(0,min(len(anchors)-1,j+i))] for i in (-1,0,1,2)]
        for k in range(30):
            t=k/30
            def curve(a,b,c,d):
                return b+.5*t*((c-a)+t*(2*a-5*b+4*c-d+t*(3*b-a-3*c+d)))
            x,y=[curve(*p) for p in zip(a,b,c,d)]
            x+=.06*sin(6*pi*t)*sin(t*pi)
            y+=.035*sin(4*pi*t)*sin(t*pi)
            h=heights[j]+(heights[j+1]-heights[j])*(.5-.5*cos(pi*t))
            pts.append((x,y,round(h,2)))
    pts.append((*anchors[-1],heights[-1]))
    size=distance/sum(hypot(x-X,y-Y) for (x,y,_),(X,Y,_) in zip(pts,pts[1:]))/111195
    return [(round(lat+size*y,8),round(lon+size*x/cos(radians(lat)),8),h) for x,y,h in pts]

def write(name,s):
    for directory in ['ios/TrackFolio','android/app/src/main/assets']:
        (root/directory/name).write_text('<?xml version="1.0" encoding="UTF-8"?>\n'+s+'\n')

def point(p):
    return f'lat="{p[0]}" lon="{p[1]}"'

def time(i):
    return (datetime(2026,7,3,6,tzinfo=timezone.utc)+timedelta(seconds=i*35)).strftime('%Y-%m-%dT%H:%M:%SZ')

gpx='<gpx version="1.1" creator="TrackFolio" xmlns="http://www.topografix.com/GPX/1/1" xmlns:gpxx="http://www.garmin.com/xmlschemas/GpxExtensions/v3">\n'
pts=trace(46.58,11.704,14600,[(0,0),(.35,1),(.08,2),(1,2.8),(.25,4),(1,5),(1.7,6.3),(2.8,5.8),(2.4,4.7),(3.8,4),(3.35,3),(4.4,2.2),(3.8,.8),(2.5,1.4),(1.5,.35),(.12,.04)],[1710,1800,1790,1940,2020,2210,2518,2420,2300,2340,2150,2000,1920,1954,1810,1710])
s=gpx
for i,n in zip([30,90,180,240,330,420],['Furnes','Rifugio Firenze','Seceda','Pieralongia','Col Raiser','Sangon']):
    p=pts[i]
    s+=f'<wpt {point(p)}><ele>{p[2]}</ele><name>{n}</name></wpt>\n'
s+='<trk><name>Dolomites · Seceda Loop</name><trkseg>\n'
for i,p in enumerate(pts):
    s+=f'<trkpt {point(p)}><ele>{p[2]}</ele><time>{time(i)}</time></trkpt>\n'
write('Dolomites_Seceda_Loop.gpx',s+'</trkseg></trk></gpx>')
pts=trace(34.967,135.772,8400,[(0,0),(1,.4),(1.3,2),(2,2.3),(3.5,4),(4.6,3),(3.4,1),(2.3,.6),(2,-1),(0,0)],[32,55,110,98,233,160,75,100,45,32])
s='<kml xmlns="http://www.opengis.net/kml/2.2"><Document><name>Kyoto · Fushimi Ridge</name>\n'
def coord(p): return f'{p[1]},{p[0]},{p[2]}'
for i,n in zip([30,60,120],['千本鳥居','四ツ辻','稲荷山']):
    s+=f'<Placemark><name>{n}</name><Point><coordinates>{coord(pts[i])}</coordinates></Point></Placemark>\n'
write('Kyoto_Fushimi_Ridge.kml',s+'<Placemark><LineString><coordinates>\n'+'\n'.join(map(coord,pts))+'</coordinates></LineString></Placemark></Document></kml>')
pts=trace(46.51,10.42,22100,[(0,0),(1,1),(-.3,1.8),(1,2.2),(-.5,3),(1.1,3.6),(0,4),(1.3,4.6),(.1,5.2),(2.8,5.6),(3,7),(4,6),(4,4),(5.5,3),(4.7,1),(6,0)],[1490,1620,1750,1820,1970,2100,2240,2350,2480,2660,2758,2670,2490,2200,1900,1770])
s=gpx+'<rte><name>Alpine Pass · Stelvio</name>\n'
for i in range(0,len(pts),90):
    s+=f'<rtept {point(pts[i])}><ele>{pts[i][2]}</ele><name>Passo {i//90+1}</name><extensions><gpxx:RoutePointExtension>\n'
    for p in pts[i+1:i+90]:
        s+=f'<gpxx:rpt {point(p)}><gpxx:ele>{p[2]}</gpxx:ele></gpxx:rpt>\n'
    s+='</gpxx:RoutePointExtension></extensions></rtept>\n'
write('Alpine_Pass_Garmin_Route.gpx',s+'</rte></gpx>')
