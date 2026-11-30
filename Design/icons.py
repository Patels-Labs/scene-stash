"""Scene Stash's icons, from one drawing. Edit the geometry or colours here, then run:  /usr/bin/python3 Design/icons.py

Same system as Cubby and Glint (Patel's Labs icon system): one object drawn as one round-capped line, one solid part,
a -8 degree tilt, two colours. Here the object is a ticket and the solid part is its stub, just torn off: the gesture
the app is built on. The drawing is defined once on a 100-unit grid (glyph()); the launch and onboarding animations in
SceneStash/Onboarding/Ticket.swift use the same coordinates.

iOS wants one opaque, full-bleed 1024 square per icon (it applies its own mask), so for every icon this writes:
  <name>.appiconset/icon.png          the 1024 icon, no alpha channel (the App Store rejects transparency)
  Preview-<name>.imageset/preview.png a 240 px copy for the in-app icon picker (app icons can't be loaded at runtime)
and Design/icon-1024.png. Colourways are ink and paper swaps of the same drawing; holiday icons keep the app colours
and add one small motif in the ink colour, always in the top-left corner.

Needs only macOS: `sips` renders the SVG. Generated files are committed, so CI never runs this.
"""
import math, os, subprocess, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "SceneStash/Resources/Assets.xcassets")

TILT = -8      # degrees, about the drawing's centre
SCALE = 9.4    # grid units -> 1024 px; the full-bleed equivalent of the siblings' 7.6 inside the macOS body
STROKE = 3.8   # grid units: about 36 px at 1024

AMBER, CINEMA = "#FFB547", "#15110C"

# The ticket on the 100-unit grid. The body is a line open on the right, where the perforation dots run; the stub is
# the solid part, torn off: dropped 3,5 and tipped 13 degrees about its bottom-left corner.
BODY = "M61,31 H25 Q18,31 18,38 V62 Q18,69 25,69 H61"
PERFORATION = "M61,31 V69"
STUB = "M67,31 H76 Q82,31 82,37 V63 Q82,69 76,69 H67 Z"
TORN = "translate(3 5) rotate(13 67 69)"


def glyph(ink):
    return (f'<g transform="rotate({TILT} 50 50)" fill="none" stroke="{ink}" stroke-width="{STROKE}" '
            f'stroke-linecap="round" stroke-linejoin="round">'
            f'<path d="{BODY}"/><path d="{PERFORATION}" stroke-dasharray="0 6.33"/>'
            f'<path d="{STUB}" transform="{TORN}" fill="{ink}"/></g>')


def star(cx, cy, R, r, points=5):
    pts = []
    for i in range(points * 2):
        a = math.radians(-90 + 180 / points * i)
        d = R if i % 2 == 0 else r
        pts.append(f"{cx + d * math.cos(a):.1f},{cy + d * math.sin(a):.1f}")
    return "M" + " L".join(pts) + " Z"


# Holiday motifs, in 1024 px, centred on (230, 210) in the top-left corner: inside iOS's mask and well clear of the
# ticket. (Over the stub, on the right, a motif turns the stub into the letter i.)
M = dict(x=230, y=210)
LINE = 'fill="none" stroke="{ink}" stroke-width="20" stroke-linecap="round" stroke-linejoin="round"'
SOLID = 'fill="{ink}" stroke="{ink}" stroke-width="14" stroke-linejoin="round"'
MOTIFS = {
    "Christmas": f'<path {LINE} d="' + " ".join(
        f"M{M['x'] + 52 * math.cos(math.radians(a)):.0f},{M['y'] + 52 * math.sin(math.radians(a)):.0f} "
        f"L{M['x'] - 52 * math.cos(math.radians(a)):.0f},{M['y'] - 52 * math.sin(math.radians(a)):.0f}"
        for a in (90, 30, 150)) + '"/>',
    "NewYear": f'<path {LINE} d="' + " ".join(
        f"M{M['x'] + 22 * math.cos(math.radians(a)):.0f},{M['y'] + 22 * math.sin(math.radians(a)):.0f} "
        f"L{M['x'] + 56 * math.cos(math.radians(a)):.0f},{M['y'] + 56 * math.sin(math.radians(a)):.0f}"
        for a in range(0, 360, 45)) + '"/>',
    "LunarNewYear": f'<path {LINE} d="M{M["x"]},{M["y"] - 64} V{M["y"] - 44} M{M["x"] - 22},{M["y"] + 44} H{M["x"] + 22} '
                    f'M{M["x"]},{M["y"] + 44} V{M["y"] + 66}"/>'
                    f'<ellipse {SOLID} cx="{M["x"]}" cy="{M["y"]}" rx="46" ry="38"/>',
    "Easter": f'<path {SOLID} d="M{M["x"]},{M["y"] - 56} C{M["x"] + 34},{M["y"] - 56} {M["x"] + 44},{M["y"] + 8} '
              f'{M["x"] + 40},{M["y"] + 22} C{M["x"] + 34},{M["y"] + 50} {M["x"] - 34},{M["y"] + 50} {M["x"] - 40},{M["y"] + 22} '
              f'C{M["x"] - 44},{M["y"] + 8} {M["x"] - 34},{M["y"] - 56} {M["x"]},{M["y"] - 56} Z"/>',
    "Holi": "".join(f'<circle {SOLID} cx="{M["x"] + dx}" cy="{M["y"] + dy}" r="{r}"/>'
                    for dx, dy, r in ((-14, 10, 30), (34, -26, 17), (36, 36, 11), (-42, -38, 9))),
    "Diwali": f'<path {SOLID} d="M{M["x"]},{M["y"] - 64} C{M["x"] + 18},{M["y"] - 30} {M["x"] + 40},{M["y"] - 6} {M["x"] + 40},{M["y"] + 20} '
              f'C{M["x"] + 40},{M["y"] + 46} {M["x"] + 22},{M["y"] + 60} {M["x"]},{M["y"] + 60} '
              f'C{M["x"] - 22},{M["y"] + 60} {M["x"] - 40},{M["y"] + 46} {M["x"] - 40},{M["y"] + 20} '
              f'C{M["x"] - 40},{M["y"] - 6} {M["x"] - 18},{M["y"] - 30} {M["x"]},{M["y"] - 64} Z"/>',
    "Eid": f'<path {SOLID} d="M{M["x"] + 22},{M["y"] - 54} A56,56 0 1 0 {M["x"] + 22},{M["y"] + 54} '
           f'A44,44 0 1 1 {M["x"] + 22},{M["y"] - 54} Z"/>',
    "July4": f'<path {SOLID} d="{star(M["x"], M["y"] + 4, 58, 24)}"/>',
}

# Colourways: (ink, paper). The default is amber on cinema black; Ink is its inverse.
COLOURWAYS = {
    "AppIcon": (AMBER, CINEMA),
    "AppIcon-Red": ("#FF6A55", "#1A0B09"),
    "AppIcon-Teal": ("#5FD3CB", "#08171A"),
    "AppIcon-Silver": ("#DADDE4", "#121316"),
    "AppIcon-Ink": (CINEMA, AMBER),
}


def icon(ink, paper, motif=""):
    c = 512 - 50 * SCALE
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">'
            f'<rect width="1024" height="1024" fill="{paper}"/>'
            f'<g transform="translate({c:.1f},{c:.1f}) scale({SCALE})">{glyph(ink)}</g>'
            f'{motif.replace("{ink}", ink)}</svg>\n')


def render(svg, px, out):
    """SVG -> opaque PNG. sips keeps an alpha channel on PNG, so go through a top-quality JPEG to drop it."""
    with tempfile.TemporaryDirectory() as tmp:
        src, jpg = os.path.join(tmp, "icon.svg"), os.path.join(tmp, "icon.jpg")
        with open(src, "w") as f:
            f.write(svg)
        subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "100", "-z", str(px), str(px), src, "--out", jpg],
                       check=True, capture_output=True)
        subprocess.run(["sips", "-s", "format", "png", jpg, "--out", out], check=True, capture_output=True)


def write(name, svg):
    iconset = os.path.join(ASSETS, f"{name}.appiconset")
    preview = os.path.join(ASSETS, f"Preview-{name}.imageset")
    os.makedirs(iconset, exist_ok=True)
    os.makedirs(preview, exist_ok=True)
    render(svg, 1024, os.path.join(iconset, "icon.png"))
    render(svg, 240, os.path.join(preview, "preview.png"))
    with open(os.path.join(iconset, "Contents.json"), "w") as f:
        f.write('{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}')
    with open(os.path.join(preview, "Contents.json"), "w") as f:
        f.write('{"images":[{"filename":"preview.png","idiom":"universal"}],"info":{"author":"xcode","version":1}}')


def main():
    for name, (ink, paper) in COLOURWAYS.items():
        write(name, icon(ink, paper))
    for holiday, motif in MOTIFS.items():
        write(f"AppIcon-{holiday}", icon(AMBER, CINEMA, motif))
    render(icon(AMBER, CINEMA), 1024, os.path.join(ROOT, "Design/icon-1024.png"))
    print(f"wrote {len(COLOURWAYS) + len(MOTIFS)} icons")


if __name__ == "__main__":
    main()
