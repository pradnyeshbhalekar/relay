"""Eight more icon options. Uses the page and gradients from make-final.py."""
import importlib.util, pathlib
here = pathlib.Path(__file__).parent
spec = importlib.util.spec_from_file_location("final", here/"make-final.py"); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
R = m.R
def two(draw): return lambda flat: draw("#000" if flat else "url(#w)", "" if flat else 'filter="url(#s)"', flat)

def wink(i, s, f): return (f'<g {s}><rect x="29" y="24" width="14" height="27" rx="6.500" fill="{i}"/><rect x="54" y="34" width="24" height="13" rx="6" fill="{i}"/>'
    f'<path d="M31 62C38 77 62 77 69 62" {R} stroke-width="8.500" stroke="{i if f else "#fff"}"/></g>')
def buddy(i, s, f):
    face = "#fff" if f else "#1546E0"
    body = f'<rect x="30" y="17" width="40" height="66" rx="13" fill="{i}"/><path d="M29 50C19 50 17 43 18 36M71 50C81 50 83 57 82 64" {R} stroke-width="6.500" stroke="{i if f else "#EAF1FF"}"/>'
    eyes = f'<circle cx="42" cy="42" r="3.800" fill="{face}"/><circle cx="58" cy="42" r="3.800" fill="{face}"/><path d="M43 53C46 58 54 58 57 53" {R} stroke-width="3.800" stroke="{face}"/>'
    if f: return f'<mask id="q"><rect width="100" height="100" fill="#fff"/>{eyes.replace("#fff","#000")}</mask><g mask="url(#q)">{body}</g>'
    return f'<g {s}>{body}</g>{eyes}<ellipse cx="37" cy="51" rx="3.400" ry="2.200" fill="#FF8FA8" opacity=".8"/><ellipse cx="63" cy="51" rx="3.400" ry="2.200" fill="#FF8FA8" opacity=".8"/>'
def cat(i, s, f):
    ink = "#000" if f else "#1B2140"
    head = f'<path d="M27 25C27 21 30 20 33 22L43 30.500H57L67 22C70 20 73 21 73 25V54A23 22 0 0 1 27 54Z" fill="{i}"/>'
    eyes = f'<ellipse cx="40.500" cy="50" rx="3.600" ry="5" fill="{ink}"/><ellipse cx="59.500" cy="50" rx="3.600" ry="5" fill="{ink}"/><path d="M45.500 59.500C47 62.500 50 62 50 59.500C50 62 53 62.500 54.500 59.500" {R} stroke-width="2.600" stroke="{ink}"/>'
    c = "#000" if f else "#FF9A3D"
    cups = f'<rect x="17.500" y="43" width="13" height="23" rx="6" fill="{c}"/><rect x="69.500" y="43" width="13" height="23" rx="6" fill="{c}"/><path d="M76 66C76 76 68 81 58 81" {R} stroke-width="4" stroke="{c}"/><circle cx="56" cy="81" r="4.500" fill="{c}"/>'
    if f: return f'<mask id="q"><rect width="100" height="100" fill="#fff"/>{eyes.replace("#000","#000")}<path d="M32.500 40V68M67.500 40V68" stroke="#000" stroke-width="3"/></mask><g mask="url(#q)">{head}</g>{cups}'
    return f'<g {s}>{head}</g>{eyes}<g {s}>{cups}</g>'
def cans(i, s, f):
    c = "#000" if f else "#FFB547"; d = "#000" if f else "#E98A1C"; line = "#000" if f else "#fff"
    can = lambda x, y, t: f'<g transform="translate({x} {y}) rotate({t})"><path d="M-12 -14V14A12 4.500 0 0 0 12 14V-14Z" fill="{i}"/><path d="M-12 -4V5A12 4.500 0 0 0 12 5V-4A12 4.500 0 0 1 -12 -4Z" fill="{c}" {"opacity=0" if f else ""}/><ellipse cy="-14" rx="12" ry="4.500" fill="{"#000" if f else "#B9CCF8"}"/></g>'
    return f'<g {s}><path d="M36 41C46 72 56 24 65 60" {R} stroke-width="3.400" stroke="{line}"/>{can(29,32,-28)}{can(71,68,152)}</g>'
def orbit(i, s, f):
    a = "#000" if f else "url(#w)"; moon = "#000" if f else "#FFC24D"
    ring = lambda half: f'<path d="{half}" {R} stroke-width="5" stroke="{"#000" if f else "#9CC4FF"}"/>'
    return (f'<g transform="rotate(-24 50 50)">{ring("M14 50A36 12 0 0 1 86 50")}<circle cx="50" cy="50" r="{23}" fill="{"#fff" if f else "none"}" fill-opacity="0"/><g {s}><circle cx="50" cy="50" r="21" fill="{a}"/></g>'
        f'<path d="M14 50A36 12 0 0 0 86 50" {R} stroke-width="{9 if f else 5}" stroke="{"none" if f else "#9CC4FF"}"/><g {s}><circle cx="{76}" cy="{59}" r="8" fill="{moon}"/></g></g>')
def dial(i, s, f):
    import math
    holes = "".join(f'<circle cx="{50+20.5*math.cos(math.radians(t)):.2f}" cy="{50+20.5*math.sin(math.radians(t)):.2f}" r="5.200" fill="#000"/>' for t in range(-240, 31, 45))
    lit = f'<circle cx="{50+20.5*math.cos(math.radians(75)):.2f}" cy="{50+20.5*math.sin(math.radians(75)):.2f}" r="5.200" fill="{"#000" if f else "#FFB03A"}"/>'
    return f'<mask id="q"><rect width="100" height="100" fill="#fff"/>{holes}<circle cx="{50+20.5*math.cos(math.radians(75)):.2f}" cy="{50+20.5*math.sin(math.radians(75)):.2f}" r="7.500" fill="#000"/></mask><g {s}><circle cx="50" cy="50" r="33" fill="{i}" mask="url(#q)"/></g><circle cx="50" cy="50" r="7.500" fill="{"#fff" if f else "#D5342B"}"/>{lit}'
def rings(i, s, f):
    a, b = ("#000", "#000") if f else ("url(#w)", "#FFB547")
    o = ' stroke-opacity=".5"' if f else ""
    one, other = '<rect x="21" y="19" width="32" height="50" rx="14"', '<rect x="37" y="43" width="43" height="34" rx="14"'
    return (f'<clipPath id="k"><rect x="44" y="34" width="20" height="18"/></clipPath><g fill="none" stroke-width="9.500"><g {s}>{one} stroke="{a}"/></g><g {s}>{other} stroke="{b}"{o}/></g>'
        f'<g clip-path="url(#k)">{one} stroke="{a}"/></g></g>')
def glow(i, s, f):
    a, b = ("#000", "#000") if f else ("#6FE3FF", "#7B6CFF")
    hooks = lambda w, g="": f'<g {R} stroke-width="{w}" {g}><path d="M59 28H41A14 14 0 0 0 41 56H55" stroke="{a}"/><path d="M41 72H59A14 14 0 0 0 59 44H45" stroke="{b}" {"stroke-opacity=.5" if f else ""}/></g>'
    if f: return hooks(8)
    return hooks(11, 'filter="url(#b)" opacity=".85"') + hooks(6.5) + f'<g {R} stroke-width="1.600" stroke="#fff" opacity=".85"><path d="M59 28H41A14 14 0 0 0 41 56H55"/><path d="M41 72H59A14 14 0 0 0 59 44H45"/></g>'
CORAL, VIOLET, TEAL = ("#FF8A6B","#E0334F"), ("#A98BFF","#5A35E8"), ("#4FD8C4","#0B7F9C")
m.options = [("E","wink","Wink","A phone and a Mac as two eyes",m.SKY,two(wink)),("F","buddy","Buddy","A little phone that waves hello",m.BLUE,two(buddy)),
 ("G","cat","Call cat","A cat wearing a headset",VIOLET,two(cat)),("H","cans","Tin cans","Two cans on a string, the first relay",TEAL,two(cans)),
 ("I","orbit","Orbit","Your phone circling your Mac",m.NIGHT,two(orbit)),("J","dial","Dial","An old phone dial with one hole lit",CORAL,two(dial)),
 ("K","rings","Rings","Interlock, but in two colours",m.BLUE,two(rings)),("L","glow","Glow","Interlock, as a neon sign",m.NIGHT,two(glow))]
keep = (here/"final.html").read_text(); m.page(); (here/"more.html").write_text((here/"final.html").read_text()); (here/"final.html").write_text(keep)
