#!/usr/bin/env python3
"""Images des deux apps depuis les SVG de `shared/illustrations` (spec 035).

- iOS : `ios/App/Resources/Illustrations.xcassets` (SVG vectoriel ; `Food/…` en couleurs, `Ico/…` teintées)
- Android : `android/app/src/main/res/drawable/food_….xml` et `ico_….xml`

Rejouer après toute modification d'un SVG : `python3 tools/illustrations/build.py`. `--check` : échoue si périmé.
"""
import json, math, re, sys
from pathlib import Path
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "shared/illustrations"
IOS = ROOT / "ios/App/Resources/Illustrations.xcassets"
ANDROID = ROOT / "android/app/src/main/res/drawable"
CHECK = "--check" in sys.argv
stale = []


def write(path, text):
    if path.exists() and path.read_text() == text:
        return
    if CHECK:
        stale.append(str(path.relative_to(ROOT)))
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


def contents(body):
    return json.dumps({**body, "info": {"author": "xcode", "version": 1}}, indent=2) + "\n"


def num(x):
    return f"{float(x):.3f}".rstrip("0").rstrip(".")


def ellipse(cx, cy, rx, ry):
    return f"M{num(cx - rx)} {num(cy)}a{num(rx)} {num(ry)} 0 1 0 {num(2 * rx)} 0a{num(rx)} {num(ry)} 0 1 0 {num(-2 * rx)} 0z"


def rect(x, y, w, h, r):
    if not r:
        return f"M{num(x)} {num(y)}h{num(w)}v{num(h)}h{num(-w)}z"
    arc = lambda dx, dy: f"a{num(r)} {num(r)} 0 0 1 {num(dx)} {num(dy)}"
    return (f"M{num(x + r)} {num(y)}h{num(w - 2 * r)}{arc(r, r)}v{num(h - 2 * r)}{arc(-r, r)}h{num(2 * r - w)}{arc(-r, -r)}"
            f"v{num(2 * r - h)}{arc(r, -r)}z")


def dotted(path, dash, width):
    """Pointillés (absents des VectorDrawable) : verticales « Mx y v h » découpées en segments."""
    on, off = (float(v) for v in dash.split())
    out = []
    for x, y, h in re.findall(r"M([\d.]+) ([\d.]+)v([\d.]+)", path):
        at = 0.0
        while at < float(h):
            out.append(f"M{num(x)} {num(float(y) + at)}v{num(min(on, float(h) - at))}")
            at += on + off
    return "".join(out)


INHERITED = ("fill", "stroke", "stroke-width", "stroke-linecap", "stroke-linejoin", "opacity", "stroke-dasharray")


def nodes(element, style, tint, pad="    "):
    style = {**style, **{k: element.get(k) for k in INHERITED if element.get(k) is not None}}
    tag = element.tag.split("}")[-1]
    value = lambda key, default=0: float(element.get(key, default))
    if tag in ("svg", "g"):
        body = "".join(nodes(child, style, tint, pad) for child in element)
        assert not element.get("transform"), "groupe transformé : non géré"
        return body
    if tag == "path":
        data = element.get("d")
    elif tag == "circle":
        data = ellipse(value("cx"), value("cy"), value("r"), value("r"))
    elif tag == "ellipse":
        data = ellipse(value("cx"), value("cy"), value("rx"), value("ry"))
    elif tag == "rect":
        data = rect(value("x"), value("y"), value("width"), value("height"), value("rx"))
    else:
        raise ValueError(tag)
    if style.get("stroke-dasharray"):
        data = dotted(data, style["stroke-dasharray"], style.get("stroke-width"))
    paint = []
    alpha = style.get("opacity")
    color = lambda c: "#FF000000" if tint else "#" + "".join(ch * 2 for ch in c[1:]).upper() if len(c) == 4 else c.upper()
    if style.get("fill", "none") != "none":
        paint.append(f'android:fillColor="{color(style["fill"])}"')
        if alpha:
            paint.append(f'android:fillAlpha="{num(alpha)}"')
    if style.get("stroke", "none") != "none":
        paint.append(f'android:strokeColor="{color(style["stroke"])}"')
        paint.append(f'android:strokeWidth="{num(style.get("stroke-width", 1))}"')
        for key, name in (("stroke-linecap", "strokeLineCap"), ("stroke-linejoin", "strokeLineJoin")):
            if style.get(key):
                paint.append(f'android:{name}="{style[key]}"')
        if alpha:
            paint.append(f'android:strokeAlpha="{num(alpha)}"')
    line = f'<path android:pathData="{data}" {" ".join(paint)} />\n'
    turn = re.fullmatch(r"rotate\(([-\d.]+) ([-\d.]+) ([-\d.]+)\)", element.get("transform") or "")
    if element.get("transform"):
        assert turn, element.get("transform")
        angle, x, y = turn.groups()
        return (f'{pad}<group android:rotation="{num(angle)}" android:pivotX="{num(x)}" android:pivotY="{num(y)}">\n'
                f"{pad}    {line}{pad}</group>\n")
    return pad + line


expected = {IOS: set(), ANDROID: set()}
write(IOS / "Contents.json", contents({}))
for kind, folder, prefix, tint in (("food", "Food", "food", False), ("icon", "Ico", "ico", True)):
    write(IOS / folder / "Contents.json", contents({"properties": {"provides-namespace": True}}))
    for svg in sorted((SOURCE / kind).glob("*.svg")):
        name, text = svg.stem, svg.read_text()
        image = IOS / folder / f"{name}.imageset"
        expected[IOS].add(image)
        properties = {"preserves-vector-representation": True}
        if tint:
            properties["template-rendering-intent"] = "template"
        write(image / f"{name}.svg", text)
        write(image / "Contents.json", contents({"images": [{"filename": f"{name}.svg", "idiom": "universal"}], "properties": properties}))
        size = text.split('viewBox="0 0 ')[1].split(" ")[0]
        xml = (f'<!-- Généré par tools/illustrations/build.py depuis shared/illustrations/{kind}/{name}.svg -->\n'
               f'<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="{size}dp" android:height="{size}dp" '
               f'android:viewportWidth="{size}" android:viewportHeight="{size}">\n{nodes(ET.fromstring(text), {}, tint)}</vector>\n')
        target = ANDROID / f"{prefix}_{name}.xml"
        expected[ANDROID].add(target)
        write(target, xml)
for orphan in [p for p in IOS.glob("*/*.imageset") if p not in expected[IOS]] + [p for pre in ("food", "ico") for p in ANDROID.glob(f"{pre}_*.xml") if p not in expected[ANDROID]]:
    stale.append(f"{orphan.relative_to(ROOT)} (sans source)")
print(len(expected[ANDROID]), "images")
if stale:
    sys.exit("Périmé :\n" + "\n".join(stale))
