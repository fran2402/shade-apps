#!/usr/bin/env python3
"""Draws the 85 Shade app icon concepts (5 sets x 17 apps) as SVG in a 96 box: ./svg/<set>-<app>.svg"""
import math, os
HERE = os.path.dirname(os.path.abspath(__file__))
n = lambda v: f"{v:.2f}".rstrip("0").rstrip(".")

# ── color: one hue per app, every tone derived from it in OKLCH
HUE = dict(write=(255,.13), sheets=(150,.13), slides=(48,.15), pdf=(27,.16), edit=(95,.045),
           photos=(190,.10), develop=(72,.14), studio=(300,.15), video=(8,.16), film=(278,.14),
           audio=(168,.12), encode=(122,.14), files=(88,.14), organizer=(240,.12), weather=(222,.11),
           settings=(255,.022), printers=(205,.055))
APPS = list(HUE)
def ok(L, C, h):
    def lin(C):
        a, b = C*math.cos(math.radians(h)), C*math.sin(math.radians(h))
        l, m, s = (L+.3963377774*a+.2158037573*b)**3, (L-.1055613458*a-.0638541728*b)**3, (L-.0894841775*a-1.291485548*b)**3
        return (4.0767416621*l-3.3077115913*m+.2309699292*s, -1.2684380046*l+2.6097574011*m-.3413193965*s,
                -.0041960863*l-.7034186147*m+1.707614701*s)
    while C > 0 and not all(-1e-4 <= v <= 1.0001 for v in lin(C)): C -= .004
    f = lambda v: 12.92*v if v <= .0031308 else 1.055*v**(1/2.4)-.055
    return "#" + "".join(f"{round(255*min(1,max(0,f(max(0,v))))):02x}" for v in lin(max(C,0)))
def tone(app, L, k=1): h, c = HUE[app]; return ok(L, c*k, h)

# ── path helpers
def P(*a): return "M" + "L".join(f"{n(a[i])} {n(a[i+1])}" for i in range(0, len(a), 2))
def Z(*a): return P(*a) + "Z"
def R(x, y, w, h, r=0):
    if not r: return Z(x, y, x+w, y, x+w, y+h, x, y+h)
    q = f"A{n(r)} {n(r)} 0 0 1 "
    return (f"M{n(x+r)} {n(y)}H{n(x+w-r)}{q}{n(x+w)} {n(y+r)}V{n(y+h-r)}{q}{n(x+w-r)} {n(y+h)}"
            f"H{n(x+r)}{q}{n(x)} {n(y+h-r)}V{n(y+r)}{q}{n(x+r)} {n(y)}Z")
def C(x, y, r): return f"M{n(x-r)} {n(y)}A{n(r)} {n(r)} 0 1 1 {n(x+r)} {n(y)}A{n(r)} {n(r)} 0 1 1 {n(x-r)} {n(y)}Z"
def pol(cx, cy, r, d): a = math.radians(d); return cx+r*math.cos(a), cy+r*math.sin(a)
def wedge(cx, cy, r, a, b):
    x, y = pol(cx, cy, r, a); X, Y = pol(cx, cy, r, b)
    return f"M{n(cx)} {n(cy)}L{n(x)} {n(y)}A{r} {r} 0 {int((b-a)%360>180)} 1 {n(X)} {n(Y)}Z"
def gearpts(cx, cy, ro, ri, t=8, w=.27):
    out = []
    for i in range(t):
        m = 360/t*i - 90
        for r, d in ((ri, -.62), (ro, -.44), (ro, .44), (ri, .62)): out.append(pol(cx, cy, r, m + d*360/t*.62))
    return out
def rim(cx, cy, r, a, ro):      # where the side of the iris that ends at corner a meets the ring
    x, y = pol(0,0,r,a); u, v = math.cos(math.radians(a+60)), math.sin(math.radians(a+60)); b = x*u+y*v
    t = -b+math.sqrt(b*b-r*r+ro*ro); return cx+x+t*u, cy+y+t*v
def blade(cx, cy, r, a, ro, w):
    x, y = pol(cx,cy,r,a); X, Y = rim(cx,cy,r,a,ro); q = math.hypot(X-x,Y-y); u, v = -(Y-y)/q*w/2, (X-x)/q*w/2
    return Z(x+u,y+v,X+u,Y+v,X-u,Y-v,x-u,y-v)
def fill(d, c, extra=""): return f'<path d="{d}" fill="{c}" fill-rule="evenodd"{extra}/>'
def line(d, c, w=6, extra=""): return f'<path d="{d}" fill="none" stroke="{c}" stroke-width="{n(w)}" stroke-linecap="round" stroke-linejoin="round"{extra}/>'
def svg(body): return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 96 96" width="96" height="96">{body}</svg>\n'
CLOUD = "M28 70A15 15 0 0 1 27 40A20 20 0 0 1 65 34A18.2 18.2 0 0 1 68 70Z"

# ── A · Line: the marks the apps already use. Line, faint line, one solid accent
def setA(app):
    ink, dim, acc = "#e6dcd5", "#7d7067", "#edb792"
    L, F, S = {
    "write":   (P(66,42,66,28,54,16,24,16,24,80,42,80), P(36,34,46,34)+P(36,48,48,48), Z(52,80,54,68,74,48,84,58,64,78)),
    "sheets":  (R(16,18,64,60,5), P(16,38,80,38)+P(37,18,37,78)+P(16,58,80,58)+P(59,18,59,78), R(37,38,22,20)),
    "slides":  (R(16,22,64,42,5)+P(48,14,48,22)+P(48,64,48,72)+P(34,84,48,70,62,84), "", R(32,44,7,10,1)+R(44.5,38,7,16,1)+R(57,32,7,22,1)),
    "pdf":     (P(56,14,24,14,24,82,74,82,74,32,56,14)+P(56,14,56,32,74,32), P(36,68,56,68), R(34,44,30,12,2)),
    "edit":    (P(22,30,22,22,58,22,58,30)+P(40,22,40,74)+P(32,74,48,74), "", R(68,34,6,46,1)),
    "photos":  (R(14,20,68,56,5)+P(14,66,34,46,48,60,58,50,82,72), "", C(60,36,6.5)),
    "develop": (R(16,16,64,64,5)+"M20 76C42 70 40 28 76 20", P(37,16,37,80)+P(59,16,59,80), C(48,48,7.5)),
    "studio":  ("M20 72C20 36 40 24 48 24S76 36 76 72", P(20,24,76,24), R(41,17,14,14)+R(13,65,14,14)+R(69,65,14,14)+C(18,24,5)+C(78,24,5)),
    "video":   (R(14,18,68,46,5), P(14,78,82,78), Z(41,30,41,52,60,41)+C(42,78,7)),
    "film":    (R(14,28,34,14,3)+R(28,50,46,14,3)+R(14,72,22,10,3), P(56,35,82,35)+P(44,77,82,77), Z(49,10,63,10,63,18,58.5,23,58.5,86,53.5,86,53.5,23,49,18)),
    "audio":   (P(16,42,16,54)+P(28,32,28,64)+P(68,32,68,64)+P(80,42,80,54), P(16,82,80,82), R(42,16,12,54,2)),
    "encode":  (R(14,14,44,44,5)+P(68,40,82,40,82,82,40,82,40,68), "", Z(56,72,72,72,72,56)+"M43 38L48 33L70 55L65 60Z"),
    "files":   ("M19 20H36L44 30H77A5 5 0 0 1 82 35V73A5 5 0 0 1 77 78H19A5 5 0 0 1 14 73V25A5 5 0 0 1 19 20Z", P(14,44,82,44), R(28,56,24,9,2)),
    "organizer":(R(16,20,64,60,5)+P(32,12,32,26)+P(64,12,64,26), P(16,38,80,38), Z(31,58,37,52,45,60,59,46,65,52,45,72)),
    "weather": (CLOUD.replace("M28 70","M30 78").replace("15 15 0 0 1 27 40","14 14 0 0 1 30 50").replace("20 20 0 0 1 65 34","18.5 18.5 0 0 1 64 46").replace("18.2 18.2 0 0 1 68 70","16 16 0 0 1 66 78"), P(62,10,62,14)+P(82,30,86,30)+P(77,15,80,12), "M52 30A13 13 0 1 1 72 42A24 24 0 0 0 52 30Z"),
    "settings":(P(26,14,26,82)+P(48,14,48,82)+P(70,14,70,82), "", R(17,54,18,12,2)+R(39,26,18,12,2)+R(61,46,18,12,2)),
    "printers":(P(28,34,28,14,68,14,68,34)+"M28 66H14V39A5 5 0 0 1 19 34H77A5 5 0 0 1 82 39V66H68"+R(28,54,40,28,2), P(38,68,58,68), C(70,45,4.5)),
    }[app]
    b = fill(R(1.5,1.5,93,93,15), "#211c18") + f'<path d="{R(1.5,1.5,93,93,15)}" fill="none" stroke="#443b36" stroke-width="3"/>'
    g = (line(F, dim, 5) if F else "") + line(L, ink, 6) + fill(S, "#211c18", ' stroke="#211c18" stroke-width="7" stroke-linejoin="round"') + fill(S, acc)
    return b + f'<g transform="translate(48 48) scale(.86) translate(-48 -48)">{g}</g>'

# ── B · Half-Light: one silhouette, one slanted shadow edge; everything on it swaps tone as it crosses
def setB(app):
    lt, dk = tone(app,.85,.8), tone(app,.47,1)
    f, l = lambda d: ("f", d), lambda d, w=6: ("l", d, w)
    body, det = {
    "write":   ([Z(48,92,20,44,34,6,62,6,76,44)], [f(C(48,46,8)), l(P(48,50,48,79),5)]),
    "sheets":  ([Z(16,8,80,8,80,30,66,30,66,24,42,24,62,48,42,72,66,72,66,64,80,64,80,88,16,88,16,76,40,48,16,20)], []),
    "slides":  ([wedge(44,52,39,0,270), wedge(51,45,39,-90,0)], [f(Z(41.5,52,46.5,52,46.5,92,41.5,92)) if 0 else l(P(44,52,21.5,74.5),5)]),
    "pdf":     ([Z(6,20,30,14,45.5,22.6,50.5,22.6,66,14,90,20,90,82,66,76,50.5,84.6,45.5,84.6,30,76,6,82)], [f(R(45.5,22.6,5,62)), l(P(17,35,37,33)+P(17,49,37,47)+P(59,33,79,35)+P(59,47,79,49),6)]),
    "edit":    ([Z(10,10,86,10,86,36,72,36,72,26,58,26,58,74,70,74,70,88,26,88,26,74,38,74,38,26,24,26,24,36,10,36)], []),
    "photos":  ([R(6,24,84,60,9), Z(30,26,37,12,59,12,66,26)], [f(C(48,54,21)+C(48,54,12)), f(R(72,33,9,7,2))]),
    "develop": ([C(48,48,42)+Z(*[v for a in range(0,360,60) for v in pol(48,48,18,a)])], [f("".join(blade(48,48,18,a,41.4,4.5) for a in range(0,360,60)))]),
    "studio":  (["M62 6L90 34L56 62L34 40ZM30 44L52 66C52 84 34 92 6 90C16 82 12 74 14 62C15 52 22 45 30 44Z"], [l(P(46,28,68,50),5)]),
    "video":   ([R(6,12,84,58,8), R(28,78,40,8,3)], [f(Z(38,26,38,56,64,41))]),
    "film":    ([R(8,38,80,50,6), Z(6,22,82,4,86,20,10,38)], [f(Z(22,18,34,15.3,42,30.4,30,33.2)+Z(48,12,60,9.2,68,24.3,56,27)), l(P(22,56,74,56)+P(22,71,52,71),6)]),
    "audio":   ([R(32,5,32,54,16), "M16 42H25V45A23 23 0 0 0 71 45V42H80V45A32 32 0 0 1 53 76.5V83H66V92H30V83H43V76.5A32 32 0 0 1 16 45Z"], [l(P(41,24,55,24)+P(41,37,55,37),5)]),
    "encode":  ([Z(6,30,46,30,46,12,76,39,46,66,46,48,24,48,24,66,6,66), Z(90,66,50,66,50,84,20,57,20,57,50,84,50,90,50,84,90,84)], []),
    "files":   (["M6 22A8 8 0 0 1 14 14H34L44 25H82A8 8 0 0 1 90 33V76A8 8 0 0 1 82 84H14A8 8 0 0 1 6 76Z"], [f(R(6,39.5,84,5))]),
    "organizer":([R(5,18,86,62,8)], [l(P(9,24,48,54,87,24),6)]),
    "weather": (["M48 10A42 42 0 0 1 90 52Q83 44 76 52Q69 44 62 52Q55 44 48 52Q41 44 34 52Q27 44 20 52Q13 44 6 52A42 42 0 0 1 48 10Z", R(45,3,6,10,3), "M45 48H51V80A12 12 0 0 1 27 80V77H34V80A5.5 5.5 0 0 0 45 80Z"], [l("M48 14Q35 28 34 46M48 14Q61 28 62 46",4)]),
    "settings":([Z(*[v for p in gearpts(48,48,44,33) for v in p])], [f(C(48,48,14))]),
    "printers":([R(24,6,48,24,3), R(6,26,84,40,8), R(22,52,52,38,3)], [l(P(20,52,76,52),5), l(P(34,66,62,66)+P(34,78,52,78),5), f(C(76,39,4.5))]),
    }[app]
    if app == "encode":  # two arrows, each the other turned half round
        a = "M6 46V34A14 14 0 0 1 20 20H54V6L84 28L54 50V36H22V46Z"
        body, det = [a, "M90 50V62A14 14 0 0 1 76 76H42V90L12 68L42 46V60H74V50Z"], []
    def draw(s, d):
        o = "".join(fill(p, s) for p in body)
        return o + "".join(fill(e[1], d) if e[0]=="f" else line(e[1], d, e[2]) for e in det)
    return (f'<defs><clipPath id="s"><path d="M68 0H96V96H28Z"/></clipPath><clipPath id="l"><path d="M0 0H68.4L28.4 96H0Z"/></clipPath></defs>'
            + f'<g clip-path="url(#l)">{draw(lt, dk)}</g>' + f'<g clip-path="url(#s)">{draw(dk, lt)}</g>')

# ── C · Slats: the picture is cut into seven slats of a window shade, darker towards the sill
def setC(app):
    box = lambda x,y,X,Y: x<=X and True
    def inr(x,y,a,b,c,d): return a<=x<=c and b<=y<=d
    def f(x,y,r):   # r: slat 0..6, y: its middle (12, 24 … 84). 0 = shade, 1 = highlight
        if app=="write":
            a,b = [(28,88),(8,88),(8,72),None,(28,88),(8,80),(8,48)][r] or (0,-1); return 0 if a<=x<=b else (1 if r==6 and 54<=x<=64 else None)
        if app=="sheets":
            if not 8<=x<=88: return None
            c = 0 if x<30 else 1 if x<60 else 2
            if x in (30,30.5,31,31.5,32,32.5,33,60,60.5,61,61.5,62,62.5,63): return None
            return 1 if (r==0 or (c==1 and r==3)) else 0
        if app=="slides":
            if r<5: return (1 if (r==3 and 24<=x<=36) or (r in (2,3) and 42<=x<=54) or (r in (1,2,3) and 60<=x<=72) else 0) if 6<=x<=90 else None
            return 0 if (r==5 and 42<=x<=54) or (r==6 and 26<=x<=70) else None
        if app=="pdf":
            if 14<=x<=22: return 0
            return (1 if r<4 and 56<=x<=68 else 0) if 26<=x<=82 else None
        if app=="edit": return 0 if (r in (0,6) and (24<=x<=44 or 52<=x<=72)) or (0<r<6 and 42<=x<=54) else None
        if app=="photos":
            if (x-72)**2+(y-24)**2<=14**2: return 1
            return 0 if (abs(x-38)<=(y-20)*.62 and y>30) or (y>54 and abs(x-68)<=(y-44)*.6) else None
        if app=="develop":
            if (x-48)**2+(y-48)**2>42**2: return None
            return 1 if x<48 else 0
        if app=="studio":
            c = (x-36)**2+(y-40)**2<=30**2; s = inr(x,y,40,42,90,90)
            return 1 if c and s else 0 if c or s else None
        if app=="video": return 0 if 16<=x<=16+[14,38,60,72,60,38,14][r] else None
        if app=="film":
            if not 12<=x<=84: return None
            if x<24 or x>72: return 0 if r%2==0 else None
            return None if 24<=x<28 or 68<x<=72 else (1 if r in (2,3,4) else 0)
        if app=="audio":
            w=[8,22,14,40,28,16,6][r]; return (1 if r==3 else 0) if abs(x-48)<=w else None
        if app=="encode": 
            u,d=[5,12,19,6,6,6,0][r],[0,6,6,6,19,12,5][r]
            return 0 if u and abs(x-27)<=u else 1 if d and abs(x-69)<=d else None
        if app=="files":
            k=[0,16,16,32,32,16,0][r]+6; e=[70,78,62,90,80,72,56][r]
            return 1 if k<=x<=k+10 else 0 if k+14<=x<=e else None
        if app=="organizer":
            if r==0: return 0 if 22<=x<=32 or 64<=x<=74 else None
            if r==1: return 1 if 8<=x<=88 else None
            if not 8<=x<=88: return None
            for a in (24.5,45.5,66.5):
                if a<=x<=a+4: return None
            return None if (r==2 and x<45) or (r==6 and x>50) else (1 if r==4 and 50<=x<=66 else 0)
        if app=="weather":
            if r<4: return 1 if abs(x-48)<=[14,25,31,33][r] else None
            return 0 if any(a<=x<=b for a,b in ([(4,92)],[(14,38),(46,76)],[(34,62)])[r-4]) else None
        if app=="settings":
            if r in (0,2,4,6): return None
        if app=="printers":
            if r<2: return 1 if 28<=x<=68 else None
            if r in (2,3): return None if r==3 and 74<=x<=79 else 0 if 8<=x<=88 else None
            if r==4: return 1 if 28<=x<=68 else 0 if (8<=x<=23 or 73<=x<=88) else None
            return 1 if 28<=x<=68 else None
    out=""
    L=[.86,.81,.76,.70,.64,.58,.52]
    if app=="settings":      # three sliders: the slat is the track, a tall knob rides on it
        for y,k,i in ((12,62,0),(42,26,2),(72,48,4)):
            out+=fill(R(8,y+2,k-12,8,1.5),tone(app,L[i],2.2))+fill(R(k+12,y+2,80-k-4,8,1.5),tone(app,L[i]-.28,2.2))+fill(R(k-8,y-6,16,24,2),tone(app,.93,2.2))
        return out
    for r in range(7):
        y=12+12*r; runs=[]
        for i in range(193):
            x=i/2; t=f(x,y,r)
            if t is None: runs.append(None)
            elif runs and runs[-1] and runs[-1][2]==t: runs[-1][1]=x
            else: runs.append([x,x,t])
        runs=[q for q in runs if q and q[1]-q[0]>=3]
        for i,(a,b,t) in enumerate(runs):
            if i and a-runs[i-1][1]<2: a+=3
            if b-a<3: continue
            out+=fill(R(a,y-4,b-a,8,1.5), tone(app,min(.95,L[r]+.17),.5) if t else tone(app,L[r]-.06,1.1))
    return out

# ── D · Solids: small objects on a desk, one light from above. Top lit, left in half shade, right in shade
def setD(app):
    faces=[]
    prj=lambda x,y,z:((x-y)*.8660254,(x+y)*.5-z)
    def face(p3,L,k=1): faces.append(([prj(*p) for p in p3],L,k))
    def light(nx,ny,nz):
        return .88*nz + (.44*max(nx,0)**2+.65*max(ny,0)**2 if nz<.5 else 0) or .5
    def ext(pts,ax,base,d,dl=0,k=1,capL=None,holes=False):
        """pts on the plane facing the viewer along ax, pushed back by d from base+d to base"""
        m={"z":lambda u,v,w:(u,v,w),"x":lambda u,v,w:(w,-u,v),"y":lambda u,v,w:(u,w,v)}[ax]
        A=sum(pts[i][0]*pts[(i+1)%len(pts)][1]-pts[(i+1)%len(pts)][0]*pts[i][1] for i in range(len(pts)))
        sides=[]
        for i,(u,v) in enumerate(pts):
            U,V=pts[(i+1)%len(pts)]; q=math.hypot(U-u,V-v)
            if q<1e-6: continue
            nu,nv=(V-v)/q,-(U-u)/q
            if A<0: nu,nv=-nu,-nv
            N=m(nu,nv,0)
            if sum(N)<=1e-6: continue
            if ax=="z": L=.44+(.65-.44)*max(0,min(1,(N[1]-N[0]+1)/2))
            else: L=.88*max(N[2],0)**2+.44*max(N[0],0)**2+.65*max(N[1],0)**2; L=max(L,.42)
            a,b,c,e=m(u,v,base),m(U,V,base),m(U,V,base+d),m(u,v,base+d)
            sides.append((sum(a)+sum(b),[a,b,c,e],L+dl))
        for _,q,L in sorted(sides,key=lambda s:s[0]): face(q,min(.96,L),k)
        face([m(u,v,base+d) for u,v in pts],min(.96,(capL if capL else {"z":.88,"x":.44,"y":.65}[ax])+dl),k)
    def box(x,y,z,w,d,h,dl=0,k=1): ext([(x,y),(x+w,y),(x+w,y+d),(x,y+d)],"z",z,h,dl,k)
    rc=lambda u,v,w,h:[(u,v),(u+w,v),(u+w,v+h),(u,v+h)]
    def flat(pts,ax,at,L,k=1):
        m={"z":lambda u,v:(u,v,at),"x":lambda u,v:(at,-u,v),"y":lambda u,v:(u,at,v)}[ax]; face([m(*p) for p in pts],L,k)
    cir=lambda x,y,r,s=120:[pol(x,y,r,360/s*i) for i in range(s)]
    if app=="write":      # a pad and its text
        box(0,0,-8,44,58,5,-.12); [box(0,0,-3+i*4.5,44,58,3.5,.06-.05*(2-i),.35) for i in range(3)]; 
        for i,w in enumerate((30,22,30,14)): flat(rc(7,10+i*11,w,5),"z",9.5,.45)
    elif app=="sheets":   # columns on a grid
        box(0,0,0,54,54,5,.06,.35)
        for i in (18,36): flat(rc(i-.8,0,1.6,54),"z",5,.62,.7); flat(rc(0,i-.8,54,1.6),"z",5,.62,.7)
        for x,y,h in ((3,3,44),(21,3,26),(3,21,30),(39,3,12),(21,21,18),(3,39,14)): box(x,y,5,12,12,h)
    elif app=="slides":   # three slides standing in order
        for i in range(3): ext(rc(0,0,56,38),"y",i*17,5,.04 if i==2 else -.04)
        flat(rc(8,24,26,6),"y",39,.95,.4); flat(rc(8,8,9,10),"y",39,.44); flat(rc(21,8,9,15 if 0 else 6),"y",39,.44); flat(rc(34,8,9,13),"y",39,.44)
    elif app=="pdf":      # a closed book with a ribbon
        box(0,0,0,44,60,4); box(0,0,4,41,57,11,.06,.25); box(0,0,15,44,60,4)
        flat(rc(8,10,28,12),"z",19,.95,.35); flat(rc(30,60-.01,6,0.01),"z",15,.9); ext([(28,0),(35,0),(35,-0.1),(28,-.1)],"y",60,.2)
        flat([(27,14),(35,14),(35,0),(31,4),(27,0)],"y",60.2,.93,.4)
    elif app=="edit":     # a keycap with its letter
        b=[(0,0,0),(52,0,0),(52,52,0),(0,52,0)]; t=[(7,5,26),(45,5,26),(45,43,26),(7,43,26)]
        face([b[1],b[2],t[2],t[1]],.44); face([b[2],b[3],t[3],t[2]],.65); face(t,.9)
        flat([(14,11),(38,11),(38,18),(30,18),(30,37),(22,37),(22,18),(14,18)],"z",26,.36)
    elif app=="photos":   # framed picture
        ext(rc(0,0,62,50),"y",0,9); flat(rc(6,6,50,38),"y",9,.93,.35)
        flat([(6,6),(6,16),(22,32),(35,17),(42,24),(56,10),(56,6)],"y",9,.42); flat(cir(44,34,4.6),"y",9,.70)
    elif app=="develop":  # a lens standing on its mount
        ext(cir(0,0,30),"z",0,10,-.1); ext(cir(0,0,26),"z",10,16); ext(cir(0,0,30),"z",26,8)
        flat(cir(0,0,24),"z",34,.40); flat(cir(0,0,16),"z",34,.62); flat(cir(0,0,9),"z",34,.28); flat(cir(-9,-3,3.6),"z",34,.96,.3)
    elif app=="studio":   # layers held above one another
        for i,s in enumerate((-.14,0,.05)): box(0,0,i*19,56,56,5,s)
        flat(cir(20,20,12),"z",43,.45); flat(rc(28,28,19,19),"z",43,.62)
    elif app=="video":    # the play triangle as a block
        ext([(30,-30),(-18-38,18-38),(-18+38,18+38)],"z",0,20,-.02)
    elif app=="film":     # clapperboard
        ext(rc(0,0,62,36),"y",0,8); 
        for i in range(2): flat(rc(7,8+i*12,[24,48][i],5),"y",8,.93,.4)
        a=math.radians(17); rot=lambda u,v:(u*math.cos(a)-v*math.sin(a),38+u*math.sin(a)+v*math.cos(a))
        ext([rot(0,0),rot(62,0),rot(62,11),rot(0,11)],"y",0,8,.06)
        for i in range(3): flat([rot(8+i*19,0),rot(17+i*19,0),rot(12+i*19,11),rot(3+i*19,11)],"y",8,.34)
    elif app=="audio":    # a loudspeaker
        box(0,0,0,38,34,64); flat(cir(19,20,14),"y",34,.36); flat(cir(19,20,8),"y",34,.88,.7); flat(cir(19,20,3),"y",34,.36)
        flat(cir(19,49,7.5),"y",34,.36); flat(cir(19,49,3),"y",34,.88,.7)
    elif app=="encode":   # the large file and the small one
        box(0,0,0,38,38,38); box(48,18,0,20,20,20,.05); 
        flat([(9,14),(20,14),(20,8),(31,19),(20,30),(20,24),(9,24)],"y",38,.93,.4)
    elif app=="files":    # an open drawer
        box(0,0,0,48,36,56); flat(rc(4,31,40,21),"y",36,.52); flat(rc(17,40,14,4),"y",36,.93,.4)
        box(4,36,4,40,22,2,-.2)
        flat(rc(-55,6,19,20),"x",44,.4)
        for i in range(3): ext([(8,6),(40,6),(40,25),(30 if i%2 else 22,25),(28 if i%2 else 20,30),(10 if i%2==0 else 18,30),(8 if i%2==0 else 16,25),(8,25)],"y",38+i*6,1.5,.2,.4)
        ext(rc(4,4,40,21),"y",56,4); ext(rc(4,4,20,21) and [(-60,4),(-36,4),(-36,20),(-60,20)],"x",43,1.5); flat(rc(17,13,14,4),"y",60,.93,.4)
    elif app=="organizer":# a desk calendar
        ext(rc(0,0,58,54),"y",0,13); flat(rc(0,41,58,13),"y",13,.45)
        for x in (13,41): ext(rc(x,49,5,11),"y",9,6,.2,.4)
        for i in range(3):
            for j in range(4):
                if (i,j) not in ((0,0),(2,3)): flat(rc(6+j*12.3,28-i*11.5,8.6,8),"y",13,.42 if (i,j)==(1,2) else .92,1 if (i,j)==(1,2) else .4)
    elif app=="weather":  # a block of cloud, its rain
        for x,y,h in ((8,8,16),(26,4,20),(46,10,10)): box(x,y,-22,3.5,3.5,h,-.14)
        for x,y,h in ((12,24,14),(34,24,16),(54,26,12)): box(x,y,-20,3.5,3.5,h,-.14)
        ext([(0,0),(66,0),(70,4),(70,16),(66,20),(58,20),(58,28),(54,32),(48,32),(48,40),(44,44),(26,44),(22,40),(22,30),(12,30),(8,26),(8,20),(4,20),(0,16),(-4,12),(-4,4)],"y",0,32,.06)
    elif app=="settings": # a mixer with three faders
        box(0,0,0,58,58,12)
        for i,k in enumerate((34,12,26)):
            x=7+i*17; flat(rc(x+3.5,6,3,46),"z",12,.38); box(x,k,12,10,11,10,.07,.4)
    elif app=="printers":
        ext(rc(12,30,34,30),"y",6,2,.28,.4); box(0,0,0,58,40,30); flat(rc(8,8,42,9),"y",40,.33)
        flat([(12,40),(46,40),(46,62),(12,62)],"z",9,.95,.35); face([(46,40,9),(46,62,9),(46,62,7),(46,40,7)],.5); face([(12,62,9),(46,62,9),(46,62,7),(12,62,7)],.7)
        flat(rc(18,47,20,3),"z",9,.55); flat(rc(18,53,14,3),"z",9,.55); flat(cir(48,24,2.4),"y",40,.93,.4)
    xs=[p[0] for q in faces for p in q[0]]; ys=[p[1] for q in faces for p in q[0]]
    s=min(88/(max(xs)-min(xs)),88/(max(ys)-min(ys))); ox=48-s*(max(xs)+min(xs))/2; oy=48-s*(max(ys)+min(ys))/2
    out=""
    for q,L,k in faces:
        c=tone(app,L,k); out+=f'<path d="{Z(*[v for x,y in q for v in (x*s+ox,y*s+oy)])}" fill="{c}" stroke="{c}" stroke-width=".35" stroke-linejoin="round"/>'
    return out

# ── E · Close-Up: a tile filled by one detail of the subject, seen so near that it runs off the edges
def setE(app):
    bg, mid, pale, ink = tone(app,.60,1.15), tone(app,.44,1), tone(app,.92,.45), tone(app,.27,.7)
    F=lambda d,c:fill(d,c); S=lambda d,c,w:line(d,c,w)
    body={
    "write":   lambda:S("M-6 80C10 66 18 92 34 74",pale,7)+F(Z(34,74,42,44,86,0,110,24,66,68),pale)+F(Z(42,44,86,0,94,8,49,52)+Z(60,62,104,18,110,24,66,68),mid)+F(Z(34,74,37.5,61,47,70.5),ink),
    "sheets":  lambda:F(R(-4,-4,34,104)+R(-4,-4,104,28),mid)+S(P(30,-4,30,100)+P(-4,24,100,24)+P(-4,64,100,64)+P(82,-4,82,100),pale,3)+F(R(30,24,52,40),pale)+F(R(74,56,16,16,2),ink)+S(P(42,44,62,44),bg,8),
    "slides":  lambda:F(R(20,22,90,90,5),mid)+F(R(8,34,90,90,5),pale)+F(R(22,72,14,40),bg)+F(R(44,56,14,50),mid)+F(R(66,46,14,60),ink),
    "pdf":     lambda:S(P(12,20,100,20)+P(12,76,70,76),mid,9)+F(Z(-4,38,64,38,64,60,-4,60),pale)+S(P(12,49,54,49),ink,9)+F(Z(64,38,78,34,78,64,64,60),ink)+F(R(78,28,40,42),pale),
    "edit":    lambda:F("M50 34H66V84H50V78A22 24 0 1 1 50 40ZM36 48A11 11.5 0 1 0 36 71A11 11.5 0 1 0 36 48Z",pale)+F(R(78,10,7,76),ink),
    "photos":  lambda:F(C(70,28,15),pale)+F(Z(-10,100,30,32,74,100),mid)+F(Z(30,32,43.5,53,35,49,28,57,18,52.5),pale)+F(Z(34,100,72,56,110,100),ink),
    "develop": lambda:"".join(F(Z(*pol(56,56,23,a),*rim(56,56,23,a,150),*pol(56,56,190,a+75),*rim(56,56,23,a+60,150),*pol(56,56,23,a+60)),tone(app,[.50,.62,.74,.93,.80,.64][i],[1,1,1,.45,.9,1][i])) for i,a in enumerate(range(0,360,60)))+F(Z(*[v for a in range(0,360,60) for v in pol(56,56,23.3,a)]),tone(app,.2,.5)),
    "studio":  lambda:F("M-6 102C4 40 40 34 100 34V102Z",mid)+S("M-6 102C4 40 40 34 100 34",pale,7)+S(P(4,8,74,60),ink,4)+F(R(27,22,24,24,2),pale)+F(R(33,28,12,12),ink)+F(C(6,9,7)+C(74,60,7),ink),
    "video":   lambda:F(Z(26,-8,26,72,92,32),pale)+F(R(0,78,96,8),mid)+F(R(0,78,58,8),pale)+F(C(58,82,10),ink),
    "film":    lambda:f'<g transform="rotate(-18 48 48)">{F(R(-20,14,140,68),ink)}{F(R(-20,30,58,36,2),pale)}{F(R(44,30,70,36,2),bg)}'+"".join(F(R(x,18.5,8,7,1.5)+R(x,70.5,8,7,1.5),pale) for x in range(-12,110,15))+F(R(39.5,-20,3,140),pale)+"</g>",
    "audio":   lambda:S("M-6 48C6 -4 18 -4 28 48S50 100 60 48S82 -4 102 48",mid,24)+S("M-6 48C6 -4 18 -4 28 48S50 100 60 48S82 -4 102 48",pale,8),
    "encode":  lambda:F(R(0,0,96,96),mid)+F(R(-10,22,84,84,5),bg)+F(R(-10,46,60,60,5),pale)+F(R(-10,68,38,38,5),ink),
    "files":   lambda:F("M-4 14H30L40 26H100V100H-4Z",mid)+F("M-4 34H48L58 46H100V100H-4Z",pale)+F("M-4 58H66L76 70H100V100H-4Z",ink),
    "organizer":lambda:F(R(0,0,96,96),pale)+F(Z(-4,100,-4,30,40,58,56,58,100,30,100,100),bg)+F("M-6 -6H102L56 55Q48 64 40 55Z",mid)+F(C(48,52,13),ink),
    "weather": lambda:F(C(86,10,52),mid)+F(C(86,10,36),pale)+S(P(16,46,6,66)+P(38,52,22,84)+P(60,62,50,82)+P(80,66,68,90),pale,7),
    "settings":lambda:F(R(-30,20,112,56,28),mid)+F(C(54,48,34),ink)+F(C(54,48,27),pale)+S(P(54,48,54,30),ink,7),
    "printers":lambda:F(R(0,0,96,40),mid)+F(R(14,34,68,70),pale)+F(R(0,0,96,30),ink)+F(R(0,30,96,7),mid)+F(C(36,56,10),"#1fb6d1")+F(C(60,56,10),"#e0468f")+F(C(36,80,10),"#f0c02c")+F(C(60,80,10),ink),
    }[app]()
    return f'<defs><clipPath id="t"><path d="{R(0,0,96,96,16)}"/></clipPath></defs><g clip-path="url(#t)">{F(R(0,0,96,96),bg)}{body}</g>'

if __name__=="__main__":
    os.makedirs(HERE+"/svg",exist_ok=True)
    for s,f in dict(a=setA,b=setB,c=setC,d=setD,e=setE).items():
        for app in APPS: open(f"{HERE}/svg/{s}-{app}.svg","w").write(svg(f(app)))
