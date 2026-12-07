# Polices

TTF d'origine (OFL, sans nom réservé) : back-office. Site public : versions `.woff` réduites (648 Ko → 152 Ko),
latin seul, axes inutiles figés. Régénérer après un changement de TTF :

```sh
U="U+0000-00FF,U+0131,U+0152-0153,U+02BB-02BC,U+02C6,U+02DA,U+02DC,U+2000-206F,U+2074,U+20AC,U+2122,U+2190-2199,U+2212,U+2215,U+FEFF,U+FFFD"
python3 -m fontTools.varLib.instancer BricolageGrotesque.ttf wdth=100 wght=500:800 -o /tmp/b.ttf
python3 -m fontTools.varLib.instancer DMSans.ttf wght=400:800 -o /tmp/d.ttf
python3 -m fontTools.subset /tmp/b.ttf --unicodes="$U" --layout-features='*' --flavor=woff --output-file=BricolageGrotesque.woff
python3 -m fontTools.subset /tmp/d.ttf --unicodes="$U" --layout-features='*' --flavor=woff --output-file=DMSans.woff
```
