"""Draws the last round of icon options, in Relay's blue, and one page comparing them."""
import pathlib, re
here = pathlib.Path(__file__).parent
R = 'fill="none" stroke-linecap="round" stroke-linejoin="round"'
BLUE, SKY, NIGHT = ("#5B94FF", "#1546E0"), ("#7FD0FF", "#1F5BFF"), ("#27304F", "#080B16")

def smile(flat):
    ink = "#000" if flat else "url(#w)"
    s = "" if flat else 'filter="url(#s)"'
    return (f'<g {s}><g fill="{ink}"><rect x="35" y="27" width="8.500" height="16" rx="4.250"/><rect x="56.500" y="27" width="8.500" height="16" rx="4.250"/>'
        f'<rect x="-9" y="-6.500" width="18" height="13" rx="5" transform="translate(28.500 57) rotate(-24)"/><rect x="-9" y="-6.500" width="18" height="13" rx="5" transform="translate(71.500 57) rotate(24)"/></g>'
        f'<path d="M29 60C36 77 64 77 71 60" {R} stroke-width="9.500" stroke="{"#000" if flat else "#F1F6FF"}"/></g>')

def receiver(flat):
    ink = "#000" if flat else "url(#w)"
    s = "" if flat else 'filter="url(#s)"'
    return (f'<g {s}><path d="M31 44C31 61 40 69.500 57 69.500" {R} stroke-width="11" stroke="{"#000" if flat else "#E3EDFF"}"/>'
        f'<rect x="21" y="20" width="21" height="34" rx="6.500" fill="{ink}"/><rect x="46" y="57" width="35" height="24" rx="6.500" fill="{ink}"/></g>')

def glass(flat):
    tall, wide = 'x="23" y="20" width="33" height="54" rx="11"', 'x="35" y="42" width="45" height="35" rx="11"'
    if flat: return f'<rect {tall} fill="#000" fill-opacity=".45"/><rect {wide} fill="#000"/>'
    return (f'<clipPath id="c"><rect {wide}/></clipPath><g filter="url(#s)"><rect {tall} fill="url(#w)"/></g>'
        f'<g filter="url(#s)"><rect {wide} fill="#5C93FF" fill-opacity=".5"/></g>'
        f'<g clip-path="url(#c)"><rect {tall} fill="#fff" filter="url(#b)"/><rect {wide} fill="url(#gl)"/></g>'
        f'<rect {wide} fill="none" stroke="url(#e)" stroke-width="1.100"/>')

def ribbon(flat):
    a, b, c = ("#000",)*3 if flat else ("url(#w)", "url(#r1)", "url(#r2)")
    o = ' opacity=".5"' if flat else ""
    return (f'<path d="M45 52H59L77 77H60Z" fill="{c}"{o}/>'
        f'<path fill-rule="evenodd" d="M27 23H54A17 17 0 0 1 54 57H41V44H53A4.500 4.500 0 0 0 53 36H27Z" fill="{b}"/>'
        f'<path d="M27 23H41V77H27Z" fill="{a}"/>')

options = [
 ("A", "smile", "Smile", "A phone receiver, smiling", SKY, smile),
 ("B", "receiver", "Receiver", "A phone and a Mac that make one receiver", BLUE, receiver),
 ("C", "glass", "Glass", "Your two screens, as frosted glass", BLUE, glass),
 ("D", "ribbon", "Ribbon", "One folded strip that makes an R", NIGHT, ribbon),
]
def defs(c): return f'''<defs><linearGradient id="bg" x1="0" y1="0" x2=".35" y2="1"><stop stop-color="{c[0]}"/><stop offset="1" stop-color="{c[1]}"/></linearGradient>
<radialGradient id="hi" cx=".3" cy="0" r=".9"><stop stop-color="#fff" stop-opacity=".28"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient>
<linearGradient id="w" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#fff"/><stop offset="1" stop-color="#DCE8FF"/></linearGradient>
<linearGradient id="gl" x1="0" y1="0" x2="1" y2="1"><stop stop-color="#fff" stop-opacity=".42"/><stop offset="1" stop-color="#fff" stop-opacity=".12"/></linearGradient>
<linearGradient id="e" x1="0" y1="0" x2="1" y2="1"><stop stop-color="#fff" stop-opacity=".95"/><stop offset=".6" stop-color="#fff" stop-opacity=".15"/><stop offset="1" stop-color="#fff" stop-opacity=".55"/></linearGradient>
<linearGradient id="r1" x1="0" y1="0" x2="1" y2="0"><stop stop-color="#1C50EA"/><stop offset=".6" stop-color="#5C97FF"/><stop offset="1" stop-color="#8FBCFF"/></linearGradient>
<linearGradient id="r2" x1="0" y1="0" x2=".5" y2="1"><stop stop-color="#1238B4"/><stop offset="1" stop-color="#4C88FF"/></linearGradient>
<filter id="s" x="-30%" y="-30%" width="160%" height="160%"><feDropShadow dx="0" dy="2" stdDeviation="2.400" flood-color="#04154F" flood-opacity=".32"/></filter>
<filter id="b" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="3.200"/></filter></defs>'''
count = 0
def svg(option, shape):
    global count; count += 1
    _, _, _, _, colours, draw = option
    if shape == "bar": body = draw(True); box = "16 16 68 68"
    else:
        # Shapes are the ones each system cuts: a rounded square on the Mac, a circle on the Pixel.
        cut = '<rect width="100" height="100" rx="22.500"' if shape == "mac" else '<circle cx="50" cy="50" r="50"'
        k = .96 if shape == "mac" else .82
        body = f'{defs(colours)}{cut} fill="url(#bg)"/>{cut} fill="url(#hi)"/><g transform="translate(50 50) scale({k}) translate(-50 -50)">{draw(False)}</g>'
        box = "0 0 100 100"
    # Many icons share the page, so each needs its own ids.
    body = re.sub(r'(\bid="|url\(#)(\w+)', rf'\g<1>\g<2>-{option[1]}-{count}', body)
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{box}">{body}</svg>'
def page():
    cards = ""
    for o in options:
        for shape in ("mac", "android", "bar"): (here/f"final-{o[1]}-{shape}.svg").write_text(svg(o, shape))
        bar = svg(o, "bar").replace("#000", "currentColor")
        cards += f'''<section><div class="big">{svg(o,"mac")}</div><h2>{o[0]}. {o[2]}</h2><p>{o[3]}</p>
        <div class="row"><i style="width:84px">{svg(o,"android")}</i><i style="width:52px">{svg(o,"mac")}</i><i style="width:26px">{svg(o,"mac")}</i></div>
        <div class="bar"><span>{bar}</span><span class="d">{bar}</span></div></section>'''
    (here/"final.html").write_text(f'''<!doctype html><meta charset="utf-8"><title>Relay icon options</title><style>
    body{{margin:0;padding:32px;background:#e9ecf3;font:15px -apple-system,sans-serif;color:#15171c}}main{{display:grid;grid-template-columns:repeat(4,1fr);gap:20px}}
    section{{background:#fff;border-radius:22px;padding:28px 18px 20px;text-align:center}}.big svg{{width:210px;display:block;margin:0 auto 20px;filter:drop-shadow(0 8px 14px rgb(20 40 100/.22))}}
    h2{{font-size:21px;margin:0 0 4px}}p{{margin:0 0 14px;color:#5a6070;height:38px}}.row{{display:flex;justify-content:center;align-items:center;gap:20px;height:92px}}i svg{{display:block;width:100%}}
    .bar{{display:flex;margin-top:14px;border-radius:9px;overflow:hidden;border:1px solid #d9dce3}}.bar span{{flex:1;padding:8px;background:#f6f7f9;color:#000}}.bar .d{{background:#23252b;color:#fff}}.bar svg{{width:20px;height:20px;display:block;margin:auto}}</style><main>{cards}</main>''')
page()
