"""Draws the logo options as SVG files, and one page comparing them."""
import math, pathlib, re
here = pathlib.Path(__file__).parent
def arc(r, a, b, cx=50, cy=50):
    p = lambda t: (cx + r*math.cos(math.radians(t)), cy + r*math.sin(math.radians(t)))
    (x1,y1),(x2,y2) = p(a),p(b)
    return f"M{x1:.2f} {y1:.2f}A{r} {r} 0 0 1 {x2:.2f} {y2:.2f}"
line = 'fill="none" stroke-linecap="round" stroke-linejoin="round"'
# name: (title, idea, background colours, glyph(main colour, second colour, second opacity))
logos = {
 "1-baton": ("Baton", "Two bars passing side by side, like a relay handoff", ("#12D6A3","#0570DE"),
   lambda a,b,o: f'<g {line} stroke-width="15"><path d="M27 60 53 34" stroke="{b}" stroke-opacity="{o}"/><path d="M47 66 73 40" stroke="{a}"/></g>'),
 "2-echo": ("Echo", "One signal, heard on both sides", ("#2B2F77","#0B1026"),
   lambda a,b,o: f'<circle cx="50" cy="50" r="9" fill="{a}"/><g {line} stroke-width="7.5"><path d="{arc(21,-88,-2)}{arc(21,92,178)}" stroke="{a}"/><path d="{arc(35,-80,-10)}{arc(35,100,170)}" stroke="{b}" stroke-opacity="{o}"/></g>'),
 "3-monogram": ("Monogram", "An R whose leg is the baton being passed on", ("#FF8A3D","#E5246E"),
   lambda a,b,o: f'<g {line} stroke-width="11"><path d="M35 74V28H52A13.5 13.5 0 0 1 52 55H49" stroke="{a}"/><path d="M53 60 65 74" stroke="{b}" stroke-opacity="{o}"/></g>'),
 "4-devices": ("Two screens", "The phone and the Mac as one", ("#8B5CF6","#3B2BD9"),
   lambda a,b,o: f'<rect x="33" y="27" width="47" height="35" rx="7" fill="{b}" fill-opacity="{o}"/><rect x="21" y="35" width="25" height="40" rx="7" fill="{a}"/>'),
 "5-route": ("Route", "A line from one device to the other", ("#FFC93C","#FF7A00"),
   lambda a,b,o: f'<path d="M31 65C31 41 69 59 69 35" {line} stroke-width="9" stroke="{b}" stroke-opacity="{o}"/><circle cx="31" cy="67" r="11" fill="{a}"/><circle cx="69" cy="33" r="11" fill="{a}"/>'),
}
round_two = {
 "6-little-r": ("Little r", "Tall phone, wide Mac. Together they spell r", ("#9B5CFF","#4B2BE0"),
   lambda a,b,o: f'<rect x="28" y="27" width="18" height="47" rx="8" fill="{a}"/><rect x="50" y="27" width="25" height="18" rx="8" fill="{b}" fill-opacity="{o}"/>'),
 "7-overlap": ("Overlap", "Two devices, and the bright part they share", ("#7C5CFF","#2B1FB8"),
   lambda a,b,o: f'<clipPath id="k"><rect x="24" y="24" width="35" height="35" rx="11"/></clipPath><g fill="{b}" fill-opacity="{o*.75}"><rect x="24" y="24" width="35" height="35" rx="11"/><rect x="41" y="41" width="35" height="35" rx="11"/></g><rect x="41" y="41" width="35" height="35" rx="11" fill="{a}" clip-path="url(#k)"/>'),
 "8-interlock": ("Interlock", "Two hooks holding on to each other", ("#5B7CFF","#5A1FD6"),
   lambda a,b,o: f'<g {line} stroke-width="9"><path d="M57 30H40A13 13 0 0 0 40 56H54" stroke="{a}"/><path d="M43 70H60A13 13 0 0 0 60 44H46" stroke="{b}" stroke-opacity="{o}"/></g>'),
 "9-nest": ("Nest", "A small shape that fits into a bigger one", ("#A855F7","#4C1D95"),
   lambda a,b,o: f'<mask id="m"><rect width="100" height="100" fill="#fff"/><circle cx="65" cy="35" r="18.5" fill="#000"/></mask><rect x="24" y="30" width="46" height="46" rx="14" fill="{b}" fill-opacity="{o}" mask="url(#m)"/><circle cx="65" cy="35" r="13" fill="{a}"/>'),
 "10-two-voices": ("Two voices", "Two speech bubbles meeting at a point", ("#C04CFD","#4338CA"),
   lambda a,b,o: f'<path d="M37 24A12.5 12.5 0 0 0 37 49H49.5V36.5A12.5 12.5 0 0 0 37 24Z" fill="{b}" fill-opacity="{o}"/><path d="M63 76A12.5 12.5 0 0 0 63 51H50.5V63.5A12.5 12.5 0 0 0 63 76Z" fill="{a}"/>'),
}
def weave(a, b, o, first, second_shape, over, under, width=8.5, gap=3.5, turn=0):
    """Two outlines that pass over each other at one crossing and under at the other."""
    cut = lambda i, shape, box: f'<clipPath id="c{i}"><rect {box}/></clipPath><mask id="w{i}" maskUnits="userSpaceOnUse" x="0" y="0" width="100" height="100"><rect width="100" height="100" fill="#fff"/><g clip-path="url(#c{i})"><g fill="none" stroke="#000" stroke-width="{width+2*gap}">{shape}</g></g></mask>'
    return (f'<g transform="rotate({turn} 50 50)">{cut(1, second_shape, under)}{cut(2, first, over)}'
        f'<g fill="none" stroke-width="{width}"><g mask="url(#w2)" stroke="{b}" stroke-opacity="{o}">{second_shape}</g><g mask="url(#w1)" stroke="{a}">{first}</g></g></g>')
top, bottom = 'width="100" height="50"', 'y="50" width="100" height="50"'
left, right = 'width="50" height="100"', 'x="50" width="50" height="100"'
round_three = {
 "11-phone-and-mac": ("Woven screens", "A tall and a wide loop, linked together", ("#8B5CF6","#3B2BD9"),
   lambda a,b,o: weave(a,b,o,'<rect x="23" y="23" width="30" height="54" rx="12"/>','<rect x="39" y="37" width="38" height="26" rx="10"/>','x="45" width="55" height="50"','x="45" y="50" width="55" height="50"')),
 "12-woven": ("Woven squares", "Two equal squares, over and under", ("#7C5CFF","#2B1FB8"),
   lambda a,b,o: weave(a,b,o,'<rect x="25" y="25" width="34" height="34" rx="11"/>','<rect x="41" y="41" width="34" height="34" rx="11"/>',left,right)),
 "13-links": ("Links", "Two links of a chain, on the move", ("#5B7CFF","#5A1FD6"),
   lambda a,b,o: weave(a,b,o,'<rect x="16" y="37" width="42" height="26" rx="13"/>','<rect x="42" y="37" width="42" height="26" rx="13"/>',top,bottom,turn=-45)),
 "14-swirl": ("Swirl", "Two hooks curling into one square", ("#A855F7","#4C1D95"),
   lambda a,b,o: f'<g {line} stroke-width="8.5"><path d="M61 28H42A14 14 0 0 0 28 42V50A8 8 0 0 0 36 58H51" stroke="{a}"/><path d="M39 72H58A14 14 0 0 0 72 58V50A8 8 0 0 0 64 42H49" stroke="{b}" stroke-opacity="{o}"/></g>'),
 "15-clasp": ("Clasp", "The same hooks as 8, standing up", ("#C04CFD","#4338CA"),
   lambda a,b,o: f'<g {line} stroke-width="9.5" transform="rotate(90 50 50) scale(1 -1) translate(0 -100)"><path d="M59 29H40A13.5 13.5 0 0 0 40 56H55" stroke="{a}"/><path d="M41 71H60A13.5 13.5 0 0 0 60 44H45" stroke="{b}" stroke-opacity="{o}"/></g>'),
}
ink = ("#111113","#111113")
round_four = {
 "16-shift": ("Shift", "One circle, its halves sliding past each other", ink,
   lambda a,b,o: f'<path d="M48.300 21A23 23 0 0 0 48.300 67ZM51.700 33A23 23 0 0 1 51.700 79Z" fill="{a}"/>'),
 "17-pigeon": ("Pigeon", "A carrier pigeon made from circles", ink,
   lambda a,b,o: f'<mask id="e"><rect width="100" height="100" fill="#fff"/><circle cx="64.500" cy="38" r="2.600" fill="#000"/></mask><g fill="{a}" mask="url(#e)"><path d="M22 46V47A25.500 25.500 0 0 0 73 47V46Z"/><path d="M22 47.500V25A22.500 22.500 0 0 1 44.500 47.500Z"/><path d="M51 47.500V40A11 11 0 0 1 73 40V47.500Z"/><path d="M71 34L82 40.500H71Z"/></g>'),
 "18-solid-r": ("Solid r", "A bar and a quarter circle make an r", ink,
   lambda a,b,o: f'<path d="M31 27H46V73H31ZM49.500 27H73A23.500 23.500 0 0 1 49.500 50.500Z" fill="{a}"/>'),
 "19-bubble": ("Bubble", "A speech bubble with a signal at its centre", ink,
   lambda a,b,o: f'<path fill-rule="evenodd" d="M50 26A24 24 0 0 1 50 74H26V50A24 24 0 0 1 50 26ZM50 40.500A9.500 9.500 0 0 0 50 59.500A9.500 9.500 0 0 0 50 40.500Z" fill="{a}"/>'),
 "20-handoff": ("Handoff", "One baton at the moment it changes hands", ink,
   lambda a,b,o: f'<mask id="h"><rect width="100" height="100" fill="#fff"/><path d="M50 10V90" stroke="#000" stroke-width="4.500"/></mask><path d="M31 67L69 33" {line} stroke-width="21" stroke="{a}" mask="url(#h)"/>'),
}
round_one = dict(logos); logos.update(round_two); logos.update(round_three); logos.update(round_four)
second = {"2-echo": ("#5CF2D6", 1), "5-route": ("#fff", .65)}
def svg(key, shape):
    _,_,(c1,c2),draw = logos[key]
    # Several logos share a page, so each needs its own ids.
    glyph = lambda *colours: re.sub(r'(id="|url\(#)(\w+)', rf'\g<1>\g<2>-{key}-{shape}', draw(*colours))
    b,o = second.get(key, ("#fff", .55))
    if shape == "white": return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><rect x="10" y="10" width="80" height="80" rx="18" fill="#fff" stroke="#d4d6dc" stroke-width=".6"/><g transform="translate(50 50) scale(.84) translate(-50 -50)">{glyph("#111113",b,o)}</g></svg>'
    g = f'<defs><linearGradient id="g{key}{shape}" x1="0" y1="0" x2="1" y2="1"><stop stop-color="{c1}"/><stop offset="1" stop-color="{c2}"/></linearGradient></defs>'
    if shape == "bar": return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="14 14 72 72">{glyph("currentColor","currentColor",.5 if o<1 else 1)}</svg>'
    # Mac icons keep a clear margin round the tile. Android crops its own shape.
    back = f'<rect x="9.8" y="9.8" width="80.4" height="80.4" rx="18" fill="url(#g{key}{shape})"/>' if shape=="mac" else f'<circle cx="50" cy="50" r="50" fill="url(#g{key}{shape})"/>'
    s = .84 if shape=="mac" else .86
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">{g}{back}<g transform="translate(50 50) scale({s}) translate(-50 -50)">{glyph("#fff",b,o)}</g></svg>'
def page(name, chosen):
  rows = ""
  for key,(title,idea,_,_) in chosen.items():
      for shape in ("mac","android","bar"): (here/f"{key}-{shape}.svg").write_text(svg(key,shape).replace("currentColor","#000"))
      n = key.split("-")[0]; m = svg(key,"mac")
      rows += f'<section><div class="big">{m}</div><h2>{n}. {title}</h2><p>{idea}</p><div class="row"><i style="width:74px">{svg(key,"android")}</i><i style="width:{74 if key in round_four else 40}px">{svg(key,"white") if key in round_four else m}</i><i style="width:22px">{m}</i></div><div class="bar"><span>{svg(key,"bar")}</span><span class="d">{svg(key,"bar")}</span></div></section>'
  (here/f"{name}.html").write_text(f'''<!doctype html><meta charset="utf-8"><title>Relay logo options</title><style>
  body{{margin:0;padding:36px;background:#eceef2;font:15px -apple-system,sans-serif;color:#15171c}}main{{display:grid;grid-template-columns:repeat(5,1fr);gap:18px}}
  section{{background:#fff;border-radius:18px;padding:18px;text-align:center}}.big svg{{width:190px;display:block;margin:auto}}h2{{font-size:19px;margin:6px 0 4px}}p{{margin:0 0 16px;color:#5a6070;height:40px}}
  .row{{display:flex;justify-content:center;align-items:center;gap:16px;height:80px}}i svg{{display:block;width:100%}}.bar{{display:flex;margin-top:14px;border-radius:8px;overflow:hidden;border:1px solid #d9dce3}}
  .bar span{{flex:1;padding:7px;background:#f6f7f9;color:#000}}.bar .d{{background:#23252b;color:#fff}}.bar svg{{width:19px;height:19px;display:block;margin:auto}}</style><main>{rows}</main>''')

page("compare", round_one)
page("compare-2", round_two)
page("compare-3", round_three)
page("compare-4", round_four)
