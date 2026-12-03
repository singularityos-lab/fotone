const MSG = {};
for (const k in MESSAGES) MSG[k.toLowerCase()] = MESSAGES[k];
const port = window.webkit.messageHandlers["fotoneExt_" + ID];
const call = async (req) => {
  const r = JSON.parse(await port.postMessage(JSON.stringify(req)));
  if (r && r.error) throw new Error(r.error);
  return r;
};
const wrap = (p, cb) => {
  if (typeof cb !== "function") return p;
  p.then((v) => cb(v), (e) => { runtime.lastError = { message: String(e && e.message || e) }; try { cb(); } finally { runtime.lastError = undefined; } });
};
const event = (list) => ({
  addListener: (f) => { if (!list.includes(f)) list.push(f); },
  removeListener: (f) => { const i = list.indexOf(f); if (i >= 0) list.splice(i, 1); },
  hasListener: (f) => list.includes(f),
  hasListeners: () => list.length > 0,
});
const keysOf = (k) => k == null ? null : typeof k === "string" ? [k] : Array.isArray(k) ? k : Object.keys(k);
const area = {
  get: (k, cb) => wrap(call({ op: "get", keys: keysOf(k) }).then((r) => Object.assign(k && typeof k === "object" && !Array.isArray(k) ? Object.assign({}, k) : {}, r.items)), cb),
  set: (items, cb) => wrap(call({ op: "set", items }).then(() => undefined), cb),
  remove: (k, cb) => wrap(call({ op: "remove", keys: keysOf(k) }).then(() => undefined), cb),
  clear: (cb) => wrap(call({ op: "clear" }).then(() => undefined), cb),
  getKeys: (cb) => wrap(call({ op: "get", keys: null }).then((r) => Object.keys(r.items)), cb),
};
const i18n = {
  getMessage(name, subs) {
    const m = MSG[String(name).toLowerCase()];
    if (!m) return "";
    const list = subs == null ? [] : Array.isArray(subs) ? subs.map(String) : [String(subs)];
    const ph = {};
    for (const k in m.placeholders || {}) ph[k.toLowerCase()] = m.placeholders[k].content;
    return m.message.replace(/\$([a-zA-Z0-9_@]+)\$/g, (_, n) => ph[n.toLowerCase()] ?? "")
      .replace(/\$(\d)/g, (_, d) => list[d - 1] ?? "").replace(/\$\$/g, "$");
  },
  getUILanguage: () => navigator.language,
};
const messages = [], installed = [], startup = [];
const runtime = {
  id: ID,
  lastError: undefined,
  getManifest: () => JSON.parse(JSON.stringify(MANIFEST)),
  getURL: (p) => "fotone-extension://" + ID + "/" + String(p).replace(/^\//, ""),
  sendMessage: (...a) => {
    const cb = typeof a[a.length - 1] === "function" ? a.pop() : null;
    const message = a.length > 1 && (typeof a[0] === "string" || a[0] == null) ? a[1] : a[0];
    return wrap(call({ op: "send", message, url: location.href }).then((r) => r.response ?? undefined), cb);
  },
  onMessage: event(messages),
  onInstalled: event(installed),
  onStartup: event(startup),
};
globalThis.chrome = Object.assign(globalThis.chrome || {}, { runtime, storage: { local: area }, i18n });
if (ROLE === "background") {
  globalThis.__fotoneDispatch = (message, sender) => new Promise((resolve) => {
    let done = false, later = false;
    const reply = (v) => { if (!done) { done = true; resolve(v === undefined ? null : v); } };
    for (const f of messages.slice()) {
      let r;
      try { r = f(message, sender, reply); } catch (e) { console.error(e); continue; }
      if (r === true) later = true;
      else if (r && typeof r.then === "function") { later = true; r.then(reply, () => reply(null)); }
    }
    if (!later) reply(null);
  });
  globalThis.__fotoneStarted = (first) => {
    for (const f of (first ? installed : startup).slice()) {
      try { f(first ? { reason: "install" } : undefined); } catch (e) { console.error(e); }
    }
  };
}
