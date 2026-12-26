"""Synthesize four original voiced cues, each with a breath and two formant envelopes."""
from math import sin, pi, exp
from pathlib import Path
import wave, struct, random
random.seed(29)
for project in range(3):
    samples = [0]*64000
    for turn,(start,length,hz) in enumerate([(80,700,172),(1020,920,123),(2140,660,209),(3060,620,174)]):
        phase=0
        for i in range(length*16):
            t=i/16000
            u=i/(length*16)
            f=hz+project*9+14*sin(4*u+project)-6*u+2*sin(t*31)
            phase+=2*pi*f/16000
            vowel=480+190*sin(7*u+turn)
            shape=sin(pi*u)**0.65*(.54+.34*sin(16*u+project)+.12*sin(33*u))
            x=0
            for harmonic in range(1,20):
                a=harmonic*f
                weight=(1/harmonic + .51*exp(-((a-vowel)/140)**2)+.12*exp(-((a-1480)/290)**2))
                x+=weight*sin(harmonic*phase)
            samples[start*16+i]=round(5500*shape*(x+.03*random.uniform(-1,1)))
    with wave.open(f'ios/TurnIndex/sample{project}.wav','wb') as out:
        out.setparams((1,2,16000,0,'NONE','NONE'))
        out.writeframes(struct.pack('<64000h',*samples))
    p=Path(f'ios/TurnIndex/sample{project}.wav')
    (Path('android/app/src/main/assets')/p.name).write_bytes(p.read_bytes())
