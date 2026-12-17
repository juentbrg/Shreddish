"""Icône Android (spec 030, spec 032 S-12), tirée de l'icône iOS livrée (AppIcon.png, 1024 px).

L'icône iOS actuelle (fond tomate, S crème, point blé) n'est plus celle que trace draw_icon.py (fond vert) : les
couches sont donc extraites de l'image elle-même. Fond retiré ligne par ligne (dégradé vertical), puis :
- res/mipmap-*dpi/ic_launcher_foreground.png : S tranché, ombre, point, fond transparent, recentré et réduit pour
  tenir dans le cercle de 66 dp du canevas de 108 dp (zone sûre des icônes adaptatives) ;
- res/mipmap-*dpi/ic_launcher_monochrome.png : même silhouette, alpha seul (icônes à thème, Android 13+) ;
- res/drawable-*dpi/ic_notification.png : silhouette blanche 24 dp (petite icône des notifications) ;
- store/icon-512.png : icône Google Play 512 px, carrée, opaque (RGBA 32 bits).
Le fond (dégradé) est un vecteur : res/drawable/ic_launcher_background.xml (couleurs affichées en sortie).

Usage : python3 draw_android.py ios/App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png \
          android/app/src/main/res android/store
"""
import sys, math, os
from statistics import median
from PIL import Image

src, res_dir, store_dir = sys.argv[1], sys.argv[2], sys.argv[3]
icon = Image.open(src).convert("RGB")
N = icon.width
assert icon.size == (N, N)
px = icon.load()
CREAM, WHEAT = (255, 248, 240), (233, 194, 122)

# Fond de chaque ligne : médiane des bords gauche et droit.
rows = []
for y in range(N):
    edge = [px[x, y] for x in list(range(8)) + list(range(N - 8, N))]
    rows.append(tuple(median(c[i] for c in edge) for i in range(3)))

# Point : pixels proches de la couleur blé, pour choisir la couleur de premier plan.
dots = [(x, y) for y in range(0, N, 2) for x in range(0, N, 2)
        if sum(abs(px[x, y][i] - WHEAT[i]) for i in range(3)) < 30]
dcx, dcy = sum(p[0] for p in dots) / len(dots), sum(p[1] for p in dots) / len(dots)
dr = max(math.hypot(x - dcx, y - dcy) for x, y in dots) + 6

fg = Image.new("RGBA", (N, N))
sil = Image.new("L", (N, N))
fp, sp = fg.load(), sil.load()
for y in range(N):
    bg = rows[y]
    for x in range(N):
        p = px[x, y]
        if sum(p) < sum(bg):
            # Ombre : noir posé sur le fond.
            a = max(0.0, min(1.0, 1 - sum(p) / sum(bg)))
            fp[x, y] = (0, 0, 0, round(a * 255))
        else:
            color = WHEAT if math.hypot(x - dcx, y - dcy) < dr else CREAM
            a = max(0.0, min(1.0, (p[1] - bg[1]) / (color[1] - bg[1])))
            fp[x, y] = color + (round(a * 255),)
            sp[x, y] = round(a * 255)

# Play : l'icône iOS telle quelle, opaque.
os.makedirs(store_dir, exist_ok=True)
icon.resize((512, 512), Image.LANCZOS).convert("RGBA").save(os.path.join(store_dir, "icon-512.png"))

# Recentrage sur le cadre de la silhouette ; rayon ramené à 31 dp sur 108 dp.
x0, y0, x1, y1 = sil.point(lambda v: 255 if v > 8 else 0).getbbox()
mx, my = (x0 + x1) / 2, (y0 + y1) / 2
small = sil.resize((256, 256))
radius = max(math.hypot((x + 0.5) * N / 256 - mx, (y + 0.5) * N / 256 - my)
             for y in range(256) for x in range(256) if small.getpixel((x, y)) > 8) + N / 256
scale = (31 / 108 * N) / radius
def recentred(img, empty):
    scaled = img.resize((round(N * scale), round(N * scale)), Image.LANCZOS)
    out = Image.new(img.mode, (N, N), empty)
    out.paste(scaled, (round(N / 2 - mx * scale), round(N / 2 - my * scale)))
    return out
fg_c = recentred(fg, (0, 0, 0, 0))
mono_c = Image.new("RGBA", (N, N), (255, 255, 255, 0))
mono_c.putalpha(recentred(sil, 0))

densities = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
for name, f in densities.items():
    folder = os.path.join(res_dir, f"mipmap-{name}")
    os.makedirs(folder, exist_ok=True)
    size = round(108 * f)
    fg_c.resize((size, size), Image.LANCZOS).save(os.path.join(folder, "ic_launcher_foreground.png"))
    mono_c.resize((size, size), Image.LANCZOS).save(os.path.join(folder, "ic_launcher_monochrome.png"))

# Petite icône des notifications : silhouette blanche dans 20 dp sur 24 dp.
crop = sil.crop((x0, y0, x1, y1))
for name, f in densities.items():
    folder = os.path.join(res_dir, f"drawable-{name}")
    os.makedirs(folder, exist_ok=True)
    size, inner = round(24 * f), round(20 * f)
    k = inner / max(crop.size)
    alpha = crop.resize((max(1, round(crop.width * k)), max(1, round(crop.height * k))), Image.LANCZOS)
    a = Image.new("L", (size, size), 0)
    a.paste(alpha, ((size - alpha.width) // 2, (size - alpha.height) // 2))
    out = Image.new("RGBA", (size, size), (255, 255, 255, 0))
    out.putalpha(a)
    out.save(os.path.join(folder, "ic_notification.png"))

hexa = lambda c: "#FF%02X%02X%02X" % tuple(round(v) for v in c)
print("fond", hexa(rows[0]), "→", hexa(rows[-1]), "rayon", round(radius), "échelle", round(scale, 3))
