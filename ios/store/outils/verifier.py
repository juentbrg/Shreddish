#!/usr/bin/env python3
"""Contrôle du dossier App Store avant envoi : limites d'Apple, mots interdits, tailles des visuels, points encore ouverts."""
import pathlib, re, sys
from PIL import Image

STORE = pathlib.Path(__file__).resolve().parents[1]
FR = STORE / "textes/fr-FR"
read = lambda name: (FR / f"{name}.txt").read_text(encoding="utf-8")
errors = []


def check(ok, message):
    if not ok:
        errors.append(message)


for name, limit in {"nom": 30, "sous-titre": 30, "texte-promotionnel": 170, "description": 4000}.items():
    size = len(read(name))
    check(2 <= size <= limit, f"{name} : {size} caractères, {limit} au plus")
    print(f"{name:20} {size:5} / {limit}")
keywords = read("mots-cles")
check(len(keywords.encode()) <= 100, f"mots-clés : {len(keywords.encode())} octets, 100 au plus")
check(all(len(word) > 2 for word in keywords.split(",")), "mots-clés : plus de 2 caractères chacun")
title = set(re.findall(r"\w+", (read("nom") + " " + read("sous-titre")).lower()))
check(not title & set(keywords.split(",")), "mots-clés déjà présents dans le nom ou le sous-titre")
print(f"{'mots-cles':20} {len(keywords.encode()):5} / 100 octets")
notes = (STORE / "textes/notes-de-revue.txt").read_text(encoding="utf-8")
check(len(notes) <= 4000, f"notes de revue : {len(notes)} caractères, 4000 au plus")
print(f"{'notes de revue':20} {len(notes):5} / 4000")
for file in [*FR.glob("*.txt"), STORE / "textes/notes-de-revue.txt"]:
    check(not re.search(r"android|google|play store", file.read_text(encoding="utf-8"), re.I), f"{file.name} : autre plateforme citée (règle 2.3.10)")
for name in ("nom", "sous-titre", "texte-promotionnel"):
    check(not re.search(r"€|\d,\d\d", read(name)), f"{name} : prix cité (règle 2.3.7)")
check("/conditions" in read("description"), "description : lien vers les conditions d'utilisation manquant (règle 3.1.2)")
check("Apple Watch" in read("description"), "description : app Apple Watch non citée")

sizes = {"iphone-6.3": (1206, 2622), "iphone-6.9": (1320, 2868), "ipad-13": (2064, 2752), "montre": (416, 496)}
for folder, size in sizes.items():
    files = sorted((STORE / "captures" / folder).glob("*.png"))
    check(1 <= len(files) <= 10, f"{folder} : {len(files)} visuels, de 1 à 10 attendus")
    for file in files:
        image = Image.open(file)
        check(image.size == size and image.mode == "RGB", f"{folder}/{file.name} : {image.size} {image.mode}")
    print(f"{folder:20} {len(files):5} visuels {size[0]} × {size[1]}")
if any("julien-server.top" in file.read_text(encoding="utf-8") for file in FR.glob("*.txt")):
    print("À FAIRE : adresses du site à remplacer une fois le domaine acheté (outils/domaine.sh)")
print("\n".join(["ERREURS :", *errors]) if errors else "Dossier conforme.")
sys.exit(bool(errors))
