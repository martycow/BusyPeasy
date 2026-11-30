"""Pixel icons added to Presets/icons.json. "." empty, "#" = the layer color, letters = fixed colors (see ARCHITECTURE.md)."""
import math


def art(text):
    rows = [r.strip() for r in text.strip().splitlines()]
    width = max(len(r) for r in rows)
    return [r.ljust(width, ".") for r in rows]


ICONS = {}


def add(name, text):
    ICONS[name] = art(text)


# ---- weather
add("cloud-moon", """
.....ll.
....ll..
..ww.ll.
.wwwww..
wwwwwww.
wwwwwww.
.wwwww..
""")
add("drizzle", """
..ee....
.eeeee..
eeeeeee.
eeeeeee.
........
..c...c.
....c...
""")
add("rain-heavy", """
..ee....
.eeeee..
eeeeeee.
eeeeeee.
c.c.c.c.
.c.c.c..
c.c.c.c.
""")
add("snow-heavy", """
..ee....
.eeeee..
eeeeeee.
eeeeeee.
w.w.w.w.
.w.w.w..
w.w.w.w.
""")
add("hail", """
..ee....
.eeeee..
eeeeeee.
eeeeeee.
.w..y...
...yy.w.
.w..y...
""")
add("thermo", """
..w...
.w.w..
.w.w..
.wrw..
.wrw..
wrrrw.
.www..
""")
add("umbrella", """
..ccc...
.ccccc..
ccccccc.
...e....
...e....
.e.e....
..e.....
""")
add("sunrise", """
...o....
..ooo...
.o.o.o..
........
..yyy...
.yyyyy..
eeeeeee.
""")
add("sunset", """
...o....
.o.o.o..
..ooo...
...o....
..yyy...
.yyyyy..
eeeeeee.
""")
add("leaf", """
....ggg.
..ggggg.
.gggtgg.
.ggtggg.
.gtggg..
.tggg...
t.......
""")
add("gauge", """
..###...
.#...#..
#...#.#.
#..#..#.
#.....#.
.#...#..
..###...
""")

# ---- arrows and trends
add("trend-up", """
....###.
.....##.
....#.#.
...#....
#.#.....
.#......
""")
add("trend-down", """
.#......
#.#.....
...#....
....#.#.
.....##.
....###.
""")
add("right", """
...#....
....#...
.....#..
#######.
.....#..
....#...
...#....
""")
add("left", """
...#....
..#.....
.#......
#######.
.#......
..#.....
...#....
""")

# ---- media and devices
add("volume", """
...#....
..##.#..
####..#.
####..#.
####..#.
..##.#..
...#....
""")
add("volume-off", """
...#....
..##....
####r.r.
####.r..
####r.r.
..##....
...#....
""")
add("headphones", """
..###...
.#...#..
#.....#.
#.....#.
##...##.
##...##.
##...##.
""")
add("camera", """
........
####....
####.##.
#######.
#######.
####.##.
####....
""")
add("keyboard", """
........
########
#.#.#.##
########
##.#.#.#
#......#
########
""")
add("app", """
#######.
#######.
#.....#.
#.....#.
#.....#.
#######.
""")
add("laptop", """
.#####..
.#...#..
.#...#..
.#####..
........
#######.
""")
add("globe", """
..###...
.#.#.#..
#..#..#.
#######.
#..#..#.
.#.#.#..
..###...
""")
add("wifi-off", """
.#####..
#.....#.
..###...
.#...#..
r.r.....
.r......
r.r.....
""")
add("rss", """
ooooo...
.....o..
ooo...o.
...o..o.
oo..o.o.
oo..o.o.
""")
add("chat", """
#######.
#.....#.
#.....#.
#######.
..##....
..#.....
""")
add("power", """
...#....
.#.#.#..
#..#..#.
#.....#.
#.....#.
.#...#..
..###...
""")
add("bulb-off", """
..eee...
.e...e..
.e...e..
.e...e..
..eee...
..eee...
..eee...
""")
add("chart", """
#.......
#....#..
#..#.#..
#.##.#..
#.####..
#######.
""")

# ---- status marks
add("warn", """
...y....
..yyy...
..yky...
.yykyy..
.yyyyy..
yyykyyy.
yyyyyyy.
""")
add("noentry", """
..rrr...
.rrrrr..
rrrrrrr.
rwwwwwr.
rrrrrrr.
.rrrrr..
..rrr...
""")
add("focus", """
..###...
.#...#..
#..#..#.
#.###.#.
#..#..#.
.#...#..
..###...
""")
add("user", """
..###...
..###...
..###...
........
.#####..
#######.
#######.
""")
add("hourglass", """
#######.
.#yyy#..
..#y#...
...#....
..#.#...
.#.y.#..
#######.
""")
add("flag", """
#rrrrr..
#rrrrr..
#rrrrr..
#.......
#.......
#.......
#.......
""")
add("pin", """
.rrr....
rrrrr...
rrwrr...
rrrrr...
.rrr....
..r.....
..r.....
""")
add("zzz", """
####....
..#.....
.#..###.
####.#..
....###.
""")

# ---- finance
add("coin", """
..aaa...
.ayyya..
ayyayya.
ayyayya.
ayyayya.
.ayyya..
..aaa...
""")
add("eth", """
...l....
..lll...
.lllll..
vvvvvvv.
.vvvvv..
..vvv...
...v....
""")

# ---- fun
add("coin-heads", """
..yyy...
.yaaay..
yayyyay.
yayayay.
yayyyay.
.yaaay..
..yyy...
""")
add("coin-tails", """
..yyy...
.yyayy..
yyaayyy.
yyyayyy.
yyyayyy.
.yaaay..
..yyy...
""")
add("rock", """
........
..eee...
.eeeee..
eeeedee.
eedeeee.
.eeeee..
........
""")
add("scissors", """
e....e..
.e..e...
..ee....
..ee....
.r..r...
r.rr.r..
.r..r...
""")
add("paper", """
wwwww...
w...ww..
w.ee.w..
w....w..
w.ee.w..
w....w..
wwwwww..
""")
add("ghost", """
..www...
.wwwww..
wbwwbww.
wwwwwww.
wwwwwww.
wwwwwww.
w.w.w.w.
""")
add("ghost-red", """
..rrr...
.rrrrr..
rwrrwrr.
rrrrrrr.
rrrrrrr.
rrrrrrr.
r.r.r.r.
""")
add("smile", """
.yyyyy..
yyyyyyy.
yykykyy.
yyyyyyy.
ykyyyky.
yykkkyy.
.yyyyy..
""")
add("invader-0", """
...gg...
..gggg..
.gggggg.
gg.gg.gg
gggggggg
..g..g..
.g.gg.g.
g.g..g.g
""")
add("invader-1", """
...gg...
..gggg..
.gggggg.
gg.gg.gg
gggggggg
.g.gg.g.
g......g
.g....g.
""")
ICONS["alien"] = ICONS["invader-0"]
add("pac-0", """
..yyy...
.yyyyy..
yyyy....
yyy.....
yyyy....
.yyyyy..
..yyy...
""")
add("pac-1", """
..yyy...
.yyyyy..
yyyyyyy.
yyyyyyy.
yyyyyyy.
.yyyyy..
..yyy...
""")
add("heart-0", """
.rr.rr..
rrrrrrr.
rrrrrrr.
.rrrrr..
..rrr...
...r....
........
""")
add("heart-1", """
........
..r.r...
.rrrrr..
.rrrrr..
..rrr...
...r....
........
""")
add("cow-0", """
w.....w.
wwwwwww.
wkwwwkw.
wwwwwww.
.ppppp..
.pkpkp..
.ppppp..
""")
add("cow-1", """
w.....w.
wwwwwww.
wwwwwww.
wwwwwww.
.ppppp..
.pkpkp..
.ppppp..
""")
add("cat", """
o.....o.
oo...oo.
ooooooo.
okoooko.
ooopooo.
.ooooo..
""")
add("tree", """
...y....
...g....
..ggg...
..ggg...
.ggggg..
ggggggg.
...n....
""")
add("gift", """
.rr.rr..
..rrr...
yyyryyy.
bbbrbbb.
bbbrbbb.
bbbrbbb.
""")
add("rocket", """
...w....
..www...
..wbw...
..www...
.rwwwr..
.r.o.r..
...y....
""")
add("ball8", """
..ddd...
.ddddd..
ddwwwdd.
ddwkwdd.
ddwwwdd.
.ddddd..
..ddd...
""")
add("rainbow", """
..rrrrr...
.rooooor..
rooyyyoor.
royygyyor.
roy...yor.
roy...yor.
""")


def dice(n):
    pips = {1: [4], 2: [0, 8], 3: [0, 4, 8], 4: [0, 2, 6, 8], 5: [0, 2, 4, 6, 8], 6: [0, 2, 3, 5, 6, 8]}[n]
    rows = [["w"] * 7 for _ in range(7)]
    for corner in ((0, 0), (0, 6), (6, 0), (6, 6)):
        rows[corner[0]][corner[1]] = "."
    for p in pips:
        rows[1 + (p // 3) * 2][1 + (p % 3) * 2] = "k"
    return ["".join(r) + "." for r in rows]


for n in range(1, 7):
    ICONS["dice-%d" % n] = dice(n)


def moon(phase):
    """Phase 0 = new, 2 = first quarter (right half lit, as seen from the north), 4 = full, 6 = last quarter."""
    angle = phase * math.pi / 4
    rows = []
    for y in range(7):
        row = ""
        for x in range(7):
            dx, dy = x - 3, y - 3
            if dx * dx + dy * dy > 10.5:
                row += "."
                continue
            half = math.sqrt(max(0.01, 10.5 - dy * dy))
            pos = dx / half
            if phase == 0:
                lit = False
            elif phase == 4:
                lit = True
            elif phase < 4:
                lit = pos > math.cos(angle) + 0.05
            else:
                lit = pos < -math.cos(angle) - 0.05
            row += "l" if lit else "d"
        rows.append(row + ".")
    return rows


for p in range(8):
    ICONS["moon-%d" % p] = moon(p)
