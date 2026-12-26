#!/usr/bin/env python3
"""Sets F to O of the Shade app icon concepts (10 x 17), next to make.py's A to E: ./svg/<set>-<app>.svg"""
import io, math, subprocess
from fontTools.pens.basePen import BasePen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.svgLib.path import parse_path
from fontTools.ttLib import TTFont
from PIL import Image, ImageStat
from make import *

def rr(x, y, w, h, r, a):      # a rounded rectangle turned by a degrees about its middle, as a polygon
    cx, cy = x+w/2, y+h/2; t = math.radians(a); out = []
    for X, Y, s in ((x+w-r, y+r, -90), (x+w-r, y+h-r, 0), (x+r, y+h-r, 90), (x+r, y+r, 180)):
        for i in range(7):
            u, v = pol(X, Y, r, s+15*i); u -= cx; v -= cy
            out += [cx+u*math.cos(t)-v*math.sin(t), cy+u*math.sin(t)+v*math.cos(t)]
    return Z(*out)
def tile(app, L, k=1, r=16): return fill(R(0,0,96,96,r), tone(app,L,k))
def inset(g, s=.68, dy=0): return f'<g transform="translate(48 {n(48+dy)}) scale({s}) translate(-48 -48)">{g}</g>'
GEAR = Z(*[v for p in gearpts(48,48,42,31) for v in p])

# ── two silhouettes for every app: parts, each with its holes
S1 = dict(
    write=["M34 6H62L78 44L51 90V58A9 9 0 1 0 45 58V90L18 44Z"],
    sheets=[R(8,12,80,72,8)+R(16,34,18,16)+R(39,34,18,16)+R(62,34,18,16)+R(16,56,18,20)+R(39,56,18,20)+R(62,56,18,20)],
    slides=[R(8,12,80,52,7)+R(24,40,10,14)+R(43,30,10,24)+R(62,22,10,32), Z(40,64,56,64,72,90,60,90,48,72,36,90,24,90), R(44,4,8,8)],
    pdf=["M26 6H54V32H80V82A8 8 0 0 1 72 90H24A8 8 0 0 1 16 82V14A8 8 0 0 1 24 6Z"+R(28,46,40,9,2)+R(28,64,26,9,2), Z(61,6,80,25,61,25)],
    edit=[Z(8,14,62,14,62,34,52,34,52,25,41,25,41,72,50,72,50,82,20,82,20,72,29,72,29,25,18,25,18,34,8,34), R(72,8,10,80,3)],
    photos=[R(6,14,84,68,8)+Z(15,73,36,42,51,60,60,50,81,73)+C(66,32,7)],
    develop=[R(8,8,80,80,10)+Z(80,17,80,80,17,80)+Z(24,28,32,28,32,20,40,20,40,28,48,28,48,36,40,36,40,44,32,44,32,36,24,36), R(48,60,24,8,1)],
    studio=["M48 8C72 8 90 24 90 46C90 60 80 64 70 62C58 60 52 66 57 75C61 83 56 90 46 89C22 88 6 70 6 48C6 24 24 8 48 8Z"+C(28,36,7)+C(48,25,7)+C(69,34,7)+C(25,58,7)],
    video=["M20 16A8 8 0 0 1 32 9L82 41A8 8 0 0 1 82 55L32 87A8 8 0 0 1 20 80Z"],
    film=["M8 42H88V80A8 8 0 0 1 80 88H16A8 8 0 0 1 8 80Z"+R(20,54,50,7,2)+R(20,69,30,7,2), Z(6,24,24,20,33,34,8,39.5), Z(33,18,49,14.4,58,28.5,42,32), Z(58,12.4,76,8.4,80,23.6,67,26.5)],
    audio=[R(33,6,30,50,15), "M16 42H25V45A23 23 0 0 0 71 45V42H80V45A32 32 0 0 1 53 76.5V82H66V91H30V82H43V76.5A32 32 0 0 1 16 45Z"],
    encode=["M8 44V34A14 14 0 0 1 22 20H54V6L84 27L54 48V34H22V44Z", "M88 52V62A14 14 0 0 1 74 76H42V90L12 69L42 48V62H74V52Z"],
    files=["M8 26V20A8 8 0 0 1 16 12H36L46 24H80A8 8 0 0 1 88 32V34H8Z", "M8 41H88V76A8 8 0 0 1 80 84H16A8 8 0 0 1 8 76Z"],
    organizer=[R(8,14,80,74,8)+R(17,38,62,41,2), R(24,6,9,16,3), R(63,6,9,16,3), Z(28,58,35,51,44,60,61,43,68,50,44,74)],
    weather=[CLOUD.replace("70","62",1).replace("68 70Z","68 62Z").replace("27 40","27 32").replace("65 34","65 26"), Z(50,56,30,76,43,76,37,92,60,70,47,70,58,56)],
    settings=[GEAR+C(48,48,14)],
    printers=[R(26,6,44,20,3), "M16 31H80A8 8 0 0 1 88 39V62A6 6 0 0 1 82 68H76V54H20V68H14A6 6 0 0 1 8 62V39A8 8 0 0 1 16 31Z"+C(76,42,4), R(27,60,42,30,3)])
S2 = dict(
    write=[Z(8,88,16,62,34,80), Z(21,57,62,16,80,34,39,75), Z(67,11,73,5,91,23,85,29)],
    sheets=[R(8,50,18,30,3), R(31,30,18,50,3), R(54,40,18,40,3), R(77,8,13,72,3), R(8,84,82,7,2)],
    slides=[wedge(44,52,38,0,270), wedge(53,43,37,-90,0)],
    pdf=["M44 24C34 14 20 12 6 14V74C20 72 34 75 44 84Z", "M52 24C62 14 76 12 90 14V74C76 72 62 75 52 84Z"],
    edit=["M40 8H82V20H74V88H63V20H54V88H43V56H40A24 24 0 0 1 40 8Z"],
    photos=["M34 14H62L70 26H82A8 8 0 0 1 90 34V74A8 8 0 0 1 82 82H14A8 8 0 0 1 6 74V34A8 8 0 0 1 14 26H26Z"+C(48,53,20), C(48,53,12)],
    develop=[Z(*[v for q in (pol(48,48,18,a+7), rim(48,48,18,a,42), pol(48,48,42,math.degrees(math.atan2(rim(48,48,18,a,42)[1]-48,rim(48,48,18,a,42)[0]-48))+18),
             pol(48,48,42,math.degrees(math.atan2(rim(48,48,18,a,42)[1]-48,rim(48,48,18,a,42)[0]-48))+36), pol(48,48,42,math.degrees(math.atan2(rim(48,48,18,a,42)[1]-48,rim(48,48,18,a,42)[0]-48))+53), pol(48,48,18.5,a+60)) for v in q]) for a in range(0,360,60)],
    studio=[Z(62,6,90,34,58,60,36,38), "M31 43L53 65C52 84 34 92 6 90C16 82 12 74 14 62C16 52 23 45 31 43Z"],
    video=[R(6,12,84,58,8)+Z(38,26,38,56,64,41), R(28,77,40,9,3)],
    film=[C(48,48,42)+"".join(C(*pol(48,48,25,a),9.5) for a in range(-90,270,72))+C(48,48,5)],
    audio=["M8 56V50A40 40 0 0 1 88 50V56H77V50A29 29 0 0 0 19 50V56Z", R(8,54,22,34,7), R(66,54,22,34,7)],
    encode=[Z(6,24,34,48,6,72), Z(90,24,62,48,90,72), R(42,8,12,80,3)],
    files=[R(6,12,84,22,4), "M12 40H84V80A6 6 0 0 1 78 86H18A6 6 0 0 1 12 80Z"+R(34,50,28,9,3)],
    organizer=["M6 27L48 57L90 27V74A8 8 0 0 1 82 82H14A8 8 0 0 1 6 74Z", "M14 14H82A8 8 0 0 1 89 18L48 47L7 18A8 8 0 0 1 14 14Z"],
    weather=[C(48,48,20)]+[rr(43.5,2,9,19,4,0) if a==0 else Z(*[v for d,q in ((-6,40.5),(6,40.5),(4.5*.98,45.5),(-4.5*.98,45.5)) for v in ((lambda r,o:(48+r*math.sin(math.radians(a))+o*math.cos(math.radians(a)),48-r*math.cos(math.radians(a))+o*math.sin(math.radians(a))))((27 if abs(d)==6 else 45),(4.5 if d>0 else -4.5)))]) for a in range(0,360,45)],
    settings=[R(6,12,84,32,16)+C(74,28,10), R(6,52,84,32,16)+C(22,68,10)],
    printers=[R(16,6,64,84,7)+C(36,30,9.5)+C(60,30,9.5)+C(36,54,9.5)+C(60,54,9.5)+R(28,72,40,7,2)])
S2["weather"] = [C(48,48,20)]+[Z(*[v for r,o in ((27,-4.5),(27,4.5),(45,4.5),(45,-4.5)) for t in [math.radians(a)] for v in (48+r*math.sin(t)+o*math.cos(t), 48-r*math.cos(t)+o*math.sin(t))]) for a in range(0,360,45)]

class Flat(BasePen):
    def __init__(s): super().__init__(None); s.c=[]
    def _moveTo(s,p): s.c.append([p])
    def _lineTo(s,p): s.c[-1].append(p)
    def _curveToOne(s,a,b,c):
        p=s.c[-1][-1]
        for i in range(1,9):
            t=i/8; u=1-t; s.c[-1].append(tuple(u**3*p[k]+3*u*u*t*a[k]+3*u*t*t*b[k]+t**3*c[k] for k in (0,1)))
def contours(d): q=Flat(); parse_path(d,q); return q.c

# ── F · Initials: a shade is pulled half way down the tile; the letters change tone where it ends
TAG = dict(write="Wr",sheets="Sh",slides="Sl",pdf="Pd",edit="Tx",photos="Ph",develop="De",studio="St",video="Vi",film="Fi",
           audio="Au",encode="En",files="Fs",organizer="Or",weather="We",settings="Se",printers="Pr")
FONT = TTFont("/usr/share/fonts/MapleMono-TTF/MapleMono-ExtraBold.ttf"); GS, CM = FONT.getGlyphSet(), FONT.getBestCmap()
def setF(app):
    k=58/FONT["OS/2"].sCapHeight*.78; adv=GS["A"].width*k*.98; d=""
    for i,ch in enumerate(TAG[app]):
        q=SVGPathPen(GS,ntos=n); GS[CM[ord(ch)]].draw(TransformPen(q,(k,0,0,-k,48-adv+i*adv,71))); d+=q.getCommands()
    T=lambda c:f'<path d="{d}" fill="{c}"/>'
    return (f'<defs><clipPath id="t"><path d="{R(0,0,96,96,16)}"/></clipPath><clipPath id="u"><path d="M0 0H96V50H0Z"/></clipPath><clipPath id="d"><path d="M0 50H96V96H0Z"/></clipPath></defs>'
            f'<g clip-path="url(#t)">{fill(R(0,50,96,46),tone(app,.86,.7))}{fill(R(0,0,96,50),tone(app,.40,1))}</g>'
            f'<g clip-path="url(#u)">{T(tone(app,.93,.45))}</g><g clip-path="url(#d)">{T(tone(app,.36,1))}</g>')

# ── G · Pixels: twelve by twelve, three tones. a main, b light, c dark
PIX = dict(
write="""
.........cc.
........caac
.......caaac
......cbaac.
.....cbaac..
....cbaac...
...cbaac....
..cbaac.....
..cbac......
.cccc.......
.cc.........
..bb.bbb.bb.""", sheets="""
............
cccccccccccc
cbbbcbbbcbbc
cccccccccccc
caaacaaacaac
caaacaaacaac
cccccccccccc
caaacbbbcaac
caaacbbbcaac
cccccccccccc
caaacaaacaac
cccccccccccc""", slides="""
.....cc.....
cccccccccccc
.caaaaaaaac.
.caaaaabbac.
.caaaaabbac.
.caabbabbac.
.caabbabbac.
.caaaaaaaac.
cccccccccccc
.....cc.....
....c..c....
...c....c...""", pdf="""
.ccccccc....
.cbbbbbcc...
.cbbbbbcac..
.cbbbbbcccc.
.cbbbbbbbbc.
.caaaaaaaac.
.caaaaaaaac.
.cbbbbbbbbc.
.cbccccbbbc.
.cbbbbbbbbc.
.cbbbbbbbbc.
.cccccccccc.""", edit="""
............
.aaaaaaa..b.
.aaaaaaa..b.
.aa.aa.a..b.
....aa....b.
....aa....b.
....aa....b.
....aa....b.
....aa....b.
....aa....b.
...cccc...b.
............""", photos="""
............
...cccc.....
..caaaac..b.
cccccccccccc
caaaccccaaac
caaccbbccaac
caacbbaacaac
caacbaaacaac
caaccaaccaac
caaaccccaaac
cccccccccccc
............""", develop="""
....cccc....
..ccbbaacc..
.cbbbbaaaac.
.cbbbbaaaac.
cbbbbbaaaaac
cbbbbbaaaaac
cbbbbbaaaaac
cbbbbbaaaaac
.cbbbbaaaac.
.cbbbbaaaac.
..ccbbaacc..
....cccc....""", studio="""
...cccccc...
..caaaaaac..
.cabbaabbac.
caabbaabbaac
caaaaaaaaaac
cabbaaaaaaac
cabbaaaacccc
caaaaaaac...
.cabbaaac...
.cabbaaaac..
..caaaaaac..
...cccccc...""", video="""
............
..cc........
..cbcc......
..cbbacc....
..cbaaaacc..
..cbaaaaaac.
..cbaaaaaac.
..cbaaaacc..
..cbaacc....
..cacc......
..cc........
............""", film="""
.........bb.
.....bbccbb.
.bbccbbccc..
.bbccb......
cccccccccccc
cbbccbbccbbc
caaaaaaaaaac
cabbbbbbaaac
caaaaaaaaaac
cabbbaaaaaac
caaaaaaaaaac
cccccccccccc""", audio="""
...ccccccccc
...caaaaaaac
...ccccccccc
...cb.....cb
...cb.....cb
...cb.....cb
...cb.....cb
.cccb...cccb
cbaac..cbaac
caaac..caaac
.ccc....ccc.
............""", encode="""
.......c....
cccccccac...
cbbbbbbbac..
cbaaaaaaaac.
cccccccac...
.......c....
....c.......
...cbccccccc
..cbaaaaaaac
.cbaaaaaaaac
...caccccccc
....c.......""", files="""
............
.cccc.......
cbbbbc......
cbbbbbcccccc
caaaaaaaaaac
cccccccccccc
cbbbbbbbbbbc
caaaaaaaaaac
caaaaaaaaaac
caaaaaaaaaac
cccccccccccc
............""", organizer="""
............
cccccccccccc
ccbbbbbbbbcc
cacbbbbbbcac
caacbbbbcaac
caaacbbcaaac
caacacaccaac
cacaaaaaacac
ccaaaaaaaacc
caaaaaaaaaac
cccccccccccc
............""", weather="""
.....cccc...
....cbbbbc..
.ccccbbbbbc.
cbbbbbbbbbbc
cbbbbbbbbbbc
caaaaaaaaaac
.cccccccccc.
............
..a..a..a...
.a..a..a....
...a..a..a..
..a..a..a...""", settings="""
.....aa.....
.aa.aaaa.aa.
.aaaaaaaaaa.
..aabbbbaa..
.aabccccbaa.
aaabc..cbaaa
aaabc..cbaaa
.aabccccbaa.
..aabbbbaa..
.aaaaaaaaaa.
.aa.aaaa.aa.
.....aa.....""", printers="""
...cccccc...
...cbbbbc...
...cbbbbc...
cccccccccccc
caaaaaaaaaac
caaaaaaaabac
caaccccccaac
cccbbbbbbccc
..cbccccbc..
..cbbbbbbc..
..cbbbbbbc..
..cccccccc..""")
def setG(app):
    T=dict(a=tone(app,.68,1.1),b=tone(app,.92,.5),c=tone(app,.42,1)); out=""
    rows=PIX[app].split(); assert len(rows)==12 and all(len(r)==12 for r in rows),(app,[len(r) for r in rows])
    for ch,c in T.items():
        d=""
        for y,row in enumerate(rows):
            x=0
            while x<12:
                w=0
                while x+w<12 and row[x+w]==ch: w+=1
                if w: d+=f"M{x*8} {y*8}h{w*8}v8h-{w*8}z"
                x+=w or 1
        out+=f'<path d="{d}" fill="{c}" shape-rendering="crispEdges"/>'
    return out

# ── H · Relief: the subject is cut down into the tile in steps, each deeper one in more shade
def setH(app):
    solid="".join(q for q in S1[app]); out=""
    for w,L,k in ((48,.80,.8),(30,.66,1.05),(10,.50,1.1)):
        c=tone(app,L,k); out+=fill(solid,c,f' stroke="{c}" stroke-width="{w}" stroke-linejoin="round"')
    return (f'<defs><clipPath id="t"><path d="{R(0,0,96,96,16)}"/></clipPath></defs><g clip-path="url(#t)">'
            + tile(app,.92,.5,0)+inset(out+fill(solid,tone(app,.22,.6)),.62)+"</g>")

# ── I · One Line: a single stroke that never leaves the paper
ONE = dict(
    write="M8 66C32 66 42 14 29 14S23 66 38 66S60 34 51 34S45 66 60 66H88",
    sheets="M12 37H84V14H12V82H84V37H46V82H84V60H12",
    slides="M34 86H62H48V66H84V14H12V66H48H12L34 44L50 54L72 30",
    pdf="M48 24C38 14 22 13 10 17V75C22 71 38 72 48 82C58 72 74 71 86 75V17C74 13 58 14 48 24V82",
    edit="M14 84L48 12L82 84L70 59H26",
    photos="M12 66L34 42L54 62L66 50L84 68V80H12V16H84V68",
    develop="M48 12A36 36 0 1 0 48 84A36 36 0 1 0 48 12V84L74 68H48V48H84H48V28H74",
    studio="M32 58H12V12H58V32A26 26 0 1 1 32 58A26 26 0 0 1 58 32V58H32",
    video="M66 48L36 66V30L66 48H88A40 40 0 1 1 76 20",
    film="M12 40L8 27L30 21L36 33L30 21L54 14.5L60 26.5L54 14.5L76 8L80 21L12 40H84V84H12V40",
    audio="M6 48H16C22 48 22 24 28 24S36 80 43 80S50 12 57 12S64 66 70 66S74 48 80 48H90",
    encode="M12 86V12H84V80H32V32H64V60H48",
    files="M10 78V18H36L46 30H86V78H10V44H86",
    organizer="M10 22L48 54L86 22H10V76H86V22",
    weather="M36 90L50 68H28A17 17 0 0 1 26 34A22 22 0 0 1 68 30A19 19 0 0 1 70 68H66L54 86",
    settings="M8 30H22A11 11 0 0 1 44 30A11 11 0 0 1 22 30A11 11 0 0 1 44 30H70A18 18 0 0 1 70 66A11 11 0 0 1 48 66A11 11 0 0 1 70 66A11 11 0 0 0 48 66H8",
    printers="M70 34V12H26V34H10V68H26V84H70V54H26V68V54H70V68H86V34H26")
def setI(app): return line(ONE[app],tone(app,.70,1.1),7)

# ── J · Halftone: no edges at all, only dots, which swell towards the shade
def setJ(app):
    t=svg(fill("".join(S2[app]) if app!="photos" else "".join(S2[app]),"#fff"))
    im=Image.open(io.BytesIO(subprocess.run(["rsvg-convert","-w","384"],input=t.encode(),capture_output=True,check=True).stdout)).getchannel("A")
    out={}; s=5.2
    for i in range(-20,40):
        for j in range(-20,40):
            x,y=48+(i-j)*s*.7071,48+(i+j)*s*.7071
            if not(1<x<95 and 1<y<95): continue
            b=im.crop([int(v*4) for v in (x-1.9,y-1.9,x+1.9,y+1.9)]); cov=ImageStat.Stat(b).mean[0]/255
            if cov<.45: continue
            g=max(0,min(1,(x*.45+y*.85-14)/92)); out.setdefault(round(g*6),[]).append(C(x,y,(1.6+1.3*g)*(.55+.45*cov)))
    return "".join(fill("".join(v),tone(app,.84-.052*g,.8+.06*g)) for g,v in sorted(out.items()))

# ── K · Long Shadow: a pale shape stands on the tile and throws its shade to the edge
def setK(app):
    d="";m=lambda p:(48+(p[0]-48)*.6,48+(p[1]-48)*.6)
    for part in S2[app]:
        for c in contours(part):
            c=[m(p) for p in c]
            for i,p in enumerate(c):
                q=c[(i+1)%len(c)]
                a=(q[0]-p[0])-(q[1]-p[1])
                if abs(a)<1e-3: continue
                z=[*p,*q,q[0]+96,q[1]+96,p[0]+96,p[1]+96]
                d+=Z(*z) if a>0 else Z(z[0],z[1],z[6],z[7],z[4],z[5],z[2],z[3])
    return (f'<defs><clipPath id="t"><path d="{R(0,0,96,96,16)}"/></clipPath></defs><g clip-path="url(#t)">{tile(app,.68,1.15,0)}'
            f'<path d="{d}" fill="{tone(app,.50,1)}"/></g>'+inset("".join(fill(q,tone(app,.96,.3)) for q in S2[app]),.6))

# ── L · Panes: two or three sheets of colored glass; where they cross it gets darker
CL2=CLOUD.replace("M28 70","M30 86").replace("27 40","29 54").replace("65 34","68 48").replace("68 70","72 86")
PANE = dict(
    write=([R(8,8,54,74,9), Z(34,90,38,68,74,32,92,50,56,86)], line(P(20,26,46,26)+P(20,41,40,41),"@",6)),
    sheets=([R(6,6,56,56,9), R(34,34,56,56,9)], line(P(34,62,90,62)+P(62,34,62,90),"@",4)),
    slides=([R(6,10,64,48,9), R(26,34,64,52,9)], fill(R(40,62,9,14,1)+R(54,54,9,22,1)+R(68,46,9,30,1),"@")),
    pdf=([Z(6,12,56,26,56,90,6,76), Z(90,12,40,26,40,90,90,76)], ""),
    edit=([Z(6,84,36,10,58,10,28,84), Z(90,84,60,10,38,10,68,84), R(20,54,56,16,3)], ""),
    photos=([C(62,36,28), Z(4,88,38,30,72,88), Z(44,88,68,48,92,88)], ""),
    develop=([C(48,32,27), C(31,61,27), C(65,61,27)], ""),
    studio=([C(36,36,30), R(36,36,54,54,8)], line(P(36,36,63,63),"@",4)+fill(R(30,30,12,12,1)+C(63,63,6),"@")),
    video=([R(6,14,66,68,14), "M36 25A6 6 0 0 1 45 20L87 43A6 6 0 0 1 87 53L45 76A6 6 0 0 1 36 71Z"], ""),
    film=([C(22,26,16), C(51,26,16), R(6,34,60,48,9), Z(48,58,91,34,91,82)], ""),
    audio=([R(6,34,26,28,13), R(22,14,26,68,13), R(38,26,26,44,13), R(54,6,26,84,13), R(68,36,24,24,12)], ""),
    encode=([Z(6,12,32,12,62,48,32,84,6,84,36,48), Z(34,12,60,12,90,48,60,84,34,84,64,48)], ""),
    files=(["M8 20A8 8 0 0 1 16 12H34L43 23H72A8 8 0 0 1 80 31V82H8Z", "M24 40H90L80 78A8 8 0 0 1 72 84H8Z"], ""),
    organizer=([R(6,14,68,56,9), C(66,64,25)], line(P(17,27,40,46,63,27),"@",5)+line(P(55,65,63,73,78,57),"@",6)),
    weather=([C(62,34,28), CL2], ""),
    settings=([R(6,8,84,44,22), R(6,44,84,44,22)], fill(C(67,30,12)+C(29,66,12),"@")),
    printers=([R(22,6,52,44,7), R(6,30,84,42,10), R(22,54,52,36,7)], line(P(34,79,54,79),"@",5)))
def setL(app):
    h,c=HUE[app]; sh,det=PANE[app]; g=""; o=""
    for i,d in enumerate(sh):
        H=h+[-14,22,0,30,10][i]
        g+=f'<linearGradient id="g{i}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{ok(.88,c*.9,H)}"/><stop offset="1" stop-color="{ok(.66,c*1.2,H)}"/></linearGradient>'
        o+=fill(d,f"url(#g{i})",' fill-opacity=".92"')
    # where two sheets cross: the first clipped by the second
    for i in range(len(sh)):
        for j in range(i+1,len(sh)):
            g+=f'<clipPath id="c{i}{j}"><path d="{sh[j]}"/></clipPath>'
            o+=f'<g clip-path="url(#c{i}{j})">{fill(sh[i],ok(.47,c*1.15,h+4))}</g>'
    return f"<defs>{g}</defs>"+o+det.replace("@",tone(app,.97,.3))

# ── M · Blocks: nine toy blocks. squares, quarter and half rounds, triangles, balls
MOD = {"#":lambda x,y:R(x,y,28,28),"o":lambda x,y:C(x+14,y+14,14),
 "1":lambda x,y:f"M{x} {y}H{x+28}A28 28 0 0 1 {x} {y+28}Z","2":lambda x,y:f"M{x+28} {y}V{y+28}A28 28 0 0 1 {x} {y}Z",
 "3":lambda x,y:f"M{x+28} {y+28}H{x}A28 28 0 0 1 {x+28} {y}Z","4":lambda x,y:f"M{x} {y+28}V{y}A28 28 0 0 1 {x+28} {y+28}Z",
 "5":lambda x,y:Z(x,y,x+28,y,x,y+28),"6":lambda x,y:Z(x,y,x+28,y,x+28,y+28),"7":lambda x,y:Z(x+28,y,x+28,y+28,x,y+28),"8":lambda x,y:Z(x,y,x+28,y+28,x,y+28),
 "u":lambda x,y:f"M{x} {y+28}V{y+14}A14 14 0 0 1 {x+28} {y+14}V{y+28}Z","l":lambda x,y:f"M{x+28} {y}H{x+14}A14 14 0 0 0 {x+14} {y+28}H{x+28}Z",
 "r":lambda x,y:f"M{x} {y}H{x+14}A14 14 0 0 1 {x+14} {y+28}H{x}Z",">":lambda x,y:Z(x,y,x+28,y+14,x,y+28),"<":lambda x,y:Z(x+28,y,x,y+14,x+28,y+28),
 "=":lambda x,y:R(x,y,28,11)+R(x,y+17,28,11),"-":lambda x,y:R(x,y+9,28,10)}
BLK = dict(write=(".3# 3#1 61.",".ab aba ca."),sheets=("..# .## ###","..b .ab cab"),slides=("### ### .u.","aab abb .c."),
    pdf=("##8 #== #==","aab abb abb"),edit=("### .#. .u.","aca .a. .b."),photos=("..o 78. ##8","..b bc. aca"),
    develop=("3#4 #o# 2#1","bba bca baa"),studio=("34. 2## .##","aa. acb .bb"),video=("8.. ##> 5..","a.. bac c.."),
    film=("oo. ##< ##.","bb. aac aa."),audio=(".u. .#u u##",".b. .ab cac"),encode=("##> .o. <##","aab .c. bcc"),
    files=("#8. ### ###","aa. bbb aaa"),organizer=("### ### ##o","ccc bbb bba"),weather=(".3o 3#4 2#1",".ab aaa ccc"),
    settings=("l#o o#r l#o","aab bcc aab"),printers=(".#. ### #=#",".b. aaa cbc"))
def setM(app):
    m,t=[x.split() for x in BLK[app]]; T=dict(a=tone(app,.68,1.1),b=tone(app,.90,.6),c=tone(app,.46,1))
    return "".join(fill(MOD[m[y][x]](4+30*x,4+30*y),T[t[y][x]]) for y in range(3) for x in range(3) if m[y][x]!=".")

# ── N · Tokens: a thick round piece with the mark standing up from it
def setN(app):
    g=S2[app]; f=lambda c:"".join(fill(q,c) for q in g)
    return (fill(C(48,52,42),tone(app,.36,1))+fill(R(6,46,84,6),tone(app,.36,1))+fill(C(48,46,42),tone(app,.62,1.1))+fill(C(48,46,42)+C(48,46,37),tone(app,.76,1))
            +inset(f(tone(app,.40,1)),.52,1.5)+inset(f(tone(app,.95,.4)),.52,-2))

# ── O · Soft Light: one lamp above, no hard edges
def setO(app):
    h,c=HUE[app]; g=lambda i,a,b:f'<linearGradient id="{i}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{a}"/><stop offset="1" stop-color="{b}"/></linearGradient>'
    s=S1[app]; sh="".join(inset(fill("".join(s) if 0 else "".join(s),tone(app,.24,.8),' fill-opacity=".07"'),.62,1+i*.8) for i in range(5))
    d="".join(s)
    return ("<defs>"+g("b",ok(.76,c*1.05,h+14),ok(.47,c*1.2,h-8))+g("e",ok(.92,c*.6,h+14),ok(.50,c,h-8))
            +f'<linearGradient id="w" gradientUnits="userSpaceOnUse" x1="0" y1="6" x2="0" y2="90"><stop offset="0" stop-color="#ffffff"/><stop offset="1" stop-color="{tone(app,.86,.6)}"/></linearGradient></defs>'
            +fill(R(0,0,96,96,21),"url(#e)")+fill(R(1.5,1.5,93,93,19.5),"url(#b)")+sh+inset("".join(fill(q,"url(#w)") for q in s),.62))

if __name__=="__main__":
    for s,f in dict(f=setF,g=setG,h=setH,i=setI,j=setJ,k=setK,l=setL,m=setM,n=setN,o=setO).items():
        for app in APPS: open(f"{HERE}/svg/{s}-{app}.svg","w").write(svg(f(app)))
