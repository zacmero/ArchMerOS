// Keep account flows, ChatGPT navigation and signed attachments in this profile.
const appHosts = [
  "chatgpt.com", "auth.openai.com", "auth0.openai.com", "oaiusercontent.com",
  "accounts.google.com", "login.live.com", "login.microsoftonline.com", "appleid.apple.com",
];

function isExternalWebLink(value) {
  if (typeof value !== "string" || !/^https?:\/\//i.test(value) || !URL.canParse(value)) return false;
  const url = new URL(value);
  if (url.searchParams.has("client_id") &&
      (url.searchParams.has("redirect_uri") || url.searchParams.has("response_type"))) return false;
  return !appHosts.some(host => url.hostname === host || url.hostname.endsWith("." + host));
}
