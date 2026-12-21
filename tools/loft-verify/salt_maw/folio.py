# /// script
# requires-python = ">=3.11"
# dependencies = ["reportlab>=4.3,<5", "pypdf>=5", "pillow>=11"]
# ///
"""The cut, the living surface, and two paths back to the sand.

Only the contact proofs use the small cinematography studies. The print
edition needs the full camera records, even for a full-bleed impression.
Run from the checkout with OUT pointed at the finished trail.
"""
import json
import os
import sys
from functools import lru_cache
from pathlib import Path

from reportlab import rl_config
from reportlab.lib.colors import HexColor
from reportlab.lib.utils import ImageReader
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen.canvas import Canvas
from pypdf import PdfReader

proof = '--proof' in sys.argv
root = Path(os.environ.get('OUT', 'out/sandworm_atlas')).resolve()
temp = root / 'tmp/pdfs'
temp.mkdir(parents=True, exist_ok=True)
dest = temp / ('first-impressions.pdf' if proof else 'Salt-Maw.pdf')
rl_config.useA85 = 0
W, H, M = 1080, 720, 46
PW = W - M * 2
BONE, PAPER, BLACK = '#f0dbba', '#eae7d5', '#211916'
BLUE, RUST, OX, COPPER = '#1c3840', '#963d24', '#441e17', '#ee9862'
MUTED, ASH, RULE = '#c3ab91', '#586765', '#998a76'
GOLD = '#e9b65c'
for label, path, index in [
    ('Book', 'Supplemental/Baskerville.ttc', 0),
    ('Italic', 'Supplemental/Baskerville.ttc', 2),
    ('Caption', 'Avenir Next.ttc', 5),
    ('Head', 'Avenir Next.ttc', 2),
    ('Mono', 'Menlo.ttc', 0),
]:
    pdfmetrics.registerFont(TTFont(label, str(Path('/System/Library/Fonts') / path), subfontIndex=index))
canvas = Canvas(str(dest), pagesize=(W, H), pageCompression=1, invariant=1)
canvas.setAuthor('Loft')
canvas.setTitle('Salt Maw / The three tongues')
canvas.setSubject('Form, light, material and movement studies of a sandworm')
pages = []
errors = []


@lru_cache(None)
def read(file):
    return json.loads((root / file).read_text())


def rect(x, y, w, h, ink):
    canvas.setFillColor(HexColor(ink))
    canvas.rect(x, H - y - h, w, h, stroke=0, fill=1)


def rule(x, y, x2, y2, ink, width=.62):
    canvas.setStrokeColor(HexColor(ink))
    canvas.setLineWidth(width)
    canvas.line(x, H-y, x2, H-y2)


def dot(x, y, r, ink):
    canvas.setFillColor(HexColor(ink))
    canvas.circle(x, H-y, r, stroke=0, fill=1)


def length(text, size, face, tracking=0):
    return pdfmetrics.stringWidth(text, face, size) + tracking * (len(text)-1)


def line(text, x, y, size=16, face='Book', ink=BLACK, tracking=0, align='left', limit=None):
    n = length(text, size, face, tracking)
    if align == 'right':
        x -= n
    if align == 'center':
        x -= n / 2
    if x < 0 or x+n > W+.5 or y < 0 or y > H or (limit and n > limit+.5):
        errors.append([len(pages), text, round(x, 1), round(y, 1), round(n, 1), limit])
    t = canvas.beginText(x, H-y)
    t.setFont(face, size)
    t.setFillColor(HexColor(ink))
    t.setCharSpace(tracking)
    t.textOut(text)
    canvas.drawText(t)
    return n


def small(text, x, y, ink=RUST, align='left', limit=None):
    return line(text.upper(), x, y, 10.6, 'Head', ink, 1.49, align, limit)


def copy(lines, x, y, width, ink=BLACK, size=18.2, leading=23, face='Book'):
    pages[-1]['copy'].append(' '.join(lines))
    for i, phrase in enumerate(lines):
        line(phrase, x, y + i*leading, size, face, ink, limit=width)


def page(title, ink, note, href):
    if pages:
        canvas.showPage()
    i = len(pages)+1
    pages.append(dict(number=i, title=title, note=note, href=href, images=[],copy=[]))
    key = 'leaf'+str(i)
    canvas.bookmarkPage(key)
    canvas.addOutlineEntry('%02d   %s' % (i, title), key, level=0)
    rect(0, 0, W, H, ink)


def header(topic, note, ink=RUST):
    small('Salt Maw     /     '+topic, M, 35, ink)
    small(note, W-M, 35, ink, 'right')
    rule(M, 49, W-M, 49, ink)


def footer(note, ink=ASH):
    pages[-1]['footer']=note
    rule(M, 666, W-M, 666, ink, .45)
    line(note, M, 690, 12, 'Caption', ink, limit=900)
    line('%02d' % len(pages), W-M, 690, 12, 'Mono', ink, align='right')


def exposure(study, n):
    return study+'/'+read(study+'/manifest.json')[n]['args']['out']


def film(study, n):
    if proof:
        src = read(study+'.json')[n]
        return exposure(src['sourceSet'], src['sourceFrame']-1)
    assert (root / study / 'agreement.json').is_file()
    return exposure(study, n)


def enlargement(study, n, destination):
    if proof:
        return exposure(study,n)
    source=read(destination+'.json')[0]
    assert source['sourceSet']==study and source['sourceFrame']==n+1
    return exposure(destination,0)


def printfile(name):
    return exposure(name+'-print', 0)


def image(file, x, y, w, h, fx=.5, fy=.5, href=None):
    # Crop the page window, retaining the full camera image as a PDF
    # object. Source pixels are never retouched in the book.
    path = root / file
    source = ImageReader(str(path))
    width, height = source.getSize()
    k = max(w/width, h/height)
    sw, sh = width*k, height*k
    dx, dy = x - (sw-w)*fx, y - (sh-h)*fy
    canvas.saveState()
    clip = canvas.beginPath()
    clip.rect(x, H-y-h, w, h)
    canvas.clipPath(clip, stroke=0, fill=0)
    canvas.drawImage(source, dx, H-dy-sh, sw, sh)
    canvas.restoreState()
    pages[-1]['images'].append(dict(src=file, href=href or file, rect=[x,y,w,h], ppi=round(72/k)))
    return dx, dy, k


def chart(x, y, w, h, data, scale, ticks, lo, hi, step, ink, hair, seconds):
    # All horizontal scales use the recorded frame clock. Each time series
    # is cumulative at the end of a tick or instantaneous at a frame.
    def Y(t):
        return y+h*(hi-t)/(hi-lo)
    def X(t):
        return x+w*t/seconds
    for value in ticks:
        rule(x, Y(value), x+w, Y(value), hair, .58 if value else .92)
        line(str(value), x-12, Y(value)+4, 10, 'Mono', ink, align='right')
    for t in [*range(0, seconds, step),seconds]:
        rule(X(t), y+h+2, X(t), y+h+6, ink, .65)
        line(str(t), X(t), y+h+22, 10, 'Mono', ink, align='center')
    canvas.setLineJoin(1)
    for values, colour, offset in data:
        path=canvas.beginPath()
        # Raw paths use PDF's upward axis. The axes, markers and text
        # helpers already take their distances from the top margin.
        path.moveTo(x, H-Y(values[0]))
        for i, value in enumerate(values):
            if (i+offset)/scale <= seconds:
                assert lo-1e-6<=value<=hi+1e-6
                path.lineTo(X((i+offset)/scale),H-Y(value))
        canvas.setStrokeColor(HexColor(colour))
        canvas.setLineWidth(2.5)
        canvas.drawPath(path)
    return X, Y


def legend(labels,x,y,ink=BLUE):
    for name,colour in labels:
        rule(x, y-4, x+23, y-4, colour, 2.6)
        x+=32+line(name,x+32,y,11.6,'Caption',ink)+22


# I. The long hold before anything opens.
page('Salt Maw', BLACK, 'The hook seen from below as the head begins its descent.', 'overhang.webp')
image(printfile('overhang'), 0, 0, W, H, href='overhang.webp')
small('Loft     /     Creature studies', M, 49, BLACK)
line('Salt', M-4, 172, 125, 'Book', BLACK, -2)
line('Maw', M-5, 265, 121, 'Italic', BLACK, -3)
rule(M, 304, M+125, 304, BLACK, .8)
line('The three tongues', M, 336, 23.5, 'Book', BLACK)
small('A sandworm in motion', M, H-40, PAPER)
line('01', W-M, H-40, 12, 'Mono', PAPER, align='right')

# II. Deliberately reserve the brightest value for the horizon.
page('Light inside the fold', BLACK, 'A thin change in colour carries the eye along the far edge.', 'grades/paint.html')
header('The first light','Five pigments',COPPER)
image(printfile('sundial'), 446, 72, 588, 568, fy=.22, href='sundial.webp')
line('Light inside', M-1, 145, 66, 'Book', BONE,-1.6)
line('the fold', M-1, 211, 71, 'Italic', BONE,-1.8)
copy(['Follow the belly into the throat.', 'Keep that stretch dark enough for', 'one small patch of reflected red to', 'feel almost hot to the touch.'], M, 265, 350, BONE, 21, 26)
small('The colour of the air', M, 415, COPPER)
palette=[('Burnt clay','BC542B'),('Saffron','D7954D'),('Bone','DAC99B'),('Iron','75341B'),('Umber','372616')]
pages[-1]['palette']=palette
for i,(label,hexcode) in enumerate(palette):
    y=437+40*i
    rect(M,y,126,32,'#'+hexcode)
    line(label,192,y+22,17.3,'Book',BONE)
    line('#'+hexcode,392,y+21,12,'Mono',MUTED,align='right')
footer('Pigments sampled from the first lighting reference. The image at right is the Loft print Sundial.', MUTED)

# III. Six clay heads viewed on the same three axes.
page('Six ways to open', PAPER, 'The first clay models, shown at common angles.', 'trail.html#set=clay&frame=2')
header('Form','Plate 01     /     Clay')
line('Six ways to open', M-2, 113, 56, 'Book', BLACK,-1.5)
copy(['The cup keeps the opening clear. The keel lifts one side.', 'Carry the deep shadow from one and the high tip from the other.'],518,88,516,BLUE,16.2,21)
names=['Saddle','Wedge','Cup','Bell','Keel','Scallop']
d=157
for col,name in enumerate(names):
    x=M+(PW-d)/5*col
    small(name,x,154,BLUE)
    for row,angle in enumerate([0,1,2]):
        index=4*col+angle
        image(exposure('clay',index),x,166+row*162,d,d,href='trail.html#set=clay&frame='+str(index+1))
footer('Each column shows the mouth head on, at three quarters and from the far shoulder.')

# IV. The ruler belongs to the plane. Extract the span from the verified
# runs so the marks in ink and the marks in the browser agree exactly.
def section_span():
    import base64,struct
    script=(root/'anatomy/sections.js').read_text()
    mark=json.loads(script.removeprefix('window.knife=').removesuffix(';\n'))['series'][24]
    rows={}
    for j,a,b in struct.iter_unpack('<HHH',base64.b64decode(mark['runs'])):
        if j&32768:
            continue
        rows.setdefault(j,[a])[1:]=[b-1]
    y,(a,b)=max(rows.items(),key=lambda r:r[1][1]-r[1][0])
    return mark,(a+.5,b+.5,y+.5)

page('A cut through three lobes', PAPER, 'Section 25. The hatching in red is tissue in a single plane.', 'anatomy.html#cut=25')
header('Anatomy','Plates 535 and 536     /     Section 25')
cut,(aa,bb,yy)=section_span()
dx,dy,k=image(exposure('forecut',24),M,64,563,588,href='anatomy.html#cut=25')
x1,x2,y=dx+aa*k,dx+bb*k,dy+yy*k
for colour,width in [(BLACK,2.4),(PAPER,1.05)]:
    rule(x1,y,x2,y,colour,width)
    for x in [x1,x2]:
        rule(x,y-8,x,y+8,colour,width)
measure='%.2f m' % ((bb-aa)*cut['pitch'])
rect((x1+x2)/2-40,y-11,80,22,BLUE)
line(measure,(x1+x2)/2,y+4,12,'Mono',PAPER,align='center')
line('Under the lip',650,131,58,'Book',BLUE,-1.6,limit=389)
copy(['Cut through the near hook. The tip of the', 'long tongue appears on the left. A third,', 'shorter lobe closes the opening on the right.'],652,181,379,BLUE,18.6,24)
image('anatomy/profile.webp',656,264,344,266,href='anatomy.html#cut=25')
x=656+(17-cut['z'])*344/44
rule(x,263,x,530,RUST,1.5)
dot(x,264,3.1,RUST)
small('Side elevation',652,556,RUST)
copy(['The widest cut across the hook spans '+measure+'.', 'The three pieces of solid tissue together', 'occupy %.2f m² in this plane.'%cut['area']],652,588,382,BLUE,17.3,22)
footer('The red line in the side view marks the cut, 3.73 metres closer to the eye than the focal plane.')

# V. An anatomy that holds up to a close reading.
page('A shallow comb', OX, 'The broad ends of three staggered rows stay close to the gum.', 'trail.html#set=suture&frame=2')
header('The lining','Plates 214, 221 and 522',COPPER)
line('A shallow comb',M-2,124,60,'Book',BONE,-1.35)
copy(['Three ranks of 48 plates. The wide roots sit in the fold.', 'Only the low, polished ends come through the skin.'],559,95,471,BONE,17.4,22)
image(enlargement('suture',1,'reliefink'),M,153,486,335,href='trail.html#set=suture&frame=2')
image(enlargement('cusps',12,'gumlight'),546,153,488,335,href='trail.html#set=cusps&frame=13')
small('I    /    Staggered rows',M,514,COPPER)
small('II    /    Wear at the free edge',546,514,COPPER)
image(exposure('renewlight',11),M,543,180,102,href='trail.html#set=renewlight&frame=12')
copy(['The gap between two teeth is where the next row appears. In the warm', 'light of the throat, separate tips resolve into a single broken line. They', 'almost disappear from the distant portrait.'],260,569,768,BONE,20,26)
footer('Read the stagger in the drawing, then look for it again in the lit tissue.',MUTED)

# VI. Surface response. The five top photographs come from one lamp series.
page('A light moving over skin', BLACK, 'A narrow reflection follows the small crossing folds.', 'trail.html#set=finelines&frame=14')
header('Continuum     /     Tissue','Plate 392     /     One moving lamp',COPPER)
line('A light moving over skin',M-2,121,59,'Book',BONE,-1.5)
for i in range(5):
    x=M+i*199
    image(exposure('finelines',10+i),x,153,192,133,href='trail.html#set=finelines&frame='+str(11+i))
    small(['Broad','Left','Right','Upright','Across'][i],x,310,COPPER)
image(enlargement('finelines',18,'satiny'),M,339,438,305,href='trail.html#set=finelines&frame=19')
image(exposure('finelines',23),492,339,240,208,href='trail.html#set=finelines&frame=24')
image(exposure('finelines',28),740,339,294,208,href='trail.html#set=finelines&frame=29')
copy(['At the scale of a lip, the reflection breaks over folds.', 'Move closer and the same light catches a fine web of fibres.'],494,590,540,BONE,17.3,23)
footer('At the top each picture covers 2.46 m vertically. The lower views close in from 1.13 m to 357 mm and then 45 mm.',MUTED)

# VII. Grade comparison at one exposure.
page('Six prints from one light', PAPER, 'The same early camera under six colour transforms.', 'grades/paint.html')
header('Colour','Plate 06     /     The first six looks')
line('Six prints from one light',M-2,118,58,'Book',BLUE,-1.5)
for j,label in enumerate(['Kiln','Saffron','Salt','Carmine','Night','Silver']):
    key=3*j+1
    x=M+j*166
    image(exposure('prints',key),x,152,158,166,href='trail.html#set=prints&frame='+str(key+1))
    small(label,x,340,BLUE)
image(printfile('indigo'),M,374,337,273,fy=.16,href='indigo.webp')
line('Where does the red go?',420,429,38,'Italic',BLUE,-.6)
copy(['Hold the light and the camera. In Kiln the sky keeps its warm', 'weight. In Night the cool shadow spreads into the middle of the', 'back. Silver gives a quick check on the separation of the tips.'],421,475,611,BLUE,19.3,25)
copy(['At left, a later print in indigo. Look for the little patch of pink', 'inside the longest fold.'],421,586,605,BLUE,18.2,24)
footer('The first six transforms each sample a cube of 33 by 33 by 33 colours. Exposure compensation is zero throughout the row.')

# VIII. The sail is a unit of scale. The two charts use real transport
# receipts of the full 13-second performance, in cubic metres.
draw=read('motion/draught.json')
dive=read('motion/descent.json')
load=draw['mass']
page('First sign in the sand', PAPER, 'The first half of the throw takes place before the high turn.', 'cutting.html#shot=2')
header('Release','Over the ridge     /     Shots 01 and 02')
line('First sign in the sand',M-1,118,56,'Book',BLUE,-1.3)
image(film('bookfront',0),M,147,489,275,href='cutting.html#shot=1')
image(film('bookfront',1),545,147,489,275,href='cutting.html#shot=2')
small('Loose volume    /    m³',M,465,RUST)
returning=[a+b for a,b in zip(load['coarse'],load['fine'])]
chart(92,501,463,107,[(load['launch'],RUST,0),(returning,BLUE,0)],24,[0,680,1360],0,1360,2,BLUE,'#bbb39e',13)
legend([('Displaced',RUST),('Settled',BLUE)],275,465)
copy(['The crest lifts behind the sail. A dark ridge', 'runs ahead of the opening. Watch the heavy', 'edge of that ridge continue into the air after', 'the head has come clear.'],611,481,421,BLUE,18.8,24)
copy(['The rise moves 1,360 m³ of sand in the model.', 'The graph follows it back to the surface.'],611,601,419,BLUE,17.6,22)
footer('The left frame is at 1.34 s and the right at 1.95 s. The horizontal axis is time in seconds from the start of the feeding take.')

# IX. A full gate for the breach.
page('Above the first bank', BLACK, 'At 3.32 seconds the head is in clear air. The foot of the curve is still shedding sand.', 'cutting.html#shot=4')
image(film('bookfront',2),0,0,W,607.5,href='cutting.html#shot=4')
small('The breach     /     3.32 s',M,650,COPPER)
line('For a moment the tongue clears the spray.',M,690,26,'Book',BONE)
line('09',W-M,690,12,'Mono',BONE,align='right')

# X. A moving camera can discover the teeth without bringing the
# brightest highlight in the picture into the mouth.
page('The light on the return', BLACK, 'A close approach from the furrows to the roots of the teeth.', 'cutting.html#shot=6')
header('The high turn','Over the ridge     /     Shots 05 to 07',COPPER)
image(film('bookfront',3),M,74,596,563,fx=.485,href='cutting.html#shot=5')
image(film('bookfront',4),655,74,379,213,href='cutting.html#shot=6')
image(film('bookfront',5),655,299,379,213,href='cutting.html#shot=7')
line('The light on the return',655,557,34,'Book',BONE,-.4,limit=379)
copy(['Stay with the red as the jaw tips forward.', 'At the foot of that long slope the shallow', 'comb comes into view.'],656,590,378,BONE,17.5,22)
footer('One continuous surface turns over the lip. A mark on the pad stays with the tissue as it moves.',MUTED)

# XI. A ledger that can be read alongside the two images.
page('Feeding at the bank', PAPER, 'The same load passes three different points in the animal.', 'motion/movement.html#take=draught&frame=214')
header('Intake','Over the ridge     /     Shots 09 and 10')
line('Feeding at the bank',M-2,117,57,'Book',BLUE,-1.2)
image(film('bookfall',0),M,145,488,275,href='cutting.html#shot=9')
image(film('bookfall',1),546,145,488,275,href='cutting.html#shot=10')
small('Cumulative volume    /    m³',M,459,RUST)
legend([('Bank',RUST),('Lip','#a67b26'),('Throat',BLUE)],318,459)
chart(91,495,468,110,[(load['debit'],RUST,0),(load['inlet'],'#a67b26',0),(load['gut'],BLUE,0)],24,[0,390,780],0,780,2,BLUE,'#bbb39e',13)
copy(['A thread of sand disappears behind the near', 'edge. From inside the jaw it widens into a', 'sheet that runs along the living wall.'],610,479,420,BLUE,18.8,24)
copy(['Half the load has left the bank by 8.38 s.', 'It reaches the lip at 9.25 s and passes the', 'throat at 10.08 s.'],610,575,420,BLUE,18.8,24)
footer('All three curves reach 780 m³ in the simulation. Time in seconds follows the feeding take, before editing.')

# XII. Measure the actual highest point against the moving bed.
page('What the dune hides', '#22272e', 'The blue length remains under the sand while the shoulder turns.', 'motion/movement.html#take=descent&frame=158&plot=2')
header('The dive','Plate 377     /     Under two banks','#e9b688')
line('What the dune hides',M-1,117,56,'Book',PAPER,-1.1)
for r,j in enumerate([1,4,6,8,10,12,13,14,15,17]):
    x=M+(r%5)*199
    y=141+(r//5)*174
    image(exposure('tunnelling',j),x,y,192,146,fy=.23,href='trail.html#set=tunnelling&frame='+str(j+1))
    line('%.2f s'%read('tunnelling/manifest.json')[j]['args']['t'],x+7,y+16,10.5,'Mono',PAPER)
heights=[x[1] for x in dive['readings']]
peak=max(heights)
X,Y=chart(83,510,498,99,[(heights,'#edb17d',0)],24,[-15,0,30,60],-15,60,2,PAPER,'#57616a',13)
dot(X(heights.index(peak)/24),Y(peak),3.6,PAPER)
copy(['The high point reaches %.1f m above its'%peak, 'local bed. The head goes under on the far', 'side while much of the body is still coming', 'through the first opening.'],618,528,413,PAPER,18.2,23.5)
footer('Blue is below the moving surface. The graph records the highest point in metres at each frame of the dive. Time runs in seconds.','#e0c6a9')

# XIII. Full frame and a quiet rule.
page('A disc of light', BLACK, 'The fine spray crosses the sun as the heavy grains fall back.', 'cutting.html#shot=13')
image(film('bookfall',2),0,0,W,607.5,href='cutting.html#shot=13')
small('The second rise     /     3.89 s',M,650,COPPER)
line('The last of the sand hangs below the shoulder.',M,690,26,'Book',BONE)
line('13',W-M,690,12,'Mono',BONE,align='right')

# XIV. See the opening, then lose it to the crest.
page('The second opening', BLACK, 'At the far bank the remaining space under the arch belongs to the moving sail.', 'cutting.html#shot=17')
header('The far bank','Over the ridge     /     Shots 16 to 18',COPPER)
line('The second opening',M-1,117,56,'Book',BONE,-1.4)
image(film('bookfall',4),M,144,669,459,fx=.4,href='cutting.html#shot=17')
image(film('bookfall',3),729,144,305,172,href='cutting.html#shot=16')
image(film('bookfall',5),729,327,305,172,href='cutting.html#shot=18')
copy(['The first bank is still open when', 'the jaw meets the second. Watch', 'the sail climb out of the hollow.'],729,535,305,BONE,17.5,22)
small('An arch of light    /    8.53 s',M,631,COPPER)
footer('The second disturbance lifts another 680 m³ of sand in the diving take. The last moving rings disappear through it.',MUTED)

# XV. Reserve a whole leaf for the chosen portrait and a short account
# of the two changes that survive the print.
page('The quiet portrait',BLACK,'Light returns along one low edge of the back. The shadow beneath the mouth stays whole.','trail.html#set=topcoat&frame=18')
header('Portrait','Plate 530     /     Frame 18',COPPER)
image(enlargement('topcoat',17,'umberbank'),414,66,620,582,fy=.28,href='trail.html#set=topcoat&frame=18')
line('The quiet',M-2,166,65,'Book',BONE,-1.4)
line('portrait',M-2,233,72,'Italic',BONE,-1.3)
copy(['A little light comes up off the bank', 'and finds the lower left edge of the', 'back. Stop it there.'],M,333,349,BONE,20.5,26.5)
copy(['The shadow under the hook stays', 'connected to the mouth. The small', 'patch of red has the rest of the air', 'to itself.'],M,451,348,BONE,20.5,26.5)
small('3.924 s     /     Low on the bank',M,619,COPPER,limit=353)
footer('Compare the same view before the lower light in plate 471, frame 4.',MUTED)

# XVI. A small index with named, internal destinations.
page('Register',PAPER,'Return to the original cameras, colour trials, motion and anatomy.','trail.html#step1')
pages[-1]['links']=[]
header('Register','The three tongues')
line('Where to look again',M-1,129,59,'Book',BLUE,-1.4)
copy(['Each entry returns to a spread. Plate numbers match', 'the original camera studies in the Salt Maw trail.'],570,101,464,BLUE,16.4,21)
for j,p in enumerate(pages[:-1]):
    col,row=divmod(j,5)
    x=M+col*335
    y=186+row*68
    rule(x,y,x+313,y,RULE,.48)
    line('%02d'%(j+1),x,y+32,13.5,'Mono',RUST)
    line(p['title'],x+36,y+33,19.3,'Book',BLUE,limit=276)
    canvas.linkRect('', 'leaf'+str(j+1),(x,H-y-60,x+315,H-y),relative=0,thickness=0)
    pages[-1]['links'].append(dict(number=j+1,rect=[x,y,315,60]))
small('Production',M,564)
copy(['Loft generated every creature, landscape and drawing in this book. The ruler measures a real section', 'of the model. The sand curves follow simulated volumes. The first lighting reference supplied the five', 'pigments. Keep the full trail with the book to revisit each camera and the earlier studies.'],M,594,PW,BLUE,16.2,22)
footer('Salt Maw     /     Form, material, light and movement studies     /     Loft')
canvas.save()
doc=PdfReader(str(dest))
assert len(doc.pages)==len(pages)==16
assert len(doc.pages[-1]['/Annots'])==15
assert len(doc.outline)==16
for i,p in enumerate(doc.pages):
    assert len(p.extract_text().strip())>20
    assert float(p.mediabox.width)==W and float(p.mediabox.height)==H
    assert doc.get_destination_page_number(doc.outline[i])==i
    for q in pages[i]['images']:
        assert proof or q['ppi']>=150
for j,a in enumerate(doc.pages[-1]['/Annots']):
    assert a.get_object()['/Dest'][0].idnum==doc.pages[j].indirect_reference.idnum
print(dest,len(pages),'pages',dest.stat().st_size,'bytes')
print('Lowest effective ppi by spread', [min([q['ppi'] for q in page['images']],default=0) for page in pages])
if errors:
    raise ValueError(errors)
(temp/('proof.json' if proof else 'book.json')).write_text(json.dumps(pages,ensure_ascii=False,indent=2))
