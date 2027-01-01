"""Makes every icon file for both apps from one drawing: Orbit, cut-out. Needs skia-pathops."""
import json, math, pathlib
from pathops import Path, LineCap, LineJoin, op, PathOp
root = pathlib.Path(__file__).resolve().parents[2]
INK, CREAM, RED = "#16181D", "#F3EBDC", "#F0482E"
R, RX, RY, W, GAP, TILT, AT, MOON = 21, 38, 12, 6.5, 3, -24, 32, 8
K = 4/3*math.tan(math.pi/8)

def arc(rx, ry, quarters, x=0, y=0):
    """Quarter turns of an ellipse, as curves."""
    p = Path(); pen = p.getPen()
    at = lambda t: (x+rx*math.cos(t), y+ry*math.sin(t))
    slope = lambda t: (-rx*math.sin(t), ry*math.cos(t))
    pen.moveTo(at(quarters[0]*math.pi/2))
    for q in quarters:
        a, b = q*math.pi/2, (q+1)*math.pi/2
        (ax,ay),(bx,by),(sx,sy),(ex,ey) = at(a), at(b), slope(a), slope(b)
        pen.curveTo((ax+K*sx, ay+K*sy), (bx-K*ex, by-K*ey), (bx, by))
    pen.closePath() if len(quarters) == 4 else pen.endPath()
    return p
def stroke(path, width):
    p = Path(path); p.stroke(width, LineCap.ROUND_CAP, LineJoin.ROUND_JOIN, 4); p.convertConicsToQuads(.01); return p
circle = lambda r, x=0, y=0: arc(r, r, [0,1,2,3], x, y)
cut = lambda a, *others: [a := op(a, b, PathOp.DIFFERENCE) for b in others][-1]
t = math.radians(AT); mx, my = RX*math.cos(t), RY*math.sin(t)
front, back, hole = arc(RX, RY, [0,1]), arc(RX, RY, [2,3]), circle(MOON+GAP, mx, my)
planet = cut(circle(R), stroke(front, W+2*GAP), hole)
ring = op(cut(stroke(back, W), circle(R+GAP), hole), cut(stroke(front, W), hole), PathOp.UNION)
moon = circle(MOON, mx, my)

def data(path, scale, cx, cy):
    c, s = math.cos(math.radians(TILT))*scale, math.sin(math.radians(TILT))*scale
    pt = lambda p: f"{cx+c*p[0]-s*p[1]:.2f},{cy+s*p[0]+c*p[1]:.2f}"
    out = ""
    for verb, pts in path.segments:
        out += {"moveTo":"M","lineTo":"L","curveTo":"C","qCurveTo":"Q","closePath":"Z","endPath":""}[verb]
        if verb == "qCurveTo" and len(pts) > 2:
            # Joined curves leave out the points halfway between their handles.
            out = out[:-1]
            for i, p in enumerate(pts[:-1]):
                end = pts[-1] if i == len(pts)-2 else tuple((p[k]+pts[i+1][k])/2 for k in (0,1))
                out += f"Q{pt(p)} {pt(end)}"
        else: out += " ".join(map(pt, pts))
    return out
def middle():
    """Centres what you see, not the planet."""
    import re
    b = [tuple(map(float, x.split(","))) for p in (planet, ring, moon) for x in re.findall(r"-?[\d.]+,-?[\d.]+", data(p, 1, 0, 0))]
    xs, ys = [x for x,_ in b], [y for _,y in b]
    return (min(xs)+max(xs))/2, (min(ys)+max(ys))/2
MX, MY = middle()
shapes = lambda scale, c: [data(p, scale, c-MX*scale, c-MY*scale) for p in (planet, ring, moon)]

def svg(size, scale, colours, back=""):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 {size} {size}">{back}' + "".join(f'<path fill="{c}" d="{d}"/>' for c, d in zip(colours, shapes(scale, size/2))) + "</svg>"
def vector(size, scale, colours, note):
    paths = "".join(f'\n    <path android:fillColor="{c}" android:pathData="{d}" />' for c, d in zip(colours, shapes(scale, size/2)))
    return f'<!-- {note} Made by design/logos/make-icon.py. -->\n<vector xmlns:android="http://schemas.android.com/apk/res/android"\n    android:width="{size}dp" android:height="{size}dp" android:viewportWidth="{size}" android:viewportHeight="{size}">{paths}\n</vector>\n'

res = root/"companion/app/src/main/res"
black, white = ["#000000"]*3, ["#FFFFFFFF"]*3
(res/"drawable/icon_shape.xml").write_text(vector(108, .62, [INK, INK, RED], "The app icon. Small enough that no launcher's shape can cut into it."))
(res/"drawable/icon_mono.xml").write_text(vector(108, .62, white, "Android colours this one when themed icons are on."))
(res/"drawable/status.xml").write_text(vector(24, .275, white, "Relay's notifications."))
(res/"values/icon.xml").write_text(f'<resources>\n    <color name="icon_background">{CREAM}</color>\n</resources>\n')
(res/"mipmap-anydpi/icon.xml").write_text('''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/icon_background" />
    <foreground android:drawable="@drawable/icon_shape" />
    <monochrome android:drawable="@drawable/icon_mono" />
</adaptive-icon>
''')
assets = root/"Relay/Assets.xcassets"
bar = assets/"MenuBarIcon.imageset"; bar.mkdir(exist_ok=True)
(bar/"orbit.svg").write_text(svg(18, .215, black))
(bar/"Contents.json").write_text('''{
  "images" : [ { "filename" : "orbit.svg", "idiom" : "universal" } ],
  "info" : { "author" : "xcode", "version" : 1 },
  "properties" : { "preserves-vector-representation" : true, "template-rendering-intent" : "template" }
}
''')
# The Mac icon, as layers, so it has its own dark version. Xcode makes the flat sizes older Macs need.
icon = root/"Relay/AppIcon.icon"; (icon/"Assets").mkdir(parents=True, exist_ok=True)
SCALE = 7.7*1024/824
planet_d, ring_d, moon_d = shapes(SCALE, 512)
def layer(name, colour, *paths):
    (icon/f"Assets/{name}.svg").write_text('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">'
        + "".join(f'<path fill="{colour}" d="{d}"/>' for d in paths) + "</svg>\n")
layer("planet", INK, planet_d, ring_d)
layer("moon", RED, moon_d)
def solid(colour): return {"solid": "srgb:" + ",".join(f"{int(colour[i:i+2], 16)/255:.5f}" for i in (1, 3, 5)) + ",1.00000"}
def both(light, dark): return [{"value": solid(light)}, {"appearance": "dark", "value": solid(dark)}]
(icon/"icon.json").write_text(json.dumps({
    "fill-specializations": both(CREAM, INK),
    "groups": [{
        "layers": [
            {"glass": False, "image-name": "moon.svg", "name": "moon"},
            {"fill-specializations": both(INK, CREAM), "glass": False, "image-name": "planet.svg", "name": "planet"},
        ],
        "shadow": {"kind": "none", "opacity": 0.5},
        "translucency": {"enabled": False, "value": 0.5},
    }],
    "supported-platforms": {"squares": ["macOS"]},
}, indent=2) + "\n")
# A flat drawing of it, on Apple's grid: a tile of 824 in 1024, with room round it.
(root/"design/logos/icon.svg").write_text(svg(1024, 7.7, [INK, INK, RED], f'<rect x="100" y="100" width="824" height="824" rx="185.4" fill="{CREAM}"/>'))
