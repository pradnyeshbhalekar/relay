"""Orbit, redrawn flat: no gradients, glows or shadows. Gaps are real cut-outs, so one drawing works in any colour."""
import math, pathlib, re
here = pathlib.Path(__file__).parent
INK, CREAM, RED, BLUE, YELLOW, WHITE = "#16181D", "#F3EBDC", "#F0482E", "#2456E6", "#FFC233", "#FFFFFF"

def orbit(planet, ring, moon, r=20, rx=37, ry=12, w=6, gap=3, tilt=-24, at=32, mr=8, texture="", c=(50,50)):
    """The ring passes behind the planet, then in front of it. The moon sits on the ring at the angle `at`."""
    x, y = c; mx, my = x + rx*math.cos(math.radians(at)), y + ry*math.sin(math.radians(at))
    back, front = f"M{x-rx} {y}A{rx} {ry} 0 0 1 {x+rx} {y}", f"M{x-rx} {y}A{rx} {ry} 0 0 0 {x+rx} {y}"
    hole = f'<circle cx="{mx:.2f}" cy="{my:.2f}" r="{mr+gap}" fill="#000"/>'
    full = '<rect x="-60" y="-60" width="220" height="220" fill="#fff"/>'
    m = lambda i, inner: f'<mask id="{i}" maskUnits="userSpaceOnUse" x="-60" y="-60" width="220" height="220">{full}{inner}</mask>'
    return (f'<g transform="rotate({tilt} {x} {y})">{m("a", f"""<path d="{front}" fill="none" stroke="#000" stroke-width="{w+2*gap}"/>""" + hole)}{m("b", f"""<circle cx="{x}" cy="{y}" r="{r+gap}" fill="#000"/>""" + hole)}{m("d", hole)}'
        f'<g mask="url(#a)"><circle cx="{x}" cy="{y}" r="{r}" fill="{planet}"/>{texture}</g>'
        f'<path d="{back}" fill="none" stroke="{ring}" stroke-width="{w}" stroke-linecap="round" mask="url(#b)"/><path d="{front}" fill="none" stroke="{ring}" stroke-width="{w}" stroke-linecap="round" mask="url(#d)"/>'
        f'<circle cx="{mx:.2f}" cy="{my:.2f}" r="{mr}" fill="{moon}"/></g>')

def cutout(p, r, m, flat): return orbit(p, r, m, r=21, rx=38, ry=12, w=6.5, gap=3)
def close(p, r, m, flat):
    if flat: return orbit(p, r, m, r=24, rx=37, ry=11, w=7, gap=3.5, mr=8.5, at=28)
    return orbit(p, r, m, r=38, rx=66, ry=19, w=9, gap=4, tilt=-24, at=62, mr=11.5, c=(41,59))
def stripes(p, r, m, flat):
    bands = "" if flat else f'<clipPath id="k"><circle cx="50" cy="50" r="22"/></clipPath><g clip-path="url(#k)" fill="{m}"><rect x="20" y="33" width="60" height="4.500"/><rect x="20" y="41" width="60" height="3"/><rect x="20" y="63.500" width="60" height="5"/></g>'
    return orbit(p, r, m, r=22, rx=38, ry=11, w=5.500, gap=2.600, texture=bands)
def paper(p, r, m, flat):
    # Cut by hand, so nothing is a perfect circle.
    planet = "M49 27C61 25 72 35 73 47C74 61 64 73 51 73.500C38 74 27 65 27 51C26.500 38 36 28.500 49 27Z"
    front = "M17 63C13 70 27 70 45 64C66 57 87 43 86 35C85.500 30 78 30 71 32L73 37C77 36 79.500 36.500 79 38C77 44 61 53 44 58.500C31 62.500 24 63 23 61.500Z"
    return f'<mask id="a"><rect width="100" height="100" fill="#fff"/><path d="{front}" fill="#000" stroke="#000" stroke-width="5" stroke-linejoin="round"/><path d="M69 52L83 50L87 62L77 71L66 64Z" fill="#000" stroke="#000" stroke-width="5"/></mask><path d="{planet}" fill="{p}" mask="url(#a)"/><path d="{front}" fill="{r}"/><path d="M69 54L80 51.500L86 60L79 69.500L68 65Z" fill="{m}"/>'
def big(p, r, m, flat):
    # Only two shapes: a planet with its ring as an empty band, and the moon in it.
    x, y = 50, 50
    return (f'<g transform="rotate(-24 50 50)"><mask id="a" maskUnits="userSpaceOnUse" x="-20" y="-20" width="140" height="140"><rect x="-20" y="-20" width="140" height="140" fill="#fff"/><path d="M8 44A42 17 0 0 0 92 44" fill="none" stroke="#000" stroke-width="8.500"/></mask>'
        f'<circle cx="50" cy="50" r="31" fill="{p}" mask="url(#a)"/><circle cx="66" cy="59.500" r="8.500" fill="{m}" stroke="{"none"}"/></g>')
options = [
 ("1","cutout","Cut-out","Three flat colours with clean gaps",CREAM,(INK,INK,RED),cutout),
 ("2","blue","Cut-out in blue","Number 1 in the apps' own colour",BLUE,(WHITE,WHITE,YELLOW),cutout),
 ("3","close","Close up","The planet runs off the edge",RED,(CREAM,INK,YELLOW),close),
 ("4","stripes","Striped","Like an old space programme badge",INK,(CREAM,CREAM,RED),stripes),
 ("5","paper","Paper","Cut by hand, so a little uneven",YELLOW,(BLUE,INK,RED),paper),
 ("6","band","Band","Two shapes, and the ring is a gap",BLUE,(CREAM,CREAM,RED),big),
]
n = 0
def svg(o, shape):
    global n; n += 1
    _, key, _, _, tile, colours, draw = o
    if shape == "bar": body, box = draw("#000","#000","#000",True), "9 9 82 82"
    else:
        cut = '<rect width="100" height="100" rx="22.500"' if shape == "mac" else '<circle cx="50" cy="50" r="50"'
        k = 1 if shape == "mac" or key == "close" else .82
        body = f'<clipPath id="tile">{cut}/></clipPath>{cut} fill="{tile}"/><g clip-path="url(#tile)"><g transform="translate(50 50) scale({k*(1 if key=="close" else .92)}) translate(-50 -50)">{draw(*colours,False)}</g></g>'; box = "0 0 100 100"
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{box}">' + re.sub(r'(\bid="|url\(#)(\w+)', rf'\g<1>\g<2>-{key}-{n}', body) + '</svg>'
cards = ""
for o in options:
    for s in ("mac","android","bar"): (here/f"orbit-{o[1]}-{s}.svg").write_text(svg(o,s))
    bar = lambda: svg(o,"bar").replace('fill="#000"/><g mask','fill="#000"/><g mask')
    # Black in a mask means "cut away", so only the drawing itself is recoloured, by inverting it.
    cards += f'<section><div class="big">{svg(o,"mac")}</div><h2>{o[0]}. {o[2]}</h2><p>{o[3]}</p><div class="row"><i style="width:84px">{svg(o,"android")}</i><i style="width:52px">{svg(o,"mac")}</i><i style="width:26px">{svg(o,"mac")}</i></div><div class="bar"><span>{bar()}</span><span class="d">{bar()}</span></div></section>'
(here/"orbit.html").write_text(f'''<!doctype html><meta charset="utf-8"><title>Orbit options</title><style>
body{{margin:0;padding:32px;background:#e4e4e1;font:15px -apple-system,sans-serif;color:#16181d}}main{{display:grid;grid-template-columns:repeat(3,1fr);gap:20px}}section{{background:#fff;border-radius:14px;padding:28px 18px 20px;text-align:center}}
.big svg{{width:220px;display:block;margin:0 auto 18px}}h2{{font-size:20px;margin:0 0 4px}}p{{margin:0 0 12px;color:#5a5d66}}.row{{display:flex;justify-content:center;align-items:center;gap:20px;height:92px}}i svg{{display:block;width:100%}}
.bar{{display:flex;margin-top:12px;border-radius:9px;overflow:hidden;border:1px solid #dcdcd8}}.bar span{{flex:1;padding:8px;background:#f6f6f4}}.bar .d{{background:#23252b}}.bar .d svg{{filter:invert(1)}}.bar svg{{width:22px;height:22px;display:block;margin:auto}}</style><main>{cards}</main>''')
