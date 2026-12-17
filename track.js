// One row per page view, written to our own database with the public key.
// No cookies, no IP, no identifier: path, referrer, browser language and the
// campaign tags we put on our own links. Read only by the service role.
(function () {
  try {
    var cfg = window.TABIBI_TRACK;
    if (!cfg || !cfg.url || !cfg.key) return;
    var q = new URLSearchParams(location.search);
    var body = {
      path: location.pathname.replace(/^\/tabibi/, "") || "/",
      referrer: document.referrer ? document.referrer.slice(0, 300) : null,
      lang: (navigator.language || "").slice(0, 12),
      utm_source: q.get("utm_source"),
      utm_medium: q.get("utm_medium"),
      utm_campaign: q.get("utm_campaign"),
      utm_content: q.get("utm_content")
    };
    fetch(cfg.url.replace(/\/$/, "") + "/rest/v1/page_views", {
      method: "POST",
      keepalive: true,
      headers: { apikey: cfg.key, "Content-Type": "application/json", Prefer: "return=minimal" },
      body: JSON.stringify(body)
    }).catch(function () {});
  } catch (e) {}
})();
