// Back-office : aucun script inline (politique de sécurité du contenu stricte), tout passe par ce fichier.
document.addEventListener("DOMContentLoaded", () => {
  for (const link of document.querySelectorAll(".sidebar nav a")) {
    if (location.pathname.startsWith(link.getAttribute("href"))) link.classList.add("current");
  }
  for (const input of document.querySelectorAll("[data-autosubmit]")) {
    input.addEventListener("change", () => input.form.submit());
  }
});
// Formulaire d'ajout vidé après un envoi réussi.
document.addEventListener("htmx:afterRequest", (event) => {
  const form = event.target.closest("form[data-reset-on-success]");
  if (form && event.detail.successful) form.reset();
});
// Copie d'un code (invitation) : bouton `data-copy="<sélecteur>"`, libellé « Copié » un instant.
document.addEventListener("click", (event) => {
  const button = event.target.closest("[data-copy]");
  if (!button) return;
  const source = document.querySelector(button.dataset.copy);
  if (!source || !navigator.clipboard) return;
  navigator.clipboard.writeText(source.textContent.trim()).then(() => {
    const label = button.textContent;
    button.textContent = "Copié";
    setTimeout(() => { button.textContent = label; }, 1500);
  });
});
