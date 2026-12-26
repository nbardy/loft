"""Publication plate and crop audit. Every plotted value comes from the teacher tables."""
from functools import lru_cache
from pathlib import Path
import math
import numpy as np
from PIL import Image, ImageDraw, ImageFont

INK='#192c39'
SUB='#506573'
GRID='#d4dbda'
PAPER='#faf9f5'
REAL='#007868'
LOFT='#bd4927'
SOFT='#e7eeeb'
AMBER='#f8e7d7'
WHITE='#ffffff'
BLUE='#224867'
FONTS=Path('/System/Library/Fonts/Supplemental')


@lru_cache(None)
def font(size,style):
    families={'r':'Arial','b':'Arial Bold','s':'Georgia','m':'Courier New Bold'}
    return ImageFont.truetype(str(FONTS/(families[style]+'.ttf')),size)


class Page:
    def __init__(self,w,h):
        self.im=Image.new('RGB',(w,h),PAPER)
        self.d=ImageDraw.Draw(self.im)

    def label(self,x,y,s,sz=23,col=INK,style='r',align='l',maxw=None):
        face=font(sz,style)
        if maxw:
            while face.getlength(s)>maxw and sz>14:
                sz-=1
                face=font(sz,style)
        self.d.text((x,y),s,fill=col,font=face,anchor=align+'m')

    def line(self,x,y,a,b,c=GRID,w=2):
        self.d.line((x,y,a,b),c,w)

    def show(self,im,x,y,w,h,*,fill=False):
        scale=(max if fill else min)(w/im.width,h/im.height)
        frame=im.resize((round(im.width*scale),round(im.height*scale)),Image.Resampling.LANCZOS)
        if fill:
            left,top=(frame.width-w)//2,(frame.height-h)//2
            frame=frame.crop((left,top,left+w,top+h))
        self.im.paste(frame,(int(x+(w-frame.width)/2),int(y+(h-frame.height)/2)))

    def export(self,path):
        self.im.save(path,quality=95,method=6)


def spectral(p,x,y,width,group,zone,title,notes,target,audit,crops):
    p.label(x,y,title,30,style='b')
    p.label(x,y+36,notes,21,SUB)
    pair=crops[group][zone]
    for i,(s,c) in enumerate((('photo',REAL),('loft',LOFT))):
        a=x+i*(width//2+6)
        p.show(pair[s],a,y+64,width//2-6,94,fill=True)
        p.line(a,y+158,a+width//2-6,y+158,c,5)
    top,bottom=y+202,y+465
    left,right=x+53,x+width-10
    f=audit['radial_edges_cyc_mm']
    vals=audit['radial_density'][group][zone]
    X=lambda v:left+(right-left)*math.log(v/f[0])/math.log(f[-1]/f[0])
    y0,y1=-80,10
    Y=lambda v:bottom-(bottom-top)*(v-y0)/(y1-y0)
    p.d.rectangle((left,top,right,bottom),WHITE)
    for v in range(y0,y1+1,20):
        p.line(left,Y(v),right,Y(v))
        p.label(left-10,Y(v),str(v),18,SUB,'r','r')
    for a,b,name in [(25,10,'Macro'),(10,2,'Meso'),(2,.5,'Crease'),(.5,.15,'Pore')]:
        p.label(X(1/math.sqrt(a*b)),top-21,name,19,SUB,'b','m')
    bounds=[25,10,2,.5,.15]
    for wave in bounds:
        u=X(1/wave)
        p.line(u,top,u,bottom)
        p.label(u,bottom+22,f'{wave:g}',18,SUB,'r','m')
    r=target['spectra'][group][zone]
    min_wave=min(entry['mm'][0] for entry in r.values() if 'mm' in entry)
    if min_wave>.151:
        l=X(1/min_wave)
        p.d.rectangle((l,top,right,bottom),'#ecece9')
        if right-l>90:
            p.label((l+right)/2,top+121,'No shared',18,SUB,'r','m')
            p.label((l+right)/2,top+144,'samples',18,SUB,'r','m')
    for seq,col in zip(vals,(REAL,LOFT)):
        points=[(min(X(1/min_wave),X(math.sqrt(a*b))),Y(10*math.log10(v)))
                for a,b,v in zip(f[:-1],f[1:],seq) if v is not None]
        p.d.line(points,col,5,joint='curve')
        for u,v in points:
            p.d.ellipse((u-3,v-3,u+3,v+3),col)
    p.label((left+right)/2,bottom+53,'Projected wavelength  (mm)',20,SUB,'r','m')


def histogram(p,x,y,w,tone,o):
    left=x+54
    right=x+w-14
    top,bottom=y+81,y+297
    edges=o['hist_edges']
    pair=o['pairs'][tone+'_studio']
    a,b=pair['photo'],pair['loft']
    p.label(x,y,tone.title()+' skin',29,style='b')
    p.label(x,y+36,'p99 excess  /  skew of rectified excess',20,SUB)
    X=lambda v:left+(right-left)*(v+.5)
    Y=lambda v:bottom-(bottom-top)*np.clip((np.log10(max(v,.0001))+4)/4,0,1)
    p.d.rectangle((left,top,right,bottom),WHITE)
    for v,lbl in [(1,'100'),(.1,'10'),(.01,'1'),(.001,'0.1'),(.0001,'0.01')]:
        p.line(left,Y(v),right,Y(v))
        p.label(left-10,Y(v),lbl,18,SUB,'r','r')
    for v in [-.5,-.25,0,.25,.5]:
        p.line(X(v),top,X(v),bottom,SUB if not v else GRID,1)
        p.label(X(v),bottom+23,f'{v:.0%}',18,SUB,'r','m')
    for i,(s,c,lbl) in enumerate(((a,REAL,'Photo'),(b,LOFT,'Loft'))):
        pts=[]
        for lo,hi,mass in zip(edges,edges[1:],s['mass']):
            pts.extend([(X(lo),Y(mass)),(X(hi),Y(mass))])
        p.d.line(pts,c,4)
        p.label(x+i*w//2,bottom+65,
                f"{lbl}   {s['S_over_D_p99']:.1%}  /  {s['positive_skew']:.2f}",22,c,'b')
    p.label((left+right)/2,bottom+106,'Local luminance excess   (Y / blurred Y − 1)',20,SUB,'r','m')


def gaps(p,x,y,w,t):
    p.label(x,y,'Power gap   /   dB',29,style='b')
    p.label(x,y+36,'Positive means Loft has less power.',21,SUB)
    cols=[x+w-381,x+w-229,x+w-77]
    for u,label in zip(cols,['Macro','Meso','Crease']):
        p.label(u,y+82,label,19,SUB,'b','m')
    for i,(key,lbl) in enumerate([('forehead','Forehead'),('cheek','Cheek'),('under_eye','Under-eye'),('tip','Nose tip'),('jaw','Jaw')]):
        a=y+118+i*45
        p.label(x,a,lbl,21,style='b')
        for u,band in zip(cols,['macro','meso','crease']):
            for j,tone in enumerate(('fair','dark')):
                item=t['spectra'][tone+'_studio'][key][band]
                v=item.get('gap_db')
                c=u+(j-.5)*73
                if v is not None:
                    p.d.rectangle((c-35,a-18,c+35,a+18),AMBER if v>0 else SOFT)
                p.label(c,a,'–' if v is None else f'{v:+.2f}',19,INK,'b','m')
    p.label(x,y+351,'Left fair  /  right dark     ·     –  unresolved',20,SUB)
    p.label(x,y+390,'Partial bands use shared modes only.',20,SUB)


def intervals(p,x,y,w,title,pair,limit,k):
    p.label(x,y,title,26,style='b')
    left,right=x+131,x+w-45
    X=lambda v:left+(right-left)*v/limit
    for a in np.arange(5):
        u=X(limit*a/4)
        p.line(u,y+40,u,y+264)
        p.label(u,y+286,f'{100*limit*a/4:g}',18,SUB,'r','m')
    for i,(z,label) in enumerate([('forehead','Forehead'),('cheek','Cheek'),('under_eye','Under-eye'),
                                   ('upper_lip','Upper lip'),('lower_lip','Lower lip')]):
        a=y+60+i*45
        p.label(x,a,label,20,INK)
        for j,(s,c) in enumerate((('photo',REAL),('loft',LOFT))):
            low,mid,hi=pair[s]['zones'][z]['mh_p10_50_90'][:,k]
            v=a+(j-.5)*14
            p.line(X(low),v,X(hi),v,c,4)
            p.d.ellipse((X(mid)-5,v-5,X(mid)+5,v+5),fill=c)


def proof(out,t,audit,crops):
    p=Page(2100,1880)
    p.d.rectangle((0,0,2100,154),INK)
    p.label(65,39,'LOFT    /    R4     +     OFFLINE MATERIAL STUDY                                         03     BIOSKIN',21,'#a9d7c8','b')
    p.label(62,100,'Where procedural skin loses contrast',57,WHITE,'s')
    for i,(lbl,c) in enumerate([('Photograph','#64dcc3'),('Loft','#ffa581')]):
        u=1555+i*286
        p.line(u,96,u+55,96,c,6)
        p.label(u+74,97,lbl,26,c,'b')
    p.label(64,198,'01    Radial power density',32,style='b')
    p.label(2036,199,'dB relative to 1 mm² of fractional Y density    /    logarithmic wavelength',23,SUB,'r','r')
    spectral(p,65,255,615,'fair_studio','forehead','Fair forehead','54 × 30 mm     /     studio',t,audit,crops)
    spectral(p,742,255,615,'dark_studio','forehead','Dark forehead','54 × 30 mm     /     studio',t,audit,crops)
    spectral(p,1419,255,615,'mono_fair_2k','upper_cheek','Freckled cheek','20 × 20 mm     /     monochrome vs fair 2K close-up',t,audit,crops)
    p.line(65,805,2035,805)
    p.label(65,849,'02    Highlight histograms',32,style='b')
    p.label(2035,849,'Equal zone mass (%)    /    log scale    /    five zones at 2.5 px per mm    /    outer bins include tails',22,SUB,'r','r')
    for i,tone in enumerate(['fair','dark']):
        histogram(p,65+i*677,910,615,tone,t['highlights'])
    gaps(p,1419,910,615,t)
    p.line(65,1347,2035,1347)
    p.label(65,1394,'03    BioSkin estimates',32,style='b')
    p.label(2035,1394,'Conditional model units × 100    /    pixel p10, median, p90    /    forehead anchored    /    no physiological inference',22,SUB,'r','r')
    for j,tone in enumerate(('fair','dark')):
        pair=t['bioskin']['pairs'][tone+'_studio']
        for k,label in enumerate(('melanin','hemoglobin')):
            mx=max(r['mh_p10_50_90'][2,k] for s in ('photo','loft') for r in pair[s]['zones'].values())
            lim=math.ceil(mx/.02)*.02
            intervals(p,65+(j*2+k)*500,1456,476,tone.title()+'   /   '+label,pair,lim,k)
    p.d.rectangle((0,1785,2100,1880),INK)
    p.label(65,1832,'Projected scales are estimates. Grayscale hair crossings, focus, lighting, tone curves and compression contribute to the measured gaps.',24,WHITE)
    p.export(out/'teacher_spectral_diagnosis.webp')


def crop_plate(out,crops,overlays):
    p=Page(2100,2500)
    p.label(55,57,'Anatomical window audit',47,style='s')
    p.label(2040,58,'Raw display color    /    equal extents per pair    /    fit to cell',24,SUB,'r','r')
    for j,(g,title) in enumerate([('fair_studio','Fair  /  studio'),('dark_studio','Dark  /  studio'),
                                   ('fair_cu','Fair  /  close-up'),('dark_cu','Dark  /  close-up')]):
        x=237+458*j
        p.label(x+211,133,title,26,INK,'b','m')
        for i,(side,c) in enumerate([('photo',REAL),('loft',LOFT)]):
            p.label(x+i*214+100,172,side.title(),22,c,'b','m')
        for i,z in enumerate(crops['fair_studio']):
            y=200+i*133
            if j==0:
                p.line(55,y,2042,y)
                p.label(55,y+67,z.replace('_',' ').capitalize(),22,style='b')
            if z in crops[g]:
                for k,s in enumerate(('photo','loft')):
                    p.show(crops[g][z][s],x+k*214,y+6,201,120)
            else:
                p.label(x+210,y+66,'outside selected view',20,SUB,'r','m')
    p.line(55,1410,2042,1410)
    p.label(55,1462,'Dark spot candidates',30,style='b')
    p.label(1065,1462,'Beard and hide controls',30,style='b')
    for k,side in enumerate(('photo','loft')):
        x=58+480*k
        im,xy,ppm,b=overlays[side]
        p.show(im,x,1520,440,440)
        a=440/im.width
        p.d.rectangle((x+b*a,1520+b*a,x+440-b*a,1960-b*a),outline='#ffffff',width=2)
        for u,v,d in xy:
            cx=x+(u+.5)*a
            cy=1520+(v+.5)*a
            radius=d*.5*ppm*a
            p.d.ellipse((cx-radius,cy-radius,cx+radius,cy+radius),outline='#ffd34b',width=3)
        p.label(x,2000,('Mono photo' if k==0 else 'Fair close-up')+f'   /   {len(xy)} candidates',23,style='b')
    for i,(g,z,name) in enumerate([('beard_fair','jaw','Beard  /  fair studio'),('beard_dark','jaw','Beard  /  dark studio'),
                                   ('weta_orc','forehead','Weta  /  Orc brow'),('weta_orc','cheek','Weta  /  Orc cheek')]):
        x,y=1065+(i%2)*500,1515+(i//2)*254
        pair=crops[g][z]
        for k,im in enumerate(pair.values()):
            p.show(im,x+220*k,y,205,188)
        p.label(x,y+214,name,22,style='b')
    for i,z in enumerate(('neck','arm')):
        p.show(crops['weta_hide'][z]['photo'],1065+500*i,2038,205,146)
        p.label(1290+500*i,2110,'Weta '+z,22,style='b')
    p.label(57,2070,'White frame   /   sampling window after border exclusion',22,SUB)
    p.label(57,2112,'Yellow circles   /   estimated half-maximum diameters',22,SUB)
    p.label(57,2154,'Use the original files and audit coordinates for numerical work.',22,SUB)
    p.line(55,2210,2042,2210)
    for i,(name,group,z) in enumerate([('Inner cheek   /   1K','mono_fair_cu','inner_cheek'),
                                       ('Inner cheek   /   2K','mono_fair_2k','inner_cheek'),
                                       ('Beard cheek   /   fair','beard_fair','cheek'),
                                       ('Beard cheek   /   dark','beard_dark','cheek')]):
        x=55+500*i
        p.label(x,2252,name,23,style='b')
        for k,im in enumerate(crops[group][z].values()):
            p.show(im,x+220*k,2286,205,180)
    p.export(out/'crop_audit.webp')

