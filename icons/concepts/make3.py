#!/usr/bin/env python3
"""Sets Q to U: five more in the family of One Line, Relief and Close-Up. ./svg/<set>-<app>.svg"""
from make import *
from make2 import ONE
from groove import LINE, TILE, BODY, body
# a second drawing for every app, bolder and nearer than LINE
NEAR = dict(
    write="M92 -20L34 38L25 64L51 55L110 -4M-14 84H110",
    sheets=LINE["sheets"],
    slides=LINE["slides"],
    pdf="M108 20C82 12 62 16 48 30C34 16 14 12 -12 20M108 74C82 66 62 70 48 84C34 70 14 66 -12 74M48 30V84",
    edit=LINE["edit"],
    photos="M-14 86L28 38L54 68L68 54L114 104M79 24A6 6 0 1 0 67 24A6 6 0 1 0 79 24",
    develop="M11 11H85V85H11ZM11 85L85 11M25 32H41M33 24V40M57 69H70",
    studio="M32 -14L20 40L48 84L76 40L64 -14M55 38A7 7 0 1 0 41 38A7 7 0 1 0 55 38M48 45V66",
    video="M28 17V79L78 48Z",
    film=LINE["film"],
    audio="M12 38V58M36 14V82M60 26V70M84 38V58",
    encode="M13 39A36 36 0 0 1 82 36M82 18V36H65M83 57A36 36 0 0 1 14 60M14 78V60H31M43 42V54L53 48Z",
    files="M12 82V16H38L50 30H84V82Z",
    organizer="M12 26H84V84H12ZM12 36L48 62L84 36M31 9V26M65 9V26",
    weather=LINE["weather"],
    settings="M-14 28H20M46 28H110M46 28A13 13 0 1 0 20 28A13 13 0 1 0 46 28M-14 69H50M76 69H110M76 69A13 13 0 1 0 50 69A13 13 0 1 0 76 69",
    printers="M29 28V-14M67 -14V28M29 66H12V28H84V66H67M29 54H67V86H29Z")
W = dict(develop=9.5, slides=10.5, edit=12, video=14, files=13, audio=14, photos=13, pdf=12, studio=10, write=12)      # the rest 11
# what Fields fills where that is not simply the body: half the picture, the text up to the cursor, the sound itself
FIELD = dict(develop=Z(17,79,79,17,79,79), edit=R(-4,-4,70,104), audio=LINE["audio"]+"V110H-12Z")
# the complete objects of Halo; the rest are One Line's
WHOLE = dict(ONE, write="M16 10H80V86H16ZM32 30H64M32 48H64M32 66H48", encode=LINE["encode"], develop=LINE["develop"],
    video="M86 48A38 38 0 1 0 10 48A38 38 0 1 0 86 48M39 32V64L65 48Z", settings="M8 30H22M48 30H88M48 30A13 13 0 1 0 22 30A13 13 0 1 0 48 30M8 66H48M74 66H88M74 66A13 13 0 1 0 48 66A13 13 0 1 0 74 66",
    weather="M28 58A18 18 0 0 1 27 22A24 24 0 0 1 70 20A19.5 19.5 0 0 1 70 58ZM32 74L28 84M50 74L46 84M68 74L64 84", organizer=LINE["organizer"],
    sheets="M12 12H84V84H12ZM12 36H84M42 36V84M12 60H84", audio="M5 52C14 52 16 22 26 22S38 80 48 80S60 16 70 16S82 52 91 52",
    edit="M14 34V18H56V34M35 18V80M26 80H44M76 10V86", slides="M10 14H86V62H10ZM48 62V74M26 90L48 74L70 90M26 48L40 36L52 44L70 28",
    film="M12 46H84V86H12ZM12 46L7 28L78 9L83 26L12 46M31 22L42 37M55 15.5L66 30")
WHOLE["develop"]="M12 12H84V84H12ZM12 84L84 12M25 34H43M34 25V43M54 67H70"
mask=lambda i,b:f'<mask id="{i}" maskUnits="userSpaceOnUse" x="0" y="0" width="96" height="96">{b}</mask>'
def setQ(app):      # Fields: the object is dark, the tile is light, the line lies between them
    f=lambda L,k=1:tone(app,L,k); d=FIELD.get(app) or BODY[app]
    return TILE+fill(R(0,0,96,96),f(.62,1.15))+f'<path d="{d}" fill="{f(.36,1)}"/>'+line(LINE[app],f(.97,.3),8.5)+"</g>"
def setR(app):      # Macro: one very heavy line, one color
    return TILE+fill(R(0,0,96,96),tone(app,.53,1.2))+line(NEAR[app],tone(app,.96,.35),W.get(app,11))+"</g>"
def setS(app):      # Halo: no tile, one clean surround with a rim
    f=lambda L,k=1:tone(app,L,k); d=WHOLE[app]; c=f(.42,1.05)
    back=lambda c: "" if app in("audio","weather","settings") else f'<path d="{d}" fill="{c}"/>'
    if app in("organizer","encode"): back=lambda c: fill(BODY[app],c)
    if app=="edit": back=lambda c: fill(R(14,14,62,68),c)
    if app=="weather": back=lambda c: f'<path d="{d[:d.index("Z")+1]}" fill="{c}"/>'
    e=R(14,14,62,68) if app=="edit" else d
    return f'<g transform="translate(48 48) scale(.8) translate(-48 -48)">{line(e,f(.66,1.15),32)}{line(e,c,26)}{back(c)}{line(d,f(.97,.3),9)}</g>'
def setT(app):      # Overprint: the line printed twice, a little apart, in two inks
    h,c=HUE[app]; d=NEAR[app]; w=W.get(app,11)-1.5; c2=max(c,.09)
    a,b=' transform="translate(-1.6 -1.3)"',' transform="translate(1.6 1.3)"'
    return (f'<defs>{mask("m",line(d,"#fff",w,a))}</defs>'+TILE+fill(R(0,0,96,96),ok(.86,c*.5,h))+line(d,ok(.68,c2*1.2,h-30),w,a)+line(d,ok(.58,c2*1.3,h+32),w,b)
            +f'<g mask="url(#m)">{line(d,ok(.30,c,h),w,b)}</g></g>')
def setU(app):      # Engraving: level lines fill the ground and stop short of the object
    d=LINE[app]; f=lambda L,k=1:tone(app,L,k); base=f(.40,1.05)
    g="".join(fill(R(0,4+8*i-1.3,96,2.6),f(.62,1.1)) for i in range(12))
    return TILE+fill(R(0,0,96,96),base)+g+line(d,base,19)+body(app,base)+line(d,f(.97,.3),9)+"</g>"
if __name__=="__main__":
    for s,f in dict(q=setQ,r=setR,s=setS,t=setT,u=setU).items():
        for a in APPS: open(f"{HERE}/svg/{s}-{a}.svg","w").write(svg(f(a)))
