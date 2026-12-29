"""Compile the approved design's terrain functions, export native resources and launcher densities."""
from pathlib import Path
import os,sys,subprocess,tempfile,shutil
sys.dont_write_bytecode=True
os.chdir(Path(__file__).resolve().parents[1])
sys.path.insert(0,'design')
import render_design as art
from PIL import Image,ImageDraw
r=Path('android/app/src/main/res')
ios=Path('ios/TrackFolio')
icon=Image.open('design/icon-option-a.png').convert('RGB')
shutil.copyfile('design/icon-option-a.png',ios/'Assets.xcassets/AppIcon.appiconset/AppIcon.png')
# Use the exact geometry of option A solely as an alpha mask for the approved RGB pixels.
with tempfile.TemporaryDirectory(dir=str(Path.cwd())) as tmp:
    engine=art.compile_engine(tmp)
    art.mesh.clear()
    art.medallion()
    raw=subprocess.check_output([engine,'icon','1024',str(49*art.pi/180),'4'],input=art.mesh)
    mask=Image.frombytes('RGBA',icon.size,raw).getchannel('A')
mono=mask.copy()
draw=ImageDraw.Draw(mono)
draw.ellipse((479,202,595,302),fill=0)
for x,y,w,h in [(261,374,772,706),(340,363,700,611),(398,369,639,539)]:
    draw.arc((x,y,w,h),-5,185,fill=0,width=24)
for density,s in zip(['mdpi','hdpi','xhdpi','xxhdpi','xxxhdpi'],[1,1.5,2,3,4]):
    folder=r/('mipmap-'+density)
    folder.mkdir(exist_ok=True)
    for suffix in ['', '_round','_background','_foreground','_monochrome']:
        im=icon.convert('RGBA')
        n=int(s*(48 if suffix in ('','_round') else 108))
        if suffix=='_background': im=Image.new('RGB',icon.size,'#f0ede4')
        elif suffix=='_foreground': im.putalpha(mask)
        elif suffix=='_monochrome':
            im=Image.new('RGBA',icon.size,'white')
            im.putalpha(mono)
        elif suffix=='_round':
            circle=Image.new('L',icon.size)
            ImageDraw.Draw(circle).ellipse((0,0,1023,1023),fill=255)
            im.putalpha(circle)
        if suffix in ('_foreground','_monochrome'):
            # Leave the adaptive icon safe zone clear of launcher mask clipping.
            inset=Image.new('RGBA',icon.size)
            inset.alpha_composite(im.resize((864,864),art.RESAMPLE),(80,80))
            im=inset
        im.resize((n,n),art.RESAMPLE).save(folder/('ic_launcher'+suffix+'.png'))
for v in [26,33]:
    folder=r/f'mipmap-anydpi-v{v}'
    folder.mkdir(exist_ok=True)
    for suffix in ['','_round']:
        layers=['background','foreground']+(['monochrome'] if v==33 else [])
        xml=''.join(f'    <{l} android:drawable="@mipmap/ic_launcher_{l}"/>\n' for l in layers)
        (folder/('ic_launcher'+suffix+'.xml')).write_text('<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'+xml+'</adaptive-icon>\n')
with tempfile.TemporaryDirectory(dir=str(Path.cwd())) as tmp:
    engine=art.compile_engine(tmp)
    raw=subprocess.check_output([engine,'alpine'])
    peak=Image.frombytes('RGB',(1170,1395),raw[:-4])
    y=int.from_bytes(raw[-4:],'little')
    ImageDraw.Draw(peak).ellipse((734,y-22,778,y+22),'#ff992e','white',7)
    for key,im in [('summit',peak),('paper',art.terrain(engine,1170,2532)),('night',art.terrain(engine,1170,2532,1)),('printmap',art.terrain(engine,1080,1350,2,3,(15,48)))]:
        name=key+'.jpg'
        im.save(ios/name,quality=93,optimize=True)
        shutil.copyfile(ios/name,r/'drawable-nodpi'/name)
