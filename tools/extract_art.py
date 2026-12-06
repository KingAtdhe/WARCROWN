"""Extract the SVG illustrations from the WARCROWN Art design canvas into game sprites.
Usage: python3 tools/extract_art.py <design project dir> <game repo dir>"""
import re, sys, os
src, dst = sys.argv[1], sys.argv[2]
ENEMY = {"#3B82F6": "#E5484D", "#2F6FE0": "#C53035", "#1E4FB0": "#8E1F25"}
def svgs(path):
    return re.findall(r'<svg[^>]*aria-label="([^"]+)"[^>]*>(.*?)</svg>', open(path).read(), re.S)
def write(path, vb, body):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    w, h = vb.split()[2:]
    open(path, "w").write(f'<svg xmlns="http://www.w3.org/2000/svg" width="{int(w)*2}" height="{int(h)*2}" viewBox="{vb}">{body}</svg>\n')
def enemy(body):
    for a, b in ENEMY.items(): body = body.replace(a, b)
    return body
cards = {"Knights":"knights","Archers":"archers","Spearmen":"spearmen","Shield Giant":"shield_giant","Wolf Pack":"wolf_pack","War Mage":"war_mage","Griffin Rider":"griffin_rider","Fireball":"fireball","Frost Burst":"frost_burst","Healing Banner":"healing_banner","Watch Tower":"watch_tower","War Drums":"war_drums"}
# One figure per sprite for cards that show a group.
UNIT_VIEW = {"knights":"20 0 170 165","archers":"22 28 76 132","spearmen":"20 4 48 152","shield_giant":"14 12 156 152","wolf_pack":"58 30 82 122","war_mage":"54 8 120 154","griffin_rider":"4 30 192 132","watch_tower":"52 0 96 166"}
n = 0
for label, body in svgs(os.path.join(src, "Units.dc.html")):
    name = label.replace(" card art", "")
    cid = cards[name]
    write(f"{dst}/assets/art/cards/{cid}.svg", "0 0 200 170", body)
    unit = re.sub(r'<rect width="200" height="170"[^>]*></rect>', "", body, count=1)
    if cid in UNIT_VIEW:
        write(f"{dst}/assets/art/units/{cid}_blue.svg", UNIT_VIEW[cid], unit)
        write(f"{dst}/assets/art/units/{cid}_red.svg", UNIT_VIEW[cid], enemy(unit))
    n += 1
for label, body in svgs(os.path.join(src, "Commanders.dc.html")):
    cid = "vael" if "Vael" in label else "kaela"
    write(f"{dst}/assets/art/commanders/{cid}_blue.svg", "0 0 360 460", body)
    write(f"{dst}/assets/art/commanders/{cid}_red.svg", "0 0 360 460", enemy(body))
    n += 1
crest = [b for l, b in svgs(os.path.join(src, "Main.dc.html")) if l == "WARCROWN crest"][0]
write(f"{dst}/assets/art/crest.svg", "0 0 168 190", crest)
open(f"{dst}/icon.svg","w").write('<svg xmlns="http://www.w3.org/2000/svg" width="192" height="192" viewBox="-12 -1 192 192"><rect x="-12" y="-1" width="192" height="192" rx="36" fill="#10162A"/>' + crest + '</svg>\n')
print("extracted", n, "illustrations")
