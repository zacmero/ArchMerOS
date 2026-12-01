importScripts("routing.js");

async function openOnDesktop(url) {
  try {
    return (await chrome.runtime.sendNativeMessage("org.archmeros.open_link", { url })).ok;
  } catch {
    return false;
  }
}

chrome.runtime.onMessage.addListener((url, sender, reply) => {
  if (sender.origin !== "https://chatgpt.com" || sender.frameId !== 0 ||
      !isExternalWebLink(url)) return false;

  openOnDesktop(url)
    .then(ok => ok || chrome.tabs.create({ url }))
    .then(() => reply(true), () => reply(false));
  return true;
});

// Buttons and context-menu actions can open a new tab without an anchor click.
chrome.webNavigation.onCreatedNavigationTarget.addListener(async event => {
  if (event.sourceFrameId !== 0 || !isExternalWebLink(event.url)) return;
  const source = await chrome.tabs.get(event.sourceTabId).catch(() => null);
  if (!source?.url?.startsWith("https://chatgpt.com/")) return;
  if (await openOnDesktop(event.url)) await chrome.tabs.remove(event.tabId).catch(() => {});
});
