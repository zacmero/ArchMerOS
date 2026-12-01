function openExternalLink(event) {
  if (!event.isTrusted || event.defaultPrevented || event.altKey ||
      event.button !== (event.type === "auxclick" ? 1 : 0)) return;
  const link = event.composedPath().find(el => el instanceof HTMLAnchorElement);
  if (!link || link.hasAttribute("download") || !isExternalWebLink(link.href)) return;

  event.preventDefault();
  event.stopImmediatePropagation();
  chrome.runtime.sendMessage(link.href);
}

for (const type of ["click", "auxclick"]) window.addEventListener(type, openExternalLink, true);
