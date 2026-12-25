"""Run python3 _gen/build.py on macOS. SVG plates use a 2x Chrome viewport."""
import os,sys,subprocess as sp,struct,tempfile,html
from pathlib import Path
from decimal import Decimal, ROUND_HALF_UP
here=Path(__file__).resolve().parent
os.chdir(here)
chrome='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
temp=tempfile.TemporaryDirectory(dir=here)
tmp=Path(temp.name)
os.environ['TMPDIR']=str(tmp)
native=False
layers=[];defs=[]
def group(x=0,y=0,s=1,clip=None):
    layers.append(f'<g transform="translate({x} {y}) scale({s})"'+(f' clip-path="url(#{clip})"' if clip else '')+'>')
def end():layers.append('</g>')
def shape(tag,params,col,stroke=0,alpha=1,shadow=None):
    paint=f'fill="{col}" fill-rule="evenodd"' if not stroke else f'fill="none" stroke="{col}" stroke-width="{stroke}" stroke-linecap="round" stroke-linejoin="round"'
    if shadow:
        y,b,c,a=shadow
        name=f'f{len(defs)}'
        defs.append(f'<filter id="{name}" x="-80%" y="-80%" width="260%" height="260%"><feDropShadow dx="0" dy="{y}" stdDeviation="{b}" flood-color="{c}" flood-opacity="{a}"/></filter>')
        paint+=f' filter="url(#{name})"'
    layers.append(f'<{tag} {params} {paint} opacity="{alpha}"/>')
def rect(x,y,w,h,r,c,*a,**kw):shape('rect',f'x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}"',c,*a,**kw)
def path(d,c,*a,**kw):shape('path',f'd="{d}"',c,*a,**kw)
def dot(x,y,r,c,*a,**kw):shape('circle',f'cx="{x}" cy="{y}" r="{r}"',c,*a,**kw)
def grad(x,y,X,Y,*cols):
    n=f'g{len(defs)}'
    stops=''.join(f'<stop offset="{i/(len(cols)-1)}" stop-color="{v}"/>' for i,v in enumerate(cols))
    defs.append(f'<linearGradient gradientUnits="userSpaceOnUse" id="{n}" x1="{x}" y1="{y}" x2="{X}" y2="{Y}">{stops}</linearGradient>')
    return f'url(#{n})'
def clip():
    n=f'c{len(defs)}'
    defs.append(f'<clipPath id="{n}">{layers.pop()}</clipPath>')
    return n
def txt(x,y,t,size,c,w=400,align='start',style='sans',ls=0,m=0):
    layers.append(f'<text x="{x}" y="{y}" class="{style}" font-size="{size}" font-weight="{w}" letter-spacing="{ls}" text-anchor="{align}" fill="{c}" data-max="{m}">{html.escape(t)}</text>')
def picture(name,x,y,w,h):
    layers.append(f'<image x="{x}" y="{y}" width="{w}" height="{h}" href="../{name}.png"/>')
def finish(name,w,h,scale=2):
    global native
    width,height=int(w*scale/2),int(h*scale/2)
    style="""<style>@font-face{font-family:Source;src:url('SourceSerif4-Semibold.otf');font-weight:600}text{font-family:-apple-system,BlinkMacSystemFont,system-ui,sans-serif}.serif{font-family:Source,serif}.money,.serif{font-variant-numeric:tabular-nums}text{white-space:pre}</style>"""
    svg=f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {w} {h}"><defs>{style}{"".join(defs)}</defs><g>{"".join(layers)}</g></svg>'
    layers.clear();defs.clear()
    file=here/(name+'.svg')
    file.write_text(svg)
    png=here.parent/(name+'.png')
    if not native:
        browser=here/'plate.html'
        browser.write_text('<!doctype html><meta charset="utf-8"><style>body{margin:0;overflow:hidden}svg{display:block}</style>'+svg)
        try:
            sp.run([chrome,'--headless=new','--disable-gpu','--hide-scrollbars',f'--screenshot={png}',f'--window-size={width},{height}','--force-device-scale-factor=2','--force-color-profile=srgb','--disable-background-networking','--no-first-run',f'--user-data-dir={tmp}/profile','--virtual-time-budget=2000',browser.as_uri()],timeout=25,check=True)
        except (OSError,sp.SubprocessError) as err:
            print('Chrome unavailable:',err,flush=True)
            native=True
            sp.run(['clang','-fobjc-arc',*[f for fw in ('AppKit','CoreText','CoreGraphics','ImageIO') for f in ('-framework',fw)],'render.m','-o',tmp/'render'],check=True)
        finally:browser.unlink()
    if native:sp.run([tmp/'render',file],check=True)
    with png.open('rb') as f: assert struct.unpack('>II',f.read(24)[16:])==(width*2,height*2)
    print(name,width*2,height*2)
def soft(d,top,base,dy=20):
    path(d,base,shadow=(dy,dy*1.45,'#05171D',.24))
    path(d,base,shadow=(dy*.18,dy*.28,'#061923',.18))
    path(d,top)
def square(x,y,w,h,r):
    t=r*1.5;u=r*.51
    return f'M{x+t} {y} L{x+w-t} {y} C{x+w-u} {y} {x+w} {y+u} {x+w} {y+t} L{x+w} {y+h-t} C{x+w} {y+h-u} {x+w-u} {y+h} {x+w-t} {y+h} L{x+t} {y+h} C{x+u} {y+h} {x} {y+h-u} {x} {y+h-t} L{x} {y+t} C{x} {y+u} {x+u} {y} {x+t} {y} Z'
ivory='#F8F6F0'
def icons():
    rect(0,0,1024,1024,0,grad(280,1024,740,0,'#0B4654','#126375'))
    sheet='M307 184 L619 184 L799 364 L799 758 Q799 840 717 840 L307 840 Q225 840 225 758 L225 266 Q225 184 307 184 Z'
    soft(sheet,grad(455,185,555,840,'#FFFEFA',ivory,'#EDEAE1'),ivory,24)
    path(sheet,ivory)
    group(clip=clip())
    fold='M619 184 L799 364 L685 364 Q619 364 619 298 Z'
    path(fold,'#ECEAE2',shadow=(12,14,'#193945',.22))
    path(fold,grad(636,350,706,266,'#E2E2DB','#FFFEF8'))
    end()
    for i,length in enumerate([196,286,376]):rect(324,345+i*86,length,40,12,'#344D59')
    rect(324,664,221,49,14,'#1F9D64')
    finish('icon-option-a',1024,1024,1)
    rect(0,0,1024,1024,0,grad(256,1024,820,0,'#141A20','#1F2831'))
    rear=square(221,189,469,559,75)
    soft(rear,grad(400,189,560,748,'#20869C','#167489','#106174'),'#167489')
    front='M444 278 L696 278 C774 278 803 307 803 385 L803 728 C803 806 774 835 696 835 L630 835 C630 759 510 759 510 835 L444 835 C366 835 337 806 337 728 L337 385 C337 307 366 278 444 278 Z'
    soft(front,grad(570,278,570,835,'#FFFEF9',ivory,'#EEEBE3'),ivory,18)
    for i,width in enumerate([271,188]): rect(705-width,454+104*i,width,46,14,'#273B47')
    finish('icon-option-b',1024,1024,1)
    rect(0,0,1024,1024,0,grad(512,0,512,1024,'#F6F4EE','#F1EEE6','#EAE5DA'))
    emblem=square(200,200,624,624,151)
    path(emblem,'#0E5A6D',shadow=(15,19,'#123A41',.22))
    path(emblem,'#0E5A6D',shadow=(3,4,'#11343D',.14))
    path(emblem,grad(375,200,645,826,'#126779','#0E5A6D','#0B4F61'))
    for i,H in enumerate([132,218,294]):rect(323+143*i,714-H,92,H,19,'#F6F4EE')
    dot(655,331,56,"#F6F4EE")
    dot(655,331,40,"#D97706")
    finish('icon-option-c',1024,1024,1)
if __name__=='__main__' and (len(sys.argv)==1 or 'icons' in sys.argv):icons()
WHITE='#FFFFFF'
def theme(dark=False):
    global bg,surface,sub,ink,muted,hair,brand,paid,pending,late,on,light
    light=not dark
    bg,surface,sub,ink,muted,hair,brand,paid,pending,late,on=('#111417','#1A1F24','#232A31','#F2F4F7','#94A0AD','#2C353E','#2FA4BD','#34C77B','#F59E0B','#F87171','#111417') if dark else ('#F7F6F2',WHITE,'#EFECE6','#12171D','#5B6570','#E3DFD7','#0F5E70','#157A4B','#B45309','#B91C1C',WHITE)
def rule(x,y,X,c=None,th=.5):rect(x,y,X-x,th,0,c or hair)
def center(x,y,t,size,col,w=500,*a,**kw):txt(x,y,t,size,col,w,'middle',*a,**kw)
def right(x,y,t,size,col,w=500,*a,**kw):txt(x,y,t,size,col,w,'end',*a,**kw)
def glyph(key,x,y,size,col,weight=1.75):
    group(x-size/2,y-size/2,size/24)
    def pen(d):path(d,col,weight)
    if key=='gear':
        import math
        p=[]
        for k in range(8):
            for a,r in [(-22.5,8.3),(-15.5,8.4),(-9,10.55),(9,10.55),(15.5,8.4)]:
                t=math.radians(45*k+a)
                p.append(f'{12+r*math.cos(t):.3f} {12+r*math.sin(t):.3f}')
        pen('M'+' L'.join(p)+' Z')
        dot(12,12,3.55,col,weight)
    elif key=='share':
        pen('M8 8.5 L5.5 8.5 Q3.9 8.5 3.9 10.2 L3.9 20 Q3.9 21.7 5.6 21.7 L18.4 21.7 Q20.1 21.7 20.1 20 L20.1 10.2 Q20.1 8.5 18.5 8.5 L16 8.5 M12 14.5 L12 1.6 M8 5.6 L12 1.6 L16 5.6')
    elif key=='plus':pen('M4 12 L20 12 M12 4 L12 20')
    elif key=='x':pen('M5 5 L19 19 M19 5 L5 19')
    elif key=='down':pen('M5 9 L12 16 L19 9')
    elif key=='next':pen('M9 5 L16 12 L9 19')
    elif key=='back':pen('M15 3 L6 12 L15 21')
    elif key=='expand':pen('M14 3 L21 3 L21 10 M21 3 L14 10 M10 21 L3 21 L3 14 M3 21 L10 14')
    elif key=='print':
        pen('M6 8 L6 2 L18 2 L18 8 M6 17 L2 17 L2 10 Q2 8 4 8 L20 8 Q22 8 22 10 L22 17 L18 17 M6 14 L18 14 L18 22 L6 22 Z')
        dot(18,11,1,col)
    elif key=='docs':
        rect(7,2,14,17,2,col,weight)
        pen('M16 22 L5 22 Q3 22 3 20 L3 6 M11 7 L17 7 M11 11 L15 11')
    elif key=='people':
        dot(9,8,3.8,col,weight)
        pen('M1 20 C1 12 17 12 17 20 Z M16 4.5 C20 5 20 11 16 11.5 M18 14.8 Q23 16 22.5 20 L20 20')
    elif key=='backup':
        rect(3,7,18,14,2,col,weight)
        rect(2,3,20,4,1.2,col,weight)
        pen('M9 11 L15 11')
    elif key=='more':
        for i in [5,12,19]:dot(i,12,1.7,col)
    end()
def system(dark=False):
    theme(dark)
    rect(0,0,390,844,0,bg)
    center(52,31,'9:41',16,ink,600,ls=-.25)
    for i in range(4):rect(286+i*4.5,29.5-(5+i*2.3),3.2,5+i*2.3,1,ink)
    path('M308 21 Q316.5 13.7 325 21 L323.1 23 Q316.5 17.55 309.9 23 Z M311.1 24.4 Q316.5 19.8 321.9 24.4 L320 26.4 Q316.5 23.5 313 26.4 Z M314.15 27.65 Q316.5 25.6 318.85 27.65 L316.5 30.1 Z',ink)
    rect(330,18,24,12,3.5,ink,1,alpha=.45)
    rect(331.7,19.7,20.6,8.6,2,ink)
    path('M355.5 22 Q359 24 355.5 26 Z',ink,alpha=.55)
    rect(128,831,134,5,2.5,ink)
def money(a):return f'${a:,.2f}'
def ledger(dark=False):
    system(dark)
    txt(20,91,'Billstead',35,ink,600,'start','serif',-.95)
    glyph('share',302,78,23,ink)
    glyph('gear',350,78,24,ink)
    rule(20,111,370)
    txt(20,141,'Outstanding',15,muted,500)
    right(352,141,'All time',14,brand,600)
    glyph('down',363,136,14,brand,2.5)
    rows=[
        ('Northbridge Studio','INV-1048','Due Dec 30',1485,'Pending',pending),
        ('Alder & Co.','INV-1047','Due Dec 18',1400,'Overdue',late),
        ('Harbor Electric','INV-1046','Due Dec 28',1965,'Pending',pending),
        ('Finch Design','EST-0024','Dec 16',2750,'Estimate',brand),
        ('Westlake Homes','INV-1045','Dec 14',8600,'Paid',paid),
        ('Cedar Works','INV-1044','Dec 10',3800,'Paid',paid)]
    amounts=[sum(r[3] for r in rows if r[4]==s) for s in ('Paid','Pending','Overdue')]
    txt(18,193,money(sum(amounts[1:])),51,ink,600,'start','serif',-1.55,345)
    rect(20,213,350,12,4,WHITE)
    group(clip=clip())
    rect(20,213,350,12,0,WHITE)
    x=20
    for c,amt in zip((paid,pending,late),amounts):
        width=346*amt/sum(amounts)
        rect(x,213,width,12,0,c)
        x+=width+2
    end()
    for i,(name,c,amt) in enumerate(zip(('Paid','Pending','Overdue'),(paid,pending,late),amounts)):
        xx=[20,145,270][i]
        dot(xx+4,248,4,c)
        txt(xx+15,252.5,name,13,muted,500)
        txt(xx,275,f'${amt:,}',17,ink,600,'start','money',-.35)
    x=16
    for i,(name,w) in enumerate([('All 6',47),('Unpaid 3',75),('Overdue 1',82),('Paid 2',60),('Estimates 1',90)]):
        width=w-3
        rect(x,301,width,32,10,brand if i==0 else sub)
        center(x+width/2,321.5,name,12.5,on if not i else ink,600 if not i else 500,ls=-.17,m=width-10)
        x+=width+5
    rect(0,351,390,384,0,surface)
    rule(0,351,390)
    for i,(client,num,date,amount,status,color) in enumerate(rows):
        y=351+i*64
        txt(20,y+26,client,16,ink,600,ls=-.28,m=225)
        txt(20,y+46,num+'  ·  '+date,12.5,muted,400,ls=-.04,m=225)
        right(370,y+26,money(amount),16,ink,600,'money',-.28,116)
        w={'Paid':39,'Pending':62,'Estimate':65,'Overdue':64}[status]
        rect(370-w,y+33,w,20,4,color,alpha=.065 if light else .12)
        center(370-w/2,y+47,status,11.5,color,600,m=w-6)
        rule(20 if i!=5 else 0,y+63.5,370 if i!=5 else 390)
    rect(20,753,207,54,10,brand)
    glyph('plus',68,780,19,on,2.1)
    center(137,786,'New Invoice',16.5,on,600,ls=-.2)
    rect(239,753,131,54,10,sub)
    glyph('plus',265,780,18,brand,2.2)
    center(317,786,'Estimate',16,brand,600,ls=-.2)
    finish('ui-04-ledger-dark' if dark else 'ui-01-ledger-light',390,844)
if __name__=='__main__' and (len(sys.argv)==1 or 'ledger' in sys.argv):ledger();ledger(True)
def preview(x,y,w,items,subtotal,tax,total):
    # Coordinates in A4 millimetres.
    group(x,y,w/210)
    rect(0,0,210,297,0,WHITE,shadow=(4,7,ink,.14))
    rect(0,0,210,297,0,WHITE,shadow=(.8,1,ink,.1))
    rect(15,16,6,17,0,brand)
    rect(23,16,6,11,0,brand)
    txt(34,28,'Fieldwork',14,ink,600,'start','serif',-.45)
    right(195,28,'Invoice',17,brand,600,'serif')
    right(195,40,'INV-1048',7.8,muted)
    txt(15,44,'Fieldwork Interiors',7.5,ink,600)
    txt(15,54,'124 Oak St, Portland, ME',7,muted)
    rule(15,65,195,brand,1)
    txt(15,80,'BILL TO',6.5,muted,600,ls=.6)
    txt(15,92,'Northbridge Studio',9,ink,600)
    txt(15,103,'61 Union St, Portland, ME',7,muted)
    for i,(title,date) in enumerate([('Issued','Dec 16, 2026'),('Due','Dec 30, 2026')]):
        txt(114,80+i*12,title,7,muted)
        right(195,80+i*12,date,7,ink)
    rect(15,117,180,16,0,brand)
    txt(19,128,'Description',7,WHITE,600)
    for xx,label in [(108,'Qty'),(146,'Rate'),(191,'Amount')]:right(xx,128,label,7,WHITE,600)
    for i,(name,qty,price) in enumerate(items):
        yy=146+i*19
        txt(19,yy,name,7.3,ink,500)
        for xx,v in [(108,str(qty)),(146,money(price)),(191,money(price*qty))]:right(xx,yy,v,7.1,ink,500,'money')
        rule(15,yy+6,195,hair,.75)
    for i,(label,val) in enumerate([('Subtotal',subtotal),('Tax (10%)',tax)]):
        txt(91,187+13*i,label,7.5,muted)
        right(191,187+13*i,money(val),7.5,ink,500,'money')
    rule(91,208,195,brand,1)
    txt(91,223,'Total due',8.5,brand,600)
    right(191,223,money(total),10,brand,600,'money')
    path('M15 249 C21 240 37 227 39 230 C42 236 16 259 19 249 C22 242 35 241 47 241 M30 250 Q54 222 48 235 Q28 262 45 248 C56 237 47 256 58 245 Q65 239 61 248 L68 245 Q72 251 83 242 M19 256 Q48 249 85 250',brand,1.2)
    txt(15,266,'Ellis Reed  ·  Fieldwork Interiors',6.7,muted)
    rule(15,276,195)
    txt(15,287,'Thank you for your business.',6.4,muted)
    right(195,287,'1 / 1',6.4,muted)
    end()
def editor():
    system()
    glyph('back',28,69,20,brand,2.5)
    center(195,75,'INV-1048',18,ink,600)
    glyph('share',353,69,21,brand)
    rect(20,98,350,36,10,sub)
    rect(138,100,114,32,10,WHITE,shadow=(1,1.4,ink,.14))
    for i,label in enumerate(['Estimate','Invoice','Receipt']):
        center(78+i*117,121,label,14,ink,600 if i==1 else 500)
    rect(20,148,350,88,10,surface)
    txt(34,175,'Client',14,muted,500)
    right(333,175,'Northbridge Studio',15,ink,600)
    glyph('next',350,170,15,muted,2)
    rule(34,192,356)
    txt(34,219,'Issued',14,muted)
    txt(86,219,'Dec 16',14,ink,500)
    rect(194,204,.5,20,0,hair)
    txt(211,219,'Due',14,muted)
    right(354,219,'Dec 30, 2026',14,ink,500)
    txt(21,266,'Line items',17,ink,600,ls=-.3)
    glyph('plus',290,261,15,brand,2.5)
    right(369,266,'Add item',14,brand,600)
    items=[('Installation',8,Decimal('125.00')),('Oak shelving',2,Decimal('175.00'))]
    subtotal=sum(q*p for _,q,p in items)
    tax=(subtotal*Decimal('.10')).quantize(Decimal('.01'),rounding=ROUND_HALF_UP)
    total=subtotal+tax
    assert total==Decimal('1485.00')
    rect(20,279,350,176,10,surface)
    for i,(name,q,p) in enumerate(items):
        yy=306+i*44
        txt(34,yy,name,14.5,ink,500,ls=-.18,m=111)
        right(251,yy,str(q)+' × '+money(p),13,muted,400,'money',-.1,100)
        right(356,yy,money(p*q),14.5,ink,500,'money',-.15,98)
        rule(34,yy+17,356)
    txt(34,389,'Discount',13,brand,500)
    glyph('plus',104,384,13,brand,2.3)
    txt(154,389,'Subtotal',13,muted)
    right(356,389,money(subtotal),13.5,ink,500,'money')
    txt(154,410,'Tax (10%)',13,brand,500)
    right(356,410,money(tax),13.5,ink,500,'money')
    txt(34,440,'Total',17,ink,600)
    right(356,441,money(total),23,ink,600,'serif',-.55)
    rect(20,469,350,271,16,sub)
    txt(35,495,'Preview PDF',14,ink,600)
    right(327,495,'A4',13,muted,500)
    glyph('expand',349,490,17,brand,2)
    preview(118,507,154,items,subtotal,tax,total)
    rect(20,753,350,54,10,brand)
    glyph('print',113,780,20,on,1.8)
    center(211,786,'Export & Print PDF',16.5,on,600)
    finish('ui-02-editor-pdf',390,844)
def engraving():
    import math
    # Interlaced elliptical guilloché around the outer edge of the price panel.
    rect(20,558,350,96,10,surface)
    group(clip=clip())
    for k in range(48):
        coords=[]
        a=k*math.pi/24
        for i in range(101):
            u=i*math.pi/50
            x=62*math.cos(u);y=29*math.sin(u)
            coords.append('%.2f %.2f'%(321+(24+x)*math.cos(a)-y*math.sin(a),609+(24+x)*math.sin(a)+y*math.cos(a)))
        path('M'+' L'.join(coords)+' Z',brand,.45,alpha=.45)
    end()
def paywall():
    system()
    txt(24,84,'Billstead',28,ink,600,'start','serif',-.7)
    dot(348,75,16,sub)
    glyph('x',348,75,17,ink,2.2)
    rule(24,107,366)
    txt(24,144,'3 Free Watermark-Free Docs Used',14,brand,600,ls=.05,m=340)
    txt(22,199,'Pay Once.',46,ink,600,'start','serif',-1.6)
    txt(22,246,'Own Forever.',46,ink,600,'start','serif',-1.6,m=345)
    benefits=[('docs','Unlimited documents','Create invoices, estimates and receipts.'),
              ('print','Print and share PDFs','Export clean copies without a watermark.'),
              ('people','Unlimited clients and items','Import your contacts and prices by CSV.'),
              ('backup','Full ZIP and CSV backups','Restore your ledger on a new device.')]
    for i,(ic,name,detail) in enumerate(benefits):
        y=300+i*66
        glyph(ic,39,y+5,25,brand,1.65)
        txt(70,y,name,16,ink,600,ls=-.24,m=296)
        txt(70,y+20,detail,13.5,muted,400,ls=-.12,m=296)
        if i<3:rule(70,y+36,366)
    rect(20,558,350,96,10,surface)
    engraving()
    rect(20,558,350,96,10,hair,.6)
    txt(38,590,'Billstead Pro',15,ink,600)
    txt(36,634,'$19.99',38,ink,600,'start','serif',-1.1,m=115)
    txt(153,631,'One-Time',14,muted,500)
    center(195,682,'You can always export your existing documents.',13,muted,400,ls=-.12,m=350)
    rect(20,703,350,54,10,brand)
    center(195,736,'Unlock Billstead Forever',17,WHITE,600,ls=-.28)
    center(116,794,'Restore Purchases',14,brand,500)
    dot(207,789,1.6,muted)
    center(280,794,'Privacy Policy',14,brand,500)
    finish('ui-03-paywall',390,844)
if __name__=='__main__' and (len(sys.argv)==1 or 'editor' in sys.argv):editor()
if __name__=='__main__' and (len(sys.argv)==1 or 'paywall' in sys.argv):paywall()
def wallpaper(w,h,dark):
    rect(0,0,w,h,16,bg)
    group(clip=clip())
    colors=([('#1A3756','#0C192E','#1A3857'),('#355D80','#274869','#12243C'),('#245267','#14334C','#0E182D'),('#193347','#21677C','#0D1F35'),('#10263A','#1C3849','#163854')] if dark else
            [('#B5CDE1','#E9F2F4','#B3DAE8'),('#98BDDF','#A4CFE7','#E7F0F0'),('#F5E7CC','#F6D4C1','#FFEDE0'),('#A6CBD3','#81AEC6','#C4DDEA'),('#FAECE3','#FAEDCE','#F5D4AD')])
    rect(0,0,w,h,0,grad(0,0,w,h,*colors[0]))
    path('M0 0 L660 0 C380 63 367 240 0 188 Z',grad(0,10,370,225,*colors[1]))
    path('M-20 66 C159 2 232 100 445 145 C688 205 855 104 914 -15 L1190 -15 C1119 73 972 189 747 202 L-20 202 Z',grad(485,35,520,210,*colors[2]))
    path('M746 202 C1051 162 1112 26 1243 -48 L1530 -48 L1530 205 Z',grad(1100,-75,1200,214,*colors[3]))
    path('M1000 196 C1316 186 1263 61 1490 18 L1490 202 Z',grad(1285,40,1420,160,*colors[4]))
    end()
def appicon(x,y,size,letter):
    r=size*.225
    d=square(x,y,size,size,r)
    path(d,{'a':'#105969','b':'#1A2229','c':ivory}[letter],shadow=(size*.032,size*.05,'#111C23',.13))
    path(d,ivory)
    group(clip=clip())
    picture('icon-option-'+letter,x,y,size,size)
    end()
    path(d,ink,.7,alpha=.10)
def heading(label,desc,h):
    txt(66,h,'Billstead',42,ink,600,'start','serif',-1.2)
    rect(249,h-29,1,33,0,'#C4C5BE')
    txt(275,h-3,label,23,muted,500,ls=-.5)
    right(1734,h-4,desc,16,muted,500,ls=.16)
def comparison():
    theme()
    rect(0,0,1800,920,0,bg)
    heading('App icon studies','iOS Home Screen',77)
    rule(66,117,1734,'#D6D5CE',1)
    columns=[536,1014,1492]
    for y,label,size in [(271,'App icon',180),(553,'Light wallpaper',60),(760,'Dark wallpaper',60)]:
        txt(66,y,label,21,ink,600,ls=-.5)
        txt(66,y+30,f'{size} × {size} px',17,muted,400,'start','money')
    for i,(letter,name) in enumerate(zip('abc',['Precision Ledger Fold','Dual-Layer Receipt Monolith','Swiss Balance Pillar'])):
        x=columns[i]
        appicon(x-90,167,180,letter)
        center(x,388,'OPTION '+letter.upper(),14,brand,700,ls=1.8)
        center(x,421,name,25,ink,600,'serif',ls=-.4)
    for dark in [False,True]:
        y=473+207*dark
        group(295,y)
        wallpaper(1439,174,dark)
        for i,letter in enumerate('abc'):
            x=columns[i]-295
            appicon(x-30,46,60,letter)
            center(x,125,'Billstead',12.5,WHITE if dark else ink,500,ls=-.08)
        end()
    finish('icon-comparison',1800,920,1)
def phone(cx,top,name):
    ww=366;hh=ww*844/390
    x=cx-ww/2;y=top
    d=square(x-12,y-12,ww+24,hh+24,57)
    path(d,'#393A3E',shadow=(12,16,ink,.19))
    for yy,length in [(130,28),(192,55),(263,55)]:
        rect(x-14,y+yy,4,length,1.5,'#55565A')
    rect(x+ww+10,y+213,4,84,1.5,'#55565A')
    path(d,grad(x-10,y,x+ww+10,y+hh,'#797D80','#333639','#707478','#393C40','#898C8F'),3)
    path(square(x-10,y-10,ww+20,hh+20,55),'#090B0C')
    path(square(x,y,ww,hh,45),ink)
    group(clip=clip())
    picture(name,x,y,ww,hh)
    end()
    rect(cx-52,y+8,104,28,14,'#06080A')
    dot(cx+37,y+22,7,'#0F1216')
    dot(cx+37,y+22,4,grad(cx+34,y+19,cx+40,y+26,'#192538','#0D121D'))
    dot(cx+38,y+21,1.4,'#28364B')
def overview():
    theme()
    rect(0,0,1800,1020,0,grad(0,0,0,1020,'#F5F4F0','#ECEBE6'))
    heading('Core screens','iPhone   ·   390 × 844 pt',65)
    for i,(name,label) in enumerate([('ledger-light','Ledger  ·  Light'),('editor-pdf','Editor & PDF preview'),('paywall','Permanent unlock'),('ledger-dark','Ledger  ·  Dark')]):
        x=258+i*428
        phone(x,120,'ui-0'+str(i+1)+'-'+name)
        center(x,978,label,21,ink,600,ls=-.35)
    finish('ui-overview',1800,1020,1)
if __name__=='__main__' and (len(sys.argv)==1 or 'boards' in sys.argv):comparison();overview()
