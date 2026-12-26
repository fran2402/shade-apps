#!/usr/bin/env python3
"""Set Z, Stickers: set X without the foil, and a drawing of its own for every app. ./svg/z-<app>.svg"""
from make import *
from make4 import SWIRL
def shutterlines(r, ro):
    q=lambda r,a: " ".join(n(v) for v in pol(48,48,r,a))
    return C(48,48,ro)+"".join(f"M{q(r,a-60)}Q{q(r*1.45,a-8)} {q(ro,a+32)}" for a in range(0,360,60))
DROP=lambda x,y: f"M{x} {y}C{x+8} {y+9} {x+7} {y+17} {x} {y+17}S{x-8} {y+9} {x} {y}Z"
# back to front. t a paler face, l an inked line, s solid ink, k a gap in the color of the sticker, p a paler line on solid ink
ART = dict(
    write=[("l",SWIRL)],                                                       # the swirl of ink
    sheets=[("t",R(10,10,76,76,9)),("l",R(10,10,76,76,9)+"M10 30H86M29 30V86M73 45H46L60 58L46 71H73")],   # a table that adds itself up
    slides=[("t",R(10,12,76,52,8)),("l",R(10,12,76,52,8)+"M48 64V73M29 90L48 73L67 90"),("s","M45 24A14 14 0 1 0 59 38H45ZM51 18A14 14 0 0 1 65 32H51Z")],   # a slide on its stand
    pdf=[("t","M58 7H26A8 8 0 0 0 18 15V81A8 8 0 0 0 26 89H70A8 8 0 0 0 78 81V27Z"),("l","M58 7H26A8 8 0 0 0 18 15V81A8 8 0 0 0 26 89H70A8 8 0 0 0 78 81V27ZM57 9V28H76"),("k",R(5,43,86,31,5)),("s",R(3,41,90,35,7)),("p","M15 67V50H22A5.5 5.5 0 0 1 22 61H15M41 50V67H45A8.5 8.5 0 0 0 45 50ZM69 67V50H81M69 59H79")],     # a page that says what it is
    edit=[("l","M10 27V16H48V27M29 16V59M20 59H38M67 16H88M67 37H88M10 82H50"),("s",R(63,54,9,33,3))],    # a drop cap, text around it, the cursor
    photos=[("t",R(12,12,72,72,9)),("l",R(12,12,72,72,9)+"M12 72L31 48L44 62C56 74 80 52 70 35C63 24 46 30 51 43C55 53 72 49 84 38")],  # a landscape in one line, the sun is its loop
    develop=[("t",C(48,48,38)),("l",shutterlines(15,38))],
    studio=[("t",R(6,24,66,66,9)),("l","M38 24H15A9 9 0 0 0 6 33V81A9 9 0 0 0 15 90H63A9 9 0 0 0 72 81V58"),("s",R(33,49,12,12)+R(21,61,12,12)+R(45,61,12,12)+R(33,73,12,12)),("k","M43.0 51.0C51.5 39.7 51.5 28.4 50.8 16.4L74.8 3.6L90.4 19.2L77.6 43.2C65.6 42.5 54.3 42.5 43.0 51.0Z"),("t","M43.0 51.0C51.5 39.7 51.5 28.4 50.8 16.4L74.8 3.6L90.4 19.2L77.6 43.2C65.6 42.5 54.3 42.5 43.0 51.0Z"),("l","M43.0 51.0C51.5 39.7 51.5 28.4 50.8 16.4L74.8 3.6L90.4 19.2L77.6 43.2C65.6 42.5 54.3 42.5 43.0 51.0ZM45.8 48.2L65.6 28.4"),("s",C(67.0,27.0,6))],    # the pen of a vector editor on the pixels of a canvas
    video=[("t","M31 12V58L73 35Z"),("l","M31 12V58L73 35ZM12 79H84"),("k",C(38,79,6)),("s",C(38,79,10))],   # play, and the timeline below
    film=[("s",R(3,28,41,54,5)+R(60,28,33,54,5)),("g","".join(R(x,y,8,8,1.5) for x in (11,27,67,80) for y in (33,69))+R(10,47,28,16,2)+R(66,47,21,16,2)),("l",P(52,14,52,90)),("s","M41 3H63V13L52 24L41 13Z")],   # a strip of film, cut at the playhead
    audio=[("l","M5 50C13 50 12 34 20 34S27 66 34 66S41 9 48 9S55 87 62 87S69 34 76 34S83 50 91 50")],   # a sound wave
    encode=[("t",R(20,26,56,62)),("l","M12 88H84M20 88V26H76V88M48 8V44M34 8H62M35 45H61"),("s","M39 55V80L61 67.5Z")],   # a press, squeezing the media
    files=[("t","M10 76V23A8 8 0 0 1 18 15H35L45 27H78A8 8 0 0 1 86 35V76A8 8 0 0 1 78 84H18A8 8 0 0 1 10 76Z"),("l","M10 76V23A8 8 0 0 1 18 15H35L45 27H78A8 8 0 0 1 86 35V76A8 8 0 0 1 78 84H18A8 8 0 0 1 10 76ZM10 44H86")],   # a folder
    organizer=[("t",R(10,18,76,68,9)),("l",R(10,18,76,68,9)+"M31 8V22M65 8V22M12 36L48 63L84 36")],  # a calendar page that is also an envelope
    weather=[("t","M26 63A17 17 0 0 1 25 30A22 22 0 0 1 68 27A18 18 0 0 1 70 63Z"),("l","M66 63H26A17 17 0 0 1 25 30A22 22 0 0 1 68 25C71 39 58 49 48 44C40 39 46 29 53 33M70 28A18 18 0 0 1 70 63H60"),("s",DROP(32,71)+DROP(56,71))],     # a cloud with the wind in it
    settings=[("t",Z(*[v for p in gearpts(48,48,42,32) for v in p])),("l",Z(*[v for p in gearpts(48,48,42,32) for v in p])+C(48,48,12))],    # a gear
    printers=[("t",R(28,8,40,40)+R(10,32,76,36,9)),("l","M28 32V8H68V32"+R(10,32,76,36,9)),("k",R(27,54,42,32)),("t","M27 54H69V86C62 80 55 80 48 86S34 92 27 86Z"),("l","M20 53H76M27 53V86C34 92 41 92 48 86S62 80 69 86V53M39 69H57")])     # the page comes out waving
SOLID=dict(film=R(3,28,90,54), edit=R(10,16,78,67), video=R(8,8,80,81,6))
def setZ(app, faces=True):
    f=lambda L,k=1:tone(app,L,k); ink=ok(.27,min(HUE[app][1],.1),HUE[app][0]); ground=f(.80,1.05)
    allp="".join(p for r,p in ART[app] if r in "ls"); solid="".join(p for r,p in ART[app] if r in "ts")+SOLID.get(app,"")
    out=""
    for w,c in ((35,f(.62,.9)),(32,"#ffffff"),(25,ground)): out+=line(allp,c,w)+(f'<path d="{solid}" fill="{c}" stroke="{c}" stroke-width="{w-8}" stroke-linejoin="round"/>' if solid else "")
    for r,p in ART[app]:
        if r=="t": out+=f'<path d="{p}" fill="{f(.94,.45) if faces else ground}"/>'
        if r=="k": out+=f'<path d="{p}" fill="{ground}" stroke="{f(.94,.45) if faces and app in("printers",) else ground}" stroke-width="{12 if app!="studio" else 6}" stroke-linejoin="round" stroke-linecap="round"/>'
        if r=="l": out+=line(p,ink,8)
        if r=="s": out+=f'<path d="{p}" fill="{ink}"/>'
        if r=="g": out+=f'<path d="{p}" fill="{f(.94,.45) if faces else ground}"/>'
        if r=="p": out+=line(p,ground,5.5)
    return f'<g transform="translate(48 48) scale({.76 if app in("write","film","pdf","studio","audio") else .79}) translate(-48 -48)">{out}</g>'
# for 32 px and below: fewer parts, all of them bigger, and a narrower margin
SMALL = dict(
    sheets=[("t",R(10,10,76,76,9)),("l",R(10,10,76,76,9)+"M10 36H86M37 36V86M37 61H86")],
    slides=[("t",R(8,10,80,56,8)),("l",R(8,10,80,56,8)+"M48 66V74M28 90L48 74L68 90"),("s","M48 22A16 16 0 1 0 64 38H48Z")],
    pdf=[("t","M56 7H26A8 8 0 0 0 18 15V81A8 8 0 0 0 26 89H70A8 8 0 0 0 78 81V29Z"),("l","M56 7H26A8 8 0 0 0 18 15V81A8 8 0 0 0 26 89H70A8 8 0 0 0 78 81V29Z"),("l","M34 50H62M34 69H54")],
    edit=[("l","M10 30V16H58V30M34 16V80M23 80H45"),("s",R(74,12,10,72,3))],
    studio=[("t",R(6,24,66,66,9)),("l","M36 24H15A9 9 0 0 0 6 33V81A9 9 0 0 0 15 90H63A9 9 0 0 0 72 81V60"),("s",R(20,60,16,16)+R(36,44,16,16)),("k",ART["studio"][3][1]),("s",ART["studio"][3][1])],
    film=[("s",R(3,26,40,56,6)+R(61,26,32,56,6)),("g",R(12,40,22,28,2)+R(70,40,14,28,2)),("l",P(52,14,52,90)),("s","M39 3H65V14L52 27L39 14Z")],
    encode=[("t",R(18,28,60,60)),("l","M10 88H86M18 88V28H78V88M48 8V28M32 8H64"),("s","M37 42V76L66 59Z")],
    weather=[("t","M26 63A17 17 0 0 1 25 30A22 22 0 0 1 68 27A18 18 0 0 1 70 63Z"),("l","M26 63A17 17 0 0 1 25 30A22 22 0 0 1 68 27A18 18 0 0 1 70 63Z"),("s",DROP(32,72)+DROP(62,72))],
    printers=[("t",R(28,8,40,40)+R(10,32,76,36,9)),("l","M28 32V8H68V32"+R(10,32,76,36,9)),("t",R(28,54,40,34)),("l",R(28,54,40,34))],
    photos=[("t",R(10,10,76,76,9)),("l",R(10,10,76,76,9)+"M10 74L34 46L54 72L66 60L86 78"),("s",C(62,33,9))],
    develop=[("t",C(48,48,38)),("l",C(48,48,38)+"".join(f"M{' '.join(n(v) for v in pol(48,48,17,a-90))}Q{' '.join(n(v) for v in pol(48,48,25,a-20))} {' '.join(n(v) for v in pol(48,48,38,a+25))}" for a in range(0,360,90)))])
def setZS(app, k=.84):
    f=lambda L,k=1:tone(app,L,k); ink=ok(.27,min(HUE[app][1],.1),HUE[app][0]); ground=f(.80,1.05); pale=f(.94,.45); art=SMALL.get(app,ART[app])
    allp="".join(p for r,p in art if r in "ls"); solid="".join(p for r,p in art if r in "ts")+{"edit":R(10,14,74,68),"film":R(3,26,90,56),"video":R(10,10,76,74,6)}.get(app,"")
    out=""
    for w,c in ((27,f(.62,.9)),(25,"#ffffff"),(18.5,ground)): out+=line(allp,c,w)+(f'<path d="{solid}" fill="{c}" stroke="{c}" stroke-width="{w-8}" stroke-linejoin="round"/>' if solid else "")
    for r,p in art:
        out+={"t":lambda: f'<path d="{p}" fill="{pale}"/>',"k":lambda: line(p,ground if app!="studio" else pale,10),"l":lambda: line(p,ink,9),"s":lambda: f'<path d="{p}" fill="{ink}"/>',"g":lambda: f'<path d="{p}" fill="{pale}"/>'}[r]()
    return f'<g transform="translate(48 48) scale({k if app not in ("film","write","audio","studio") else k-.045}) translate(-48 -48)">{out}</g>'
if __name__=="__main__":
    for a in APPS:
        open(f"{HERE}/svg/z-{a}.svg","w").write(svg(setZ(a)))
        open(f"{HERE}/svg/zs-{a}.svg","w").write(svg(setZS(a)))
