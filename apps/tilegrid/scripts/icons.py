"""Package the approved master at Android density and adaptive safe-zone sizes."""
from PIL import Image, ImageDraw, ImageOps
from pathlib import Path
root = Path(__file__).resolve().parents[1]
src = Image.open(root/'design/icon-option-a.png')
res = root/'android/app/src/main/res'
# Preserve the original stone around the mark. Extend the top texture over the
# adaptive background so launcher parallax will never reveal a blank margin.
stone = ImageOps.mirror(src.crop((0,0,1024,120))).resize(src.size)
alpha = Image.new('L',src.size)
pen = ImageDraw.Draw(alpha)
pen.polygon([(183,513),(451,278),(462,287),(570,176),(844,407),(844,461),(751,538),(842,609),(842,669),(729,764),(553,618),(553,640),(293,859),(176,766),(176,714),(266,632),(180,560)],fill=255)
fg=src.copy()
fg.putalpha(alpha)
mono=Image.new('RGBA',src.size)
pen=ImageDraw.Draw(mono)
for x,y,s in [(476,286,1),(194,511,-1),(473,488,1),(194,718,-1)]:
    pen.polygon([(x,y),(x+97,y-88),(x+345,y+216*s-88*(s==1)),(x+248,y+216*s)] if s==1 else
                [(x,y),(x+248,y-216),(x+345,y-128),(x+97,y+88)],fill='white')
for name,n in zip(['mdpi','hdpi','xhdpi','xxhdpi','xxxhdpi'],[48,72,96,144,192]):
    d=res/('mipmap-'+name)
    d.mkdir(parents=True,exist_ok=True)
    def save(img,suffix,size):
        img.resize((size,size),Image.Resampling.LANCZOS).save(d/('ic_launcher'+suffix+'.png'))
    save(src,'',n)
    circle=Image.new('L',src.size)
    ImageDraw.Draw(circle).ellipse((0,0,1023,1023),fill=255)
    rounded=src.copy()
    rounded.putalpha(circle)
    save(rounded,'_round',n)
    size=n*9//4
    save(stone,'_background',size)
    for suffix,img in [('_foreground',fg),('_monochrome',mono)]:
        save(ImageOps.expand(img,border=104,fill=(0,0,0,0)),suffix,size)
for version in [26,33]:
    d=res/f'mipmap-anydpi-v{version}'
    d.mkdir(exist_ok=True)
    layers=['background','foreground']+(['monochrome'] if version==33 else [])
    xml='<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
    for layer in layers:
        xml+=f'    <{layer} android:drawable="@mipmap/ic_launcher_{layer}"/>\n'
    for name in ['ic_launcher','ic_launcher_round']:
        (d/(name+'.xml')).write_text(xml+'</adaptive-icon>\n')
