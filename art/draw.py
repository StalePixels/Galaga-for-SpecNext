#!/usr/bin/env python3
"""Draws card.png: a lit arcade marquee with original ship, insects and lettering."""
import os
from PIL import Image, ImageDraw
W, H = 258, 108
L = (0, 36, 72, 109, 145, 182, 218, 255)
c = lambda s: tuple(L[int(k)] for k in s)
WALL, FLOOR = (36, 36, 109), (0, 0, 72)
B = ((0, 8, 4, 10), (12, 4, 14, 6), (3, 11, 1, 9), (15, 7, 13, 5))
dith = lambda x, y, v: v * 16 > B[y & 3][x & 3] + .5

im = Image.new("RGB", (W, H), WALL)
d = ImageDraw.Draw(im)
d.rectangle((0, 82, W, H), fill=FLOOR)
P = im.load()
X0, Y0, X1, Y1 = 21, 12, 236, 71

# glow on the wall, two dithered steps
for y in range(82):
    for x in range(W):
        dx = max(X0 - x, 0, x - X1); dy = max(Y0 - y, 0, y - Y1)
        r = (dx * dx + dy * dy) ** .5
        if dith(x, y, 0.95 - r / 6): P[x, y] = c("225")
        elif dith(x, y, 1.0 - r / 11): P[x, y] = c("124")
# soft shadow on the floor
for y in range(83, 95):
    for x in range(W):
        r = ((x - 128.5) / 112) ** 2 + ((y - 88) / 6) ** 2
        if dith(x, y, (1 - r) * 1.6): P[x, y] = c("001")

# a little of the panel's violet on the floor, by the wall
for y in range(82, 86):
    for x in range(W):
        if dith(x, y, (1 - abs(x - 128.5) / 118) * (86 - y) / 5): P[x, y] = c("103")

# hanging brackets
for bx in (58, 194):
    d.rectangle((bx, 0, bx + 5, Y0), fill=c("222"))
    d.line((bx + 1, 0, bx + 1, Y0), fill=c("555"))
    d.line((bx + 5, 0, bx + 5, Y0), fill=c("111"))

# light box: metal case, then the lit panel
d.rectangle((X0, Y0, X1, Y1), fill=c("111"))
d.rectangle((X0 + 1, Y0 + 1, X1 - 1, Y1 - 1), fill=c("333"))
d.line((X0 + 1, Y0 + 1, X1 - 1, Y0 + 1), fill=c("666"))
d.line((X0 + 1, Y0 + 1, X0 + 1, Y1 - 1), fill=c("555"))
d.line((X0 + 1, Y1 - 1, X1 - 1, Y1 - 1), fill=c("222"))
px0, py0, px1, py1 = X0 + 4, Y0 + 4, X1 - 4, Y1 - 4
d.rectangle((px0 - 1, py0 - 1, px1 + 1, py1 + 1), fill=c("001"))
bands = ["002", "003", "103", "204", "204", "305", "406"]
for y in range(py0, py1 + 1):
    for x in range(px0, px1 + 1):
        v = (y - py0) / (py1 - py0) * (len(bands) - 1)
        i = int(v)
        if i < len(bands) - 1 and dith(x, y, v - i): i += 1
        P[x, y] = c(bands[i])
for n in range(46):
    x = px0 + 2 + (n * 73 + n * n * 11) % (px1 - px0 - 3)
    y = py0 + 1 + (n * 29 + n * n * 5) % 33
    P[x, y] = c(("777", "577", "775", "447")[n % 4])

# title, 21x26 letters with 6 px strokes and cut corners
SW, SH = 21, 26
def glyph(ch):
    g = Image.new("1", (SW, SH)); q = ImageDraw.Draw(g)
    w, h = SW - 1, SH - 1
    if ch == "G":
        q.polygon([(5, 0), (w, 0), (w, 5), (8, 5), (5, 8), (5, 17), (8, 20), (15, 20), (15, 16),
                   (10, 16), (10, 11), (w, 11), (w, h), (5, h), (0, h - 5), (0, 5)], fill=1)
    if ch == "L":
        q.polygon([(0, 0), (5, 0), (5, 20), (w - 2, 20), (w - 2, h), (0, h)], fill=1)
    if ch == "A":
        q.polygon([(7, 0), (13, 0), (w, 12), (w, h), (15, h), (15, 20), (5, 20), (5, h), (0, h), (0, 12)], fill=1)
        q.polygon([(10, 6), (14, 13), (14, 15), (6, 15), (6, 13)], fill=0)
    return g
word = "GALAGA"
adv = [23, 23, 21, 23, 23, 21]
mask = Image.new("1", (W, H)); x = 129 - sum(adv) // 2
TY = 18
for ch, a in zip(word, adv):
    mask.paste(1, (x, TY), glyph(ch)); x += a
M = mask.load()
def near(x, y, r):
    return any(M[i, j] for i in range(x - r, x + r + 1) for j in range(y - r, y + r + 1))
for y in range(TY - 2, TY + SH + 4):
    for x in range(50, 208):
        if M[x, y]: continue
        if near(x, y, 1) or M[x - 2, y - 2] or M[x - 1, y - 2]: P[x, y] = c("001")
ramp = ["777", "776", "775", "773", "772", "761", "750", "740", "730"]
for y in range(TY, TY + SH):
    for x in range(50, 208):
        if not M[x, y]: continue
        v = (y - TY) / (SH - 1) * (len(ramp) - 1); i = int(v)
        if i < len(ramp) - 1 and dith(x, y, v - i): i += 1
        col = ramp[i]
        if not M[x, y - 1] or not M[x - 1, y]: col = "777"
        elif not M[x, y + 1] or not M[x + 1, y]: col = "610"
        P[x, y] = c(col)

def sprite(rows, pal, cx, top, mirror=True):
    """rows hold the left half and centre column."""
    pts = {}
    for j, r in enumerate(rows):
        full = r + r[-2::-1] if mirror else r
        for i, k in enumerate(full):
            if k != ".": pts[cx - len(full) // 2 + i, top + j] = pal[k]
    for (x, y) in pts:
        for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            if (x + a, y + b) not in pts: P[x + a, y + b] = c("001")
    for p, k in pts.items(): P[p] = c(k)

# original ship: a broad white and red delta with a blue canopy and twin engines
SHIP = [
"............w", "............w", "...........wh", "...........wh", "..........wcb",
"..........wcb", ".........wwcb", ".........wwcc", "....g....wwww", "....g...gwwws",
"....g..ggwwws", "...gg.gggwwss", "...ggggGgwwss", "..gggggGgwwss", ".ggggGGGgwsss",
"ggggGGG.owsso", "gGGG...ooo.oo", "G......yoy..o", ".......yyy...", "........y...."]
sprite(SHIP, dict(w="777", h="677", c="037", b="014", g="711", G="500", s="455", o="720", y="771"), 129, 47)

# original beetle: rounded shell with a lit left side, lantern eyes, hooked legs
BEETLE = [
"....k.........",
".....k........",
"......k...tttt",
"......kktttttt",
"k......tteettt",
"k.....tteeyttt",
".k....tteeyttt",
".kk...tttttttt",
"..kkk..ttttttt",
"....kk.nnnnnnn",
".....ssssssssn",
"....sshhsssssn",
".kkkshhssssssn",
"k..kshhsssssSn",
"k...shsssSSssn",
"....sssssSSssn",
"..kkssssssssSn",
".k.kksssssssSn",
".k....ssSSssSn",
"k.....sssSSsSn",
".......ssssSSn",
"........sSSSSn",
"..........SSSn"]
sprite(BEETLE, dict(k="567", t="066", e="770", y="730", s="375", S="254", h="777", n="033"), 43, 27)
# original flyer: swept wings with lit panels, striped body
MOTH = [
".......k.......",
"........k......",
".........k...bb",
"pp........k.bbb",
"pppp.......beeb",
"pLLppp.....beeb",
"pLLLLppp...bbbb",
".pLLLLLppp..ooo",
".pPLLLLLLppoooo",
"..pPPLLLLLPbbbb",
"..pPPPPLLLPbbbb",
"...pPPPPPPPoooo",
"....ppPPPPPoooo",
"......pppPPbbbb",
".....ppPPPp.bbb",
"....pPLLPp..ooo",
"...pPLLPp...ooo",
"...pPLPp.....bb",
"...pPPp......bb",
"....pp........o"]
sprite(MOTH, dict(k="667", p="711", P="500", L="776", b="026", e="770", o="777"), 215, 28)
# escorts: small versions of the two large insects
BEETLET = ["..k.....", "...k.ttt", "k...teet", ".k.ttttt", "..kssssn", "...shssn", ".kkshssn", "k..ssSsn", "...ssSsn", ".kk.sSsn", "k....ssn"]
FLYLET = ["....k...", ".....kbb", "pp...beb", "pLpp.bbb", "pLLLpooo", ".pLLPbbb", "..pPPooo", "...pPbbb", "..pLPooo", "..pLp.bb", "...p...o"]
for x in (76, 182):
    sprite(FLYLET, dict(k="667", p="137", P="025", L="467", b="710", e="777", o="770"), x, 53)
for x in (100, 158):
    sprite(BEETLET, dict(k="567", t="066", e="770", s="375", S="254", h="777", n="033"), x, 53)
im.save(os.path.join(os.path.dirname(os.path.abspath(__file__)), "card.png"))
