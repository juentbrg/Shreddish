#!/usr/bin/env python3
"""Visuels de la fiche App Store : titre, champ de couleur festonné et capture dans un cadre, aux tailles exigées par Apple.

Usage : python3 ios/store/outils/visuels.py <dossier des captures brutes>   (Pillow et Google Chrome requis)
Sortie : ios/store/captures/{iphone-6.3,iphone-6.9,ipad-13,montre}, sans transparence (refusée par Apple), tailles vérifiées.
"""
import pathlib, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
from PIL import Image

STORE = pathlib.Path(__file__).resolve().parents[1]
ROOT = STORE.parents[1]
RAW = pathlib.Path(sys.argv[1]).resolve()
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
FONTS = ROOT / "ios/App/Resources/Fonts"
RADISH = ROOT / "tools/identity/radis.svg"
INK, CREAM, PAPER = "#1E2A22", "#FFF8F0", "#F5F1E8"

# capture, champ, couleur du titre, titre (une ligne par élément), mascotte
IPHONE = [
    ("repas", "#EDB63C", INK, ["Ta semaine de", "repas, calée sur", "tes macros"], True),
    ("generation", "#CB2C41", CREAM, ["Sept jours", "de repas, faits", "pour toi"], False),
    ("courses", "#1D5536", CREAM, ["Tes courses,", "déjà listées", "et chiffrées"], False),
    ("cuisine", "#F6C9AE", INK, ["Des recettes", "simples,", "pas à pas"], False),
    ("gouts", "#A9D8B5", INK, ["Tu aimes, tu", "bannis : tes", "menus suivent"], False),
    ("suivi", "#EDB63C", INK, ["Tes pesées", "affinent", "tes cibles"], False),
    ("foyer", "#C9B6EE", INK, ["Les mêmes", "repas pour tout", "le foyer"], False),
    ("cible", "#A9C9F0", INK, ["Tu sais d'où", "vient chaque", "calorie"], True),
]
IPAD = [
    ("repas", "#EDB63C", INK, ["Ta semaine de repas,", "calée sur tes macros"], True),
    ("generation", "#CB2C41", CREAM, ["Sept jours de repas,", "faits pour toi"], False),
    ("courses", "#1D5536", CREAM, ["Tes courses, déjà listées", "et chiffrées"], False),
    ("fiche", "#F6C9AE", INK, ["Des recettes simples,", "pas à pas"], False),
    ("gouts", "#C9B6EE", INK, ["Tu aimes, tu bannis :", "tes menus suivent"], False),
    ("suivi", "#A9D8B5", INK, ["Tes pesées affinent", "tes cibles"], False),
]
SIZES = {"iphone-6.3": (1206, 2622), "iphone-6.9": (1320, 2868), "ipad-13": (2064, 2752), "montre": (416, 496)}


def page(kind, shot, field, ink, lines, mascot):
    phone = kind == "iphone"
    title, top, width, rim, radius = (10.2, 51, 76, 1.7, 11.5) if phone else (6.4, 25.5, 79, 1.5, 4.2)
    edge = 96 if phone else 62  # bas du champ, derrière l'appareil
    scallop = 100 / (12 if phone else 20)
    island = '<i class="island"></i>' if phone else ""
    radish = f'<img class="radis" src="{RADISH.as_uri()}">' if mascot else ""
    spot = ("right:-1vw;top:29vw;width:27vw" if phone else "right:3vw;top:7.5vw;width:15.5vw")
    return f"""<!doctype html><meta charset="utf-8"><style>
@font-face {{ font-family: B; src: url("{(FONTS / 'BricolageGrotesque.ttf').as_uri()}"); font-weight: 200 800; }}
* {{ margin: 0; box-sizing: border-box; }}
body {{ width: 100vw; height: 100vh; overflow: hidden; background: {PAPER}; position: relative; }}
.champ {{ position: absolute; inset: 0 0 auto; height: {edge}vw; background: {field}; }}
.feston {{ position: absolute; left: 0; right: 0; top: {edge - 0.1}vw; height: {scallop / 2}vw;
  background: radial-gradient(circle at 50% 0, {field} {scallop / 2 - 0.05}vw, transparent {scallop / 2}vw) 0 0 / {scallop}vw 100%; }}
h1 {{ position: absolute; left: 0; right: 0; top: {8.5 if phone else 6.2}vw; text-align: center; color: {ink};
  font: 800 {title}vw/1.06 B; letter-spacing: -.02em; font-variation-settings: "opsz" 96; }}
.appareil {{ position: absolute; left: {(100 - width) / 2}vw; top: {top}vw; width: {width}vw; padding: {rim}vw; background: #14181A;
  border-radius: {radius}vw; box-shadow: 0 2.4vw 6vw rgba(20, 24, 26, .28); }}
.ecran {{ display: block; width: 100%; border-radius: {radius - rim}vw; }}
.island {{ position: absolute; left: 50%; top: {rim + 2.5}vw; width: 22.6vw; height: 6.6vw; margin-left: -11.3vw; background: #000; border-radius: 4vw; }}
.radis {{ position: absolute; {spot}; transform: rotate(14deg); }}
</style><div class="champ"></div><div class="feston"></div>{radish}<h1>{"<br>".join(lines)}</h1>
<div class="appareil"><img class="ecran" src="{(RAW / f'{kind}-{shot}.png').as_uri()}">{island}</div>"""


def render(job):
    folder, index, kind, spec = job
    width, height = SIZES[folder]
    out = STORE / "captures" / folder / f"{index:02d}-{spec[0]}.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        source, shot = pathlib.Path(tmp) / "page.html", pathlib.Path(tmp) / "page.png"
        source.write_text(page(kind, *spec), encoding="utf-8")
        subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--allow-file-access-from-files",
                        f"--user-data-dir={tmp}/chrome", "--force-device-scale-factor=1", f"--window-size={width},{height}",
                        "--virtual-time-budget=4000", f"--screenshot={shot}", source.as_uri()], check=True, capture_output=True)
        Image.open(shot).convert("RGB").save(out, optimize=True)
    return out


def main():
    jobs = [(f, i, "iphone", s) for f in ("iphone-6.3", "iphone-6.9") for i, s in enumerate(IPHONE, 1)]
    jobs += [("ipad-13", i, "ipad", s) for i, s in enumerate(IPAD, 1)]
    with ThreadPoolExecutor(4) as pool:
        made = list(pool.map(render, jobs))
    # Montre : captures telles quelles, sans cadre ni texte.
    for index, name in enumerate(("jour", "repas", "pesee"), 1):
        out = STORE / "captures/montre" / f"{index:02d}-{name}.png"
        out.parent.mkdir(parents=True, exist_ok=True)
        Image.open(RAW / f"montre-{name}.png").convert("RGB").save(out, optimize=True)
        made.append(out)
    for plan in ("annuel", "mensuel"):
        Image.open(RAW / f"abonnement-{plan}.png").convert("RGB").save(STORE / f"captures/verification-{plan}.png", optimize=True)
    for file in made:
        image = Image.open(file)
        assert image.size == SIZES[file.parent.name] and image.mode == "RGB", (file, image.size, image.mode)
    print(len(made), "visuels, tailles et transparence vérifiées,", sum(f.stat().st_size for f in made) // 1_000_000, "Mo")


main()
