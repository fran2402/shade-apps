#!/usr/bin/env python3
"""Sets V to Y, inspired by stickers. ./svg/<set>-<app>.svg
Write is the swirl of ink, Develop the camera shutter, in every one of them."""
from make import *
from make3 import WHOLE
SWIRL = "M5 75C34 75 57 11 36 11C13 11 19 75 45 75C66 75 84 35 65 35C46 35 49 75 71 75H91"
def shutter(cx, cy, r, ro):       # the six blades, as polygons with the ring's curve
    out=[]
    for a in range(0,360,60):
        x,y=rim(cx,cy,r,a,ro); X,Y=rim(cx,cy,r,a+60,ro)
        out.append(f"M{n(pol(cx,cy,r,a)[0])} {n(pol(cx,cy,r,a)[1])}L{n(x)} {n(y)}A{ro} {ro} 0 0 1 {n(X)} {n(Y)}L{n(pol(cx,cy,r,a+60)[0])} {n(pol(cx,cy,r,a+60)[1])}Z")
    return out
HEX = lambda cx,cy,r: Z(*[v for a in range(0,360,60) for v in pol(cx,cy,r,a)])
RAYS = lambda cx,cy,r,ro: "".join(P(*pol(cx,cy,r,a),*rim(cx,cy,r,a,ro)) for a in range(0,360,60))
RING = "M13 39A36 36 0 0 1 82 36M82 18V36H65M83 57A36 36 0 0 1 14 60M14 78V60H31"
def clap(t, u):                   # a stripe on the arm of the clapperboard
    return Z(7+72*t,25-19*t, 7+72*u,25-19*u, 12+72*(u+.07),42-19*(u+.07), 12+72*(t+.07),42-19*(t+.07))
DROP = lambda x,y: f"M{x} {y}C{x+6} {y+8} {x+5} {y+13} {x} {y+13}S{x-6} {y+8} {x} {y}Z"
# what is on the stickers, back to front: (path, color). a main, b light, c deep, d second color, w white, l an inked line,
# s a colored line with an inked edge
ART = dict(
    write=[(SWIRL,"s")],
    sheets=[(R(12,12,72,72),"w"),(R(12,12,72,19),"a"),(R(12,31,20,53),"b"),(R(32,49,26,17),"d"),(P(32,31,32,84)+P(58,31,58,84)+P(12,49,84,49)+P(12,66,84,66),"l")],
    slides=[(P(48,60,48,72)+P(27,87,48,70,69,87),"l"),(R(13,15,70,47),"w"),(R(8,9,80,10,3),"a"),(R(24,41,11,14),"c"),(R(43,33,11,22),"a"),(R(62,26,11,29),"d")],
    pdf=[(R(8,22,80,62,5),"a"),("M48 27C38 19 26 18 14 20V74C26 72 38 73 48 80Z","w"),("M48 27C58 19 70 18 82 20V74C70 72 58 73 48 80Z","b"),(P(22,33,39,36)+P(22,46,39,49)+P(22,59,39,62),"l"),(Z(61,13,73,13,73,47,67,41,61,47),"d")],
    edit=[(Z(9,13,61,13,61,34,50,34,50,27,42,27,42,70,50,70,50,83,20,83,20,70,28,70,28,27,20,27,20,34,9,34),"a"),(R(72,9,12,78,3),"d")],
    photos=[(R(13,9,70,78,4),"e"),(R(21,17,54,48),"b"),(C(61,31,7),"d"),(Z(21,65,21,58,37,37,50,54,58,45,75,63,75,65),"a")],
    develop=[(C(48,48,39),"c"),*[(p,"ab"[i%2]) for i,p in enumerate(shutter(48,48,15,31))],(HEX(48,48,15),"w")],
    studio=[("M48 8C72 8 90 24 90 46C90 60 80 64 70 62C58 60 52 66 57 75C61 83 56 90 46 89C22 88 6 70 6 48C6 24 24 8 48 8Z","a"),(C(28,37,7),"w"),(C(48,25,7),"d"),(C(69,35,7),"c"),(C(26,59,7),"b")],
    video=[(P(48,28,33,10)+P(48,28,63,10)+P(24,80,20,87)+P(72,80,76,87),"l"),(R(8,27,80,53,9),"a"),(R(16,35,48,37,7),"b"),(Z(33,43,33,64,52,53.5),"w"),(C(76,44,4.5),"d"),(C(76,60,4.5),"d")],
    film=[(R(12,42,72,43,4),"a"),(Z(12,42,7,25,79,6,84,23),"w"),(clap(.12,.30),"c"),(clap(.44,.62),"c"),(clap(.76,.93),"c"),(P(23,57,62,57)+P(23,71,46,71),"l")],
    audio=[(R(7,18,82,60,6),"a"),(R(16,26,64,31,4),"w"),(R(16,26,64,8,2),"d"),(C(26,46,5),"c"),(C(70,46,5),"c"),(P(40,43,40,49)+P(48,39,48,53)+P(56,43,56,49),"l"),(Z(23,78,29,65,67,65,73,78),"b")],
    encode=[(RING,"s"),(Z(43,38,43,58,60,48),"d")],
    files=[("M10 82V20A5 5 0 0 1 15 15H36L45 25H81A5 5 0 0 1 86 30V82Z","c"),(R(21,23,54,40,2),"w"),(P(31,33,63,33),"l"),(Z(6,42,90,42,84,84,12,84),"a"),(R(37,56,22,11,2),"b")],
    organizer=[(R(9,25,76,54,5),"a"),("M9 30L47 59L85 30V25H9Z","b"),(R(25,12,9,20,4),"w"),(R(60,12,9,20,4),"w"),(C(71,69,19),"d"),(P(62,69,69,77,81,61),"l")],
    weather=[(C(66,31,19),"d"),("M27 67A17 17 0 0 1 26 33A21 21 0 0 1 66 30A19 19 0 0 1 68 67Z","e"),(DROP(28,74),"a"),(DROP(47,74),"a"),(DROP(66,74),"a")],
    settings=[(Z(*[v for p in gearpts(48,48,42,31) for v in p]),"a"),(C(48,48,19),"b"),(C(48,48,9),"w")],
    printers=[(R(27,8,42,30),"w"),(R(8,30,80,38,7),"a"),(C(76,41,4),"d"),(R(23,53,50,34,2),"w"),(P(33,64,63,64)+P(33,75,53,75),"l")])
def second(app): return HUE[app][0]+(-150 if app in("sheets","audio","encode") else 60 if app in("slides","pdf","video") else 170 if app in("write","photos","weather","organizer","printers","settings") else -70 if app in("film","studio") else -60)
def setV(app):      # Die-Cut: an inked drawing in flat colors, cut out with a white margin
    ink=tone(app,.25,.8); col=dict(a=tone(app,.68,1.15),b=tone(app,.88,.65),c=tone(app,.48,1.1),w="#ffffff",e=tone(app,.95,.35),d=ok(.82,.14,second(app)))
    sw=lambda r:12.5 if r=="s" else 4.4
    def ring(w,c): return "".join(f'<path d="{p}" fill="{c if r not in "ls" or app=="write" else "none"}" stroke="{c}" stroke-width="{n(sw(r)+w)}" stroke-linecap="round" stroke-linejoin="round"/>' for p,r in ART[app])
    out=ring(16,tone(app,.76,.6))+ring(13.4,"#ffffff")
    if app=="encode": out+=fill(C(48,48,36),"#ffffff")
    if app=="edit": out+=fill(R(40,16,36,68),"#ffffff")
    for p,r in ART[app]:
        out+= line(p,ink,12.5)+line(p,col["a"],6) if r=="s" else line(p,ink,4.4) if r=="l" else fill(p,col[r])+line(p,ink,4.4)
    return f'<g transform="translate(48 48) scale({.79 if app=="write" else .88}) translate(-48 -48)">{out}</g>'
# the whole objects, for Peel and Holo
DRAW = dict(WHOLE, write=SWIRL, develop=C(48,48,38)+HEX(48,48,16)+RAYS(48,48,16,38), encode=RING+"M43 39V57L58 48Z")
CLOUDY = WHOLE["weather"][:WHOLE["weather"].index("Z")+1]
INSIDE = dict(slides=R(10,14,76,48), audio="", write="", settings=C(35,30,13)+C(61,66,13), edit=R(35,18,41,62), organizer=R(14,26,68,54), encode=C(48,48,36), weather=CLOUDY)
inside=lambda app,c: f'<path d="{INSIDE.get(app,DRAW[app])}" fill="{c}"/>' if INSIDE.get(app,1) else ""
def setW(app):      # Peel: a square sticker, one corner lifting off. the drawing keeps clear of the fold
    f=lambda L,k=1:tone(app,L,k); cut="M16 0H80A16 16 0 0 1 96 16V72L72 96H16A16 16 0 0 1 0 80V16A16 16 0 0 1 16 0Z"
    inner="M16 5H80A11 11 0 0 1 91 16V77L77 91H16A11 11 0 0 1 5 80V16A11 11 0 0 1 16 5Z"
    dark="" if app=="edit" else inside(app,f(.40,1.05))
    if app=="develop": dark=fill(C(48,48,38),f(.40,1.05))+fill(HEX(48,48,16),f(.86,.7))
    return (f'<defs><clipPath id="t"><path d="{cut}"/></clipPath></defs>{fill(cut,"#ffffff")}{fill(inner,f(.60,1.2))}'
            f'<g transform="translate(45 45) scale(.7) translate(-48 -48)">{dark}{line(DRAW[app],f(.98,.2),11 if app in("write","audio") else 9.5)}{fill("M43 39V57L58 48Z",f(.98,.2)) if app=="encode" else ""}</g>'
            +fill("M96 72L72 96V81A9 9 0 0 1 81 72Z",f(.86,.6)))
def setX(app):      # Holo: foil in the color of the app and its neighbors, the drawing printed on it
    h,c=HUE[app]; d=DRAW[app]; ink=ok(.27,min(c,.1),h); k=.35 if app=="settings" else .7 if app in("edit","printers") else 1
    stops="".join(f'<stop offset="{o}" stop-color="{ok(L,q*k,h+t)}"/>' for o,L,q,t in ((0,.80,.14,0),(.2,.93,.07,45),(.38,.80,.13,-35),(.55,.94,.06,95),(.74,.78,.15,10),(.88,.90,.09,-70),(1,.80,.14,0)))
    shape=lambda w,c: line(d,c,w)+inside(app,c)
    m=f'<mask id="m" maskUnits="userSpaceOnUse" x="-20" y="-20" width="136" height="136">{shape(25,"#fff")}</mask>'
    glare="".join(fill(Z(x,-20,x+w,-20,x+w-70,116,x-70,116),"#ffffff",f' fill-opacity="{o}"') for x,w,o in ((52,16,.5),(76,5,.5),(118,11,.4)))
    return (f'<defs><linearGradient id="h" gradientUnits="userSpaceOnUse" x1="4" y1="0" x2="92" y2="96">{stops}</linearGradient>{m}</defs><g transform="translate(48 48) scale(.8) translate(-48 -48)">'
            +shape(35,tone(app,.70,.7))+shape(32,"#ffffff")+f'<g mask="url(#m)"><path d="M-20 -20H116V116H-20Z" fill="url(#h)"/>{glare}</g>'+line(d,ink,8)+"</g>")
# Puffy: what is swollen, and what is pressed flat into it: (path, tone) with c deep, b light, w white, l a pressed line
bars=lambda *q:[R(x,48-h/2,13,h,6.5) for x,h in q]
FAT = dict(
    sheets=([R(8,12,80,72,9)],[(R(15,19,66,11,3),"b")]+[(R(x,y,w,11,2),"b" if x==15 else "w" if (x,y)==(36,49) else "c") for x,w in ((15,17),(36,21),(61,20)) for y in (34,49,64)]),
    slides=([Z(40,60,56,60,73,90,59,90,48,72,37,90,23,90),R(8,10,80,52,8)],[(R(24,38,12,14,2),"c"),(R(42,30,12,22,2),"c"),(R(60,21,12,31,2),"b")]),
    pdf=(["M48 26C36 14 20 12 6 14V76C20 74 36 77 48 88Z","M48 26C60 14 76 12 90 14V76C76 74 60 77 48 88Z"],[(P(18,33,36,37)+P(18,48,36,52)+P(60,37,78,33)+P(60,52,78,48),"l")]),
    edit=([Z(6,11,63,11,63,36,49,36,49,28,43,28,43,67,52,67,52,85,17,85,17,67,26,67,26,28,20,28,20,36,6,36),R(71,8,15,80,6)],[]),
    photos=([R(6,12,84,72,9)],[(R(15,21,66,54,3),"c"),(Z(18,72,37,41,51,59,60,49,78,72),"b"),(C(65,34,7),"w")]),
    develop=(shutter(48,48,16,42),[(HEX(48,48,17),"c")]),
    studio=(["M48 8C72 8 90 24 90 46C90 60 80 64 70 62C58 60 52 66 57 75C61 83 56 90 46 89C22 88 6 70 6 48C6 24 24 8 48 8Z"],[(C(28,37,7.5),"w"),(C(48,26,7.5),"c"),(C(69,35,7.5),"b"),(C(27,59,7.5),"c")]),
    video=([C(48,48,41)],[("M38 32A3 3 0 0 1 43 29L68 45A3.5 3.5 0 0 1 68 51L43 67A3 3 0 0 1 38 64Z","w")]),
    film=([R(10,42,78,45,8),Z(11,43,6,25,79,5,84,23)],[(clap(.10,.27),"c"),(clap(.42,.59),"c"),(clap(.74,.90),"c"),(P(24,59,68,59)+P(24,73,50,73),"l")]),
    audio=(bars((5,28),(22.5,56),(40,82),(57.5,48),(75,26)),[]),
    files=(["M8 40V20A8 8 0 0 1 16 12H36L46 24H80A8 8 0 0 1 88 32V44Z","M8 38H88V76A8 8 0 0 1 80 84H16A8 8 0 0 1 8 76Z"],[(R(36,54,24,9,3),"c")]),
    organizer=([R(8,16,80,70,9),R(24,5,11,22,5),R(61,5,11,22,5)],[("M10 35H86L48 64Z","l")]),
    weather=(["M28 62A17 17 0 0 1 27 28A21 21 0 0 1 67 24A19 19 0 0 1 69 62Z",*[f"M{x} 68C{x+8} 78 {x+7} 88 {x} 88S{x-8} 78 {x} 68Z" for x in (26,48,70)]],[]),
    settings=([Z(*[v for p in gearpts(48,48,43,32) for v in p])],[(C(48,48,14),"c"),(C(48,48,6),"b")]),
    printers=([R(25,5,46,34,4),R(8,30,80,38,9),R(23,54,50,35,4)],[(C(76,42,4.5),"w"),(P(34,67,62,67)+P(34,78,52,78),"l")]))
def setY(app):      # Puffy: soft vinyl on a white backing, swollen, with one glint on the side of the light
    u=2 if app=="edit" else 1; f=lambda L,k=1:tone(app,L,k*u); out=""; cut=f(.74,.7)
    parts,flat=FAT[app] if app in FAT else ([],[]); d=SWIRL if app=="write" else RING; tri="M43 38V58L60 48Z"
    for w,c in ((21,cut),(18,"#ffffff")):
        if parts: out+="".join(fill(p,c,f' stroke="{c}" stroke-width="{w-3}" stroke-linejoin="round"') for p in parts)
        else: out+=line(d,c,w+11)+(fill(C(48,48,36),c) if app=="encode" else "")
    if app=="weather": out+=fill(R(26,60,44,24),"#ffffff")
    if not parts:
        out+=line(d,f(.46,1.1),15)+line(d,f(.68,1.2),12,' transform="translate(-.8 -.9)"')+line(d,f(.80,1),5,' transform="translate(-.9 -1)"')+line(d,"#ffffff",2.2,' transform="translate(-2.2 -2.6)" stroke-dasharray="14 30" stroke-dashoffset="-12"')
        if app=="encode": out+=puff([tri],f)
    out+=puff(parts,f)
    for p,t in flat: out+=line(p,f(.45,1.1),5.5) if t=="l" else fill(p,dict(c=f(.45,1.1),b=f(.91,.6),w="#ffffff")[t])
    if app=="develop": out+=line(HEX(48,48,17),f(.45,1.1),2)
    return f'<g transform="translate(48 48) scale({.77 if app=="write" else .86}) translate(-48 -48)">{out}</g>'
def puff(parts,f):
    o=""
    for j,p in enumerate(parts):
        o+=(f'<clipPath id="p{j}"><path d="{p}"/></clipPath>'+fill(p,f(.46,1.1),f' stroke="{f(.46,1.1)}" stroke-width="3.6" stroke-linejoin="round"')
            +f'<g clip-path="url(#p{j})">{fill(p,f(.78,1.05))}{line(p,f(.69,1.2),10)}{line(p,f(.58,1.2),4.5," transform=%stranslate(-1.2 -1.4)%s"%(chr(34),chr(34)))}'
            +line(p,"#ffffff",2.2,' transform="translate(3.4 3.6)" stroke-opacity=".85"')+line(p,f(.69,1.2),3)+"</g>")
    return o
if __name__=="__main__":
    for s,f in dict(v=setV,w=setW,x=setX,y=setY).items():
        for a in APPS: open(f"{HERE}/svg/{s}-{a}.svg","w").write(svg(f(a)))
