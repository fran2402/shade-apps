#!/usr/bin/env python3
"""Groove (set P): One Line + Relief + Close-Up. ./svg/p-<app>.svg, and ./svg/ps-<app>.svg for 24 px and below.
A line of one weight, near enough to leave the tile, but never so near that the object is lost."""
from make import *
def iris(cx, cy, r):
    v=lambda a:pol(cx,cy,r,a); o=lambda a:rim(cx,cy,r,a,120); d=[*o(0)]
    for a in range(0,-360,-60): d+=[*v(a),*v(a-60),*o(a-60)]
    return P(*d)
LINE = dict(
    write="M92 -16L34 42L25 67L50 58L108 0M-12 83H108",
    sheets="M76 -12V75H-12M-12 24H76M-12 50H76M32 -12V75",
    slides="M12 14H84V62H12ZM48 62V74M22 100L48 74L74 100M26 48L40 36L52 44L70 28",
    pdf="M108 18C82 10 62 14 48 28C34 14 14 10 -12 18V74C14 66 34 70 48 84V28V84C62 70 82 66 108 74",
    edit="M10 34V18H50V34M30 18V78M21 78H39M66 10V86",
    photos="M-12 88L30 32L54 66L66 52L125 122V24H101A18 18 0 1 0 65 24A18 18 0 1 0 101 24",
    develop="M17 17H79V79H17ZM17 79L79 17M27 36H43M35 28V44M53 64H67",
    studio="M8 108C8 68 20 46 38 33M58 33C76 46 88 68 88 108M38 14H58V34H38ZM38 24H16M58 24H80M16 24A4 4 0 1 0 8 24A4 4 0 1 0 16 24M88 24A4 4 0 1 0 80 24A4 4 0 1 0 88 24",
    video="M28 12V68L76 40ZM-12 85H108",
    film="M12 110V54H110H12L6 30L37 21.5L48 44.5L37 21.5L69 13L80 36L69 13L112 1V27L12 54",
    audio="M-12 48C4 48 4 24 17 24S30 78 44 78S56 12 69 12S80 62 92 62S100 48 110 48",
    encode="M13 39A36 36 0 0 1 82 36M82 18V36H65M83 57A36 36 0 0 1 14 60M14 78V60H31M39 35V61L61 48Z",
    files="M14 110V20H38L50 34H82V110V58H14",
    organizer="M14 26H82V80H14ZM14 35L48 60L82 35M31 12V26M65 12V26",
    weather="M12 125L26 78L12 125H40L54 78L40 125H68L82 78L68 125H130V57H28A18 18 0 0 1 27 21A26 26 0 0 1 74 17A22 22 0 0 1 114 24",
    settings="M-12 30H22A13 13 0 0 1 48 30A13 13 0 0 1 22 30A13 13 0 0 1 48 30H126V68H74A13 13 0 0 1 48 68A13 13 0 0 1 74 68A13 13 0 0 0 48 68H-12",
    printers="M30 -12V30H66V-12V30H84V64H66V84H30V51H66V64V51H30V64H12V30H30")
# the inside of the object: no contour runs through it, and Fields fills it and nothing else
BODY = dict(write=Z(92,-16,34,42,25,67,50,58,108,0), sheets=Z(-12,-12,76,-12,76,75,-12,75), slides=R(12,14,72,48)+Z(48,74,22,100,74,100), edit=R(10,18,54,60),
    pdf="M108 18C82 10 62 14 48 28C34 14 14 10 -12 18V74C14 66 34 70 48 84C62 70 82 66 108 74Z",
    photos=Z(-12,88,30,32,54,66,66,52,125,122,-12,122)+C(83,24,18), develop=R(17,17,62,62),
    studio="M8 108C8 68 20 46 38 33V14H58V33C76 46 88 68 88 108Z", video=Z(28,12,76,40,28,68), film=Z(12,110,12,54,6,30,112,1,112,110),
    encode=C(48,48,36), files=Z(14,110,14,20,38,20,50,34,82,34,82,110), organizer=R(14,26,68,54),
    weather="M130 57H28A18 18 0 0 1 27 21A26 26 0 0 1 74 17A22 22 0 0 1 114 24H130Z", settings=C(35,30,13)+C(61,68,13),
    printers=Z(30,-12,66,-12,66,30,84,30,84,64,66,64,66,84,30,84,30,64,12,64,12,30,30,30))
body=lambda app,c: f'<path d="{BODY[app]}" fill="{c}"/>' if app in BODY else ""
TILE = f'<defs><clipPath id="t"><path d="{R(0,0,96,96,16)}"/></clipPath></defs><g clip-path="url(#t)">'
def groove(app, small=False):       # P: the line, and thin contour lines around it. no shadows
    d=LINE[app]; f=lambda L,k=1:tone(app,L,k); base=f(.50,1.15)
    out=fill(R(0,0,96,96),base)
    for w,L,t in (((30,.62,4),) if small else ((62,.58,1.5),(44,.63,1.6),(26,.69,1.7))): out+=line(d,f(L),w)+line(d,base,w-2*t)
    return TILE+out+body(app,base)+line(d,f(.97,.3),11 if small else 9)+"</g>"
def steps(app):                     # PF: the same contours as flat steps of color
    d=LINE[app]; f=lambda L,k=1:tone(app,L,k)
    return TILE+fill(R(0,0,96,96),f(.70,1.15))+line(d,f(.59,1.15),46)+line(d,f(.48,1.1),32)+line(d,f(.37,.95),19)+body(app,f(.37,.95))+line(d,f(.95,.45),9)+"</g>"
if __name__=="__main__":
    for a in APPS:
        for s,b in (("p",groove(a)),("ps",groove(a,True)),("pf",steps(a))): open(f"{HERE}/svg/{s}-{a}.svg","w").write(svg(b))
