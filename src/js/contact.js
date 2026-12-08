// Assembled here so the address is not in the page source for harvesters.
{
  const slot = document.getElementById("email");
  const link = document.createElement("a");
  const address = `${slot.dataset.user}@${slot.dataset.domain}`;
  link.href = `mailto:${address}`;
  link.textContent = `Email ${address}`;
  slot.replaceChildren(link);
}
