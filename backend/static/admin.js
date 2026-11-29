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
