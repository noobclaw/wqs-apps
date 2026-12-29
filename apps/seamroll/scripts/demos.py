"""Draw the three reproducible fixtures with system type. Run from apps/seamroll."""
import runpy
from random import Random
from PIL import Image,ImageDraw

plate=runpy.run_path("design/render_design.py")
font=plate["font"]
plate["landscape"]().save("shared/hero.png")
rng=Random(33)
def label(x,y,text,size,color,bold=False,mono=False):
    d.text((x,y),text,fill=color,font=font(size,680 if bold else 450,"mono" if mono else "sans"),anchor="lm")
def box(x,y,w,h,fill,r=0):
    d.rounded_rectangle((x,y,x+w-1,y+h-1),r,fill)
chat=["Are we still on for sunrise?","Yes! The first train leaves at 5.","I’ll bring coffee.","And the little film camera?","Already packed it.","Meet at the north entrance.","Just got here. Platform 2?","Yes, past the newsstand.","Look at the light over the lake.","That’s the trail up to the ridge.","Let’s take the longer route.","It’s so quiet out here.","Save a frame for the way back.","I counted twelve swans!","The ferry leaves in ten.","Want to stay for lunch?","There’s a place by the bridge.","The one with the blue door?","That’s it. See you inside.","Two bowls of noodles, please.","Got us a table by the window.","I sent you the contact sheet.","Love the last one.","Let’s do this again next week."]
for dark in [False,True]:
    bg,fg=("#10141d","#f3f6ff") if dark else ("#fff","#14263d")
    canvas=Image.new("RGB",(720,3540),bg)
    d=ImageDraw.Draw(canvas)
    if dark:
        for i in range(30):
            y=i*118
            box(24,y+5,672,106,"#1c2432",20)
            col=rng.choice(["#ec855e","#83acec","#61ceb5","#d9bb72"])
            box(48,y+28,60,60,col,18)
            label(60,y+59,f"{i+1:02}",26,bg,True,True)
            label(135,y+39,["Focus mode","Display","Camera access","Storage","Local backup","Daily summary"][i%6],29,fg,True)
            label(135,y+79,f"Changed at {8+i//4:02}:{rng.randrange(60):02}   /   {rng.randrange(1000,9999)}",21,"#97abc5",False,True)
            enabled=rng.random()>.4
            box(573,y+35,92,48,"#38ad86" if enabled else "#536074",24)
            box(620 if enabled else 578,y+39,40,40,"white",20)
    else:
        for i,line in enumerate(chat):
            y=148*i
            mine=i%4 in [1,2]
            w=int(font(29,450,"sans").getlength(line))+62
            x=688-w if mine else 32
            label(x+14,y+28,("You" if mine else "Mina")+"   ·   "+f"{6+i//6}:{i*9%60:02}",22,"#61748b",True)
            box(x,y+53,w,78,"#2266c3" if mine else "#eaf0f6",32)
            label(x+30,y+92,line,29,"white" if mine else fg)
    for i in range(4):
        frame=Image.new("RGB",(720,1230),"#202737" if dark else "#f4f7fa")
        frame.paste(canvas.crop((0,i*840,720,i*840+1020)),(0,120))
        d=ImageDraw.Draw(frame)
        label(34,29,"9:41",23,fg,True)
        box(634,18,50,22,fg,6)
        label(32,80,"‹   Activity log" if dark else "‹   Mina   /   Lake trip",35,fg,True)
        label(610,80,"•••",29,"#688acc",True)
        box(30,1155,660,58,bg,28)
        label(53,1183,"Overview            History            Profile" if dark else "+    Write a message…",26,"#7690b5")
        frame.save(f"shared/{'log' if dark else 'chat'}{i}.png")
canvas=Image.new("RGB",(2700,720),"white")
d=ImageDraw.Draw(canvas)
for i in range(15):
    x=i*180
    box(x,0,179,100,"#183c49")
    label(x+12,28,"Q4  /  "+f"{i+1:02}",19,"#8cdbcd",True,True)
    label(x+12,71,["Budget","Actual","Variance"][i%3],27,"white",True)
    for j in range(10):
        y=100+j*62
        box(x,y,179,62,"#e8f2f4" if j%2 else "#f8f9fa")
        v=rng.randint(-800 if i%3==2 else 500,9999)
        label(x+20,y+31,f"{v:,}.00",24,"#a6311e" if v<0 else "#21465a",False,True)
for i in range(3):
    frame=Image.new("RGB",(1230,720),"#143143")
    frame.paste(canvas.crop((840*i,0,840*i+1020,720)),(120,0))
    d=ImageDraw.Draw(frame)
    label(20,50,"Q4",38,"#ec9a68",True)
    for j,t in enumerate("Rent Travel Data Meals Gear Studio Events Print Media Total".split()):
        label(10,131+j*62,t,23,"white",True)
        label(1168,131+j*62,"•••",20,"#8cdbcd")
    frame.save(f"shared/wide{i}.png")
