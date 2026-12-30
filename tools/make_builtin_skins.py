#!/usr/bin/env python3
"""Generates the three built-in skin folders (info.json + landscape-ipad.pdf) in Resources/skins.
Usage: python3 tools/make_builtin_skins.py [output dir, default Resources/skins]
The art is white, translucent and drawn on a 1024 x 768 page (the skin mapping size)."""
import json, os, sys
from reportlab.pdfgen import canvas

W, H = 1024, 768
OUT = sys.argv[1] if len(sys.argv) > 1 else "Resources/skins"

def layout(kind):
    """Rects in top-left origin map coordinates, like the original on-screen pads."""
    s = 72.0
    dy = 0.0
    if kind == "novel":
        dy = max(0.0, min(H * 0.22, H - 40 - 3 * s - 110))
    pcx, pcy = 40 + 1.5 * s, H - 40 - 1.5 * s - dy
    fcx, fcy = W - 40 - 1.5 * s, pcy
    sh_y = (pcy - 1.5 * s - 64) if kind == "novel" else 20
    L = {
        "menu": (W / 2 - 45, 14, 90, 34),
        "l": (40, sh_y, 100, 50), "r": (W - 140, sh_y, 100, 50),
        "select": (W / 2 - 110, H - 60 - dy, 100, 40), "start": (W / 2 + 10, H - 60 - dy, 100, 40),
        "triangle": (fcx - s / 2, fcy - s - s / 2, s, s), "cross": (fcx - s / 2, fcy + s - s / 2, s, s),
        "square": (fcx - s - s / 2, fcy - s / 2, s, s), "circle": (fcx + s - s / 2, fcy - s / 2, s, s),
    }
    if kind != "platformer":
        L["dpad"] = (pcx - 1.5 * s, pcy - 1.5 * s, 3 * s, 3 * s)
    else:
        L["leftStick"] = (0, H * 0.4, W * 0.36, H * 0.6)
    return L, (pcx, pcy), s

def draw(kind, path):
    L, pc, s = layout(kind)
    c = canvas.Canvas(path, pagesize=(W, H))
    def y(v): return H - v                          # PDF origin is bottom-left
    def style(fill=0.36):
        c.setFillColorRGB(1, 1, 1, alpha=fill); c.setStrokeColorRGB(1, 1, 1, alpha=1); c.setLineWidth(2)
    def pill(r, text, size):
        x, yy, w, h = r; style()
        c.roundRect(x, y(yy + h), w, h, min(10, h / 2), stroke=1, fill=1)
        c.setFillColorRGB(1, 1, 1, alpha=1); c.setFont("Helvetica-Bold", size)
        c.drawCentredString(x + w / 2, y(yy + h / 2) - size * 0.35, text)
    def glyph(cx, cy, kind_, r):
        c.setStrokeColorRGB(1, 1, 1, alpha=1); c.setFillColorRGB(1, 1, 1, alpha=0); c.setLineWidth(3)
        if kind_ == "circle": c.circle(cx, y(cy), r, stroke=1, fill=0)
        elif kind_ == "square": c.rect(cx - r, y(cy) - r, 2 * r, 2 * r, stroke=1, fill=0)
        elif kind_ == "cross": c.line(cx - r, y(cy) - r, cx + r, y(cy) + r); c.line(cx - r, y(cy) + r, cx + r, y(cy) - r)
        elif kind_ == "triangle":
            p = c.beginPath(); p.moveTo(cx, y(cy) + r); p.lineTo(cx - r, y(cy) - r * 0.8); p.lineTo(cx + r, y(cy) - r * 0.8); p.close(); c.drawPath(p, stroke=1, fill=0)
    def arrow(cx, cy, dx, dy, r):
        c.setFillColorRGB(1, 1, 1, alpha=1)
        p = c.beginPath()
        if dx == 0: p.moveTo(cx, y(cy + dy * r)); p.lineTo(cx - r, y(cy - dy * r * 0.6)); p.lineTo(cx + r, y(cy - dy * r * 0.6))
        else: p.moveTo(cx + dx * r, y(cy)); p.lineTo(cx - dx * r * 0.6, y(cy) - r); p.lineTo(cx - dx * r * 0.6, y(cy) + r)
        p.close(); c.drawPath(p, stroke=0, fill=1)
    # shoulder, select/start, menu
    pill(L["l"], "L1", 20); pill(L["r"], "R1", 20)
    pill(L["select"], "SELECT", 15); pill(L["start"], "START", 15)
    pill(L["menu"], "MENU", 15)
    # face buttons
    for name in ("triangle", "square", "circle", "cross"):
        x, yy, w, h = L[name]; style(); c.circle(x + w / 2, y(yy + h / 2), w / 2 - 1, stroke=1, fill=1)
        glyph(x + w / 2, yy + h / 2, name, w * 0.22)
    if kind != "platformer":
        pcx, pcy = pc
        for dx, dy in ((0, -1), (0, 1), (-1, 0), (1, 0)):
            cx, cy = pcx + dx * s, pcy + dy * s; style()
            c.roundRect(cx - s / 2 + 1, y(cy) - s / 2 + 1, s - 2, s - 2, 10, stroke=1, fill=1)
            arrow(cx, cy, dx, dy, s * 0.17)
    else:
        pcx, pcy = pc; r = s * 1.3                  # faint ring: where the floating stick rests
        c.setStrokeColorRGB(1, 1, 1, alpha=0.8); c.setFillColorRGB(1, 1, 1, alpha=0.14); c.setLineWidth(2)
        c.circle(pcx, y(pcy), r, stroke=1, fill=1)
        c.setFillColorRGB(1, 1, 1, alpha=0.55); c.circle(pcx, y(pcy), r * 0.45, stroke=0, fill=1)
    c.showPage(); c.save()
    return L

def info(name, kind, L):
    rect = lambda r: {"x": round(r[0], 1), "y": round(r[1], 1), "width": round(r[2], 1), "height": round(r[3], 1)}
    lay = {"mappingSize": {"width": W, "height": H}, "extendedEdges": {"left": 10, "top": 10, "bottom": 10, "right": 10}}
    for k, r in L.items():
        lay[k] = rect(r)
    if "dpad" in lay: lay["dpad"]["extendedEdges"] = {"left": 40, "top": 40, "bottom": 40, "right": 40}
    if "leftStick" in lay:     # a floating stick: the rect is the touch zone, the ring appears where the thumb lands
        lay["leftStick"]["floating"] = True
        lay["leftStick"]["radius"] = 94
        lay["leftStick"]["rest"] = {"x": 148, "y": 620}
        lay["leftStick"]["extendedEdges"] = {"left": 0, "top": 0, "bottom": 0, "right": 0}
    return {"name": name, "identifier": "com.cathode." + kind, "type": 0, "debug": False,
            "landscape": {"translucent": True, "assets": {"Resizable iPad": "landscape-ipad.pdf"},
                          "layouts": {"Resizable iPad": lay}}}

for name, kind in (("Fight and 2D scroll", "fight"), ("3D Platformers", "platformer"), ("Visual Novels", "novel")):
    d = os.path.join(OUT, name); os.makedirs(d, exist_ok=True)
    L = draw(kind, os.path.join(d, "landscape-ipad.pdf"))
    with open(os.path.join(d, "info.json"), "w") as f: json.dump(info(name, kind, L), f, indent=2)
    print("wrote", d)
