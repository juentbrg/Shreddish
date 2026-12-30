// Liste de courses reçue par lien (spec 037). La liste est après le « # » : jamais envoyée au serveur. Texte seulement,
// aucune requête ; coches gardées dans ce navigateur.
(() => {
  const MAX_BYTES = 65536, MAX_LINES = 400, KEPT = 5, KEY = "shreddish-listes";
  const TEXTS = {
    fr: { note: "Envoyée depuis Shreddish par la personne qui t'a donné ce lien. Tes coches restent sur cet appareil.",
          count: (n, of) => `${n} sur ${of} dans le panier`, bad: "Ce lien est incomplet ou trop ancien. Demande un nouveau lien." },
    en: { note: "Sent from Shreddish by the person who gave you this link. Your ticks stay on this device.",
          count: (n, of) => `${n} of ${of} in the basket`, bad: "This link is incomplete or too old. Ask for a new one." },
    es: { note: "Enviada desde Shreddish por la persona que te dio este enlace. Lo que marques se queda en este dispositivo.",
          count: (n, of) => `${n} de ${of} en la cesta`, bad: "Este enlace está incompleto o es demasiado antiguo. Pide uno nuevo." },
    de: { note: "Aus Shreddish gesendet von der Person, die dir diesen Link gegeben hat. Deine Häkchen bleiben auf diesem Gerät.",
          count: (n, of) => `${n} von ${of} im Korb`, bad: "Dieser Link ist unvollständig oder zu alt. Bitte um einen neuen." },
    it: { note: "Inviata da Shreddish dalla persona che ti ha dato questo link. Le spunte restano su questo dispositivo.",
          count: (n, of) => `${n} di ${of} nel cestino`, bad: "Questo link è incompleto o troppo vecchio. Chiedine uno nuovo." },
  };
  const $ = (id) => document.getElementById(id);

  const inflate = async (payload) => {
    if (!/^[A-Za-z0-9_-]+$/.test(payload) || payload.length > MAX_BYTES) throw new Error("lien");
    const raw = Uint8Array.from(atob(payload.replaceAll("-", "+").replaceAll("_", "/")), (c) => c.charCodeAt(0));
    const reader = new Blob([raw]).stream().pipeThrough(new DecompressionStream("deflate-raw")).getReader();
    const parts = [];
    let size = 0;
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.length;
      if (size > MAX_BYTES) { reader.cancel(); throw new Error("taille"); }
      parts.push(value);
    }
    return new TextDecoder("utf-8", { fatal: true }).decode(await new Blob(parts).arrayBuffer());
  };

  const check = (list) => {
    const text = (value) => typeof value === "string" && value.length <= 300;
    const ok = list?.v === 1 && text(list.t) && Array.isArray(list.r) && list.r.length > 0 &&
      list.r.every((aisle) => Array.isArray(aisle) && text(aisle[0]) && Array.isArray(aisle[1]) && aisle[1].every(text)) &&
      list.r.reduce((sum, aisle) => sum + aisle[1].length, 0) <= MAX_LINES;
    if (!ok) throw new Error("format");
    return list;
  };

  // Empreinte courte du lien : retrouve les coches sans garder la liste.
  const digest = (text) => {
    let hash = 0x811c9dc5;
    for (let i = 0; i < text.length; i++) hash = Math.imul(hash ^ text.charCodeAt(i), 0x01000193);
    return `${text.length}-${(hash >>> 0).toString(36)}`;
  };
  const saved = () => { try { return JSON.parse(localStorage.getItem(KEY)) ?? []; } catch { return []; } };
  const save = (id, done) => {
    try {
      const others = saved().filter((entry) => entry[0] !== id);
      localStorage.setItem(KEY, JSON.stringify([[id, done], ...others].slice(0, KEPT)));
    } catch { /* navigation privée : coches perdues à la fermeture */ }
  };

  const make = (tag, className, text) => {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined) node.textContent = text;
    return node;
  };

  const show = (list, id) => {
    const words = TEXTS[list.l] ?? TEXTS.fr;
    document.documentElement.lang = TEXTS[list.l] ? list.l : "fr";
    document.title = `${list.t} · Shreddish`;
    $("liste-title").textContent = list.t;
    $("liste-note").textContent = words.note;
    const done = new Set(saved().find((entry) => entry[0] === id)?.[1] ?? []);
    const total = list.r.reduce((sum, aisle) => sum + aisle[1].length, 0);
    const count = () => { $("liste-count").textContent = words.count(done.size, total); };
    let index = 0;
    $("liste-aisles").replaceChildren(...list.r.map(([aisle, lines]) => {
      const section = make("section");
      const rows = make("ul");
      for (const line of lines) {
        const rank = index++;
        const box = make("input");
        box.type = "checkbox";
        box.checked = done.has(rank);
        box.addEventListener("change", () => {
          if (box.checked) done.add(rank); else done.delete(rank);
          save(id, [...done]);
          count();
        });
        const label = make("label");
        label.append(box, make("span", "", line));
        const row = make("li");
        row.append(label);
        rows.append(row);
      }
      section.append(make("h2", "", aisle), rows);
      return section;
    }));
    $("liste-count").hidden = false;
    count();
  };

  const load = async () => {
    const payload = location.hash.slice(1);
    if (!payload) return;
    try {
      show(check(JSON.parse(await inflate(payload))), digest(payload));
    } catch {
      const words = TEXTS[navigator.language?.slice(0, 2)] ?? TEXTS.fr;
      $("liste-aisles").replaceChildren();
      $("liste-count").hidden = true;
      $("liste-note").textContent = words.bad;
    }
  };
  addEventListener("hashchange", load);
  load();
})();
