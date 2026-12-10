const MSG = {};
for (const k in MESSAGES) MSG[k.toLowerCase()] = MESSAGES[k];
const port = window.webkit.messageHandlers[HANDLER];
let lastError;
const native = async (req) => {
  const r = JSON.parse(await port.postMessage(JSON.stringify(req)));
  if (r && r.error) throw new Error(r.error);
  return r;
};
const done = (cb, value) => { if (typeof cb === "function") cb(value); return Promise.resolve(value); };
const wrap = (p, cb) => {
  if (typeof cb !== "function") return p;
  p.then((v) => cb(v), (e) => { lastError = { message: String(e && e.message || e) }; try { cb(); } finally { lastError = undefined; } });
};
const tail = (args) => typeof args[args.length - 1] === "function" ? args.pop() : undefined;
const event = () => {
  const list = [];
  return {
    list,
    addListener: (f) => { if (!list.includes(f)) list.push(f); },
    removeListener: (f) => { const i = list.indexOf(f); if (i >= 0) list.splice(i, 1); },
    hasListener: (f) => list.includes(f),
    hasListeners: () => list.length > 0,
  };
};
const fire = (target, ...values) => {
  for (const f of target.list.slice()) { try { f(...values); } catch (e) { console.error(e); } }
};
const own = (path) => "fotone-extension://" + ID + "/" + String(path).replace(/^\/+/, "");
const resolve = (url) => !url ? url : /^[a-z][a-z0-9+.-]*:/i.test(url) ? url : own(url);

const PREFIX = { local: "", sync: "\u0001sync\u0001", session: "\u0001session\u0001", managed: "\u0001managed\u0001" };
const keysOf = (k) => k == null ? null : typeof k === "string" ? [k] : Array.isArray(k) ? k : Object.keys(k);
const storageChanged = event();
const readArea = async (area, keys) => {
  const prefix = PREFIX[area];
  const wanted = keys == null ? null : keys.map((k) => prefix + k);
  const r = await native({ op: "get", keys: wanted });
  const out = {};
  for (const k in r.items) {
    if (prefix === "" && k.charAt(0) === "\u0001") continue;
    if (prefix !== "" && !k.startsWith(prefix)) continue;
    out[k.slice(prefix.length)] = r.items[k];
  }
  return out;
};
const announce = (area, before, after) => {
  const changes = {};
  for (const k of new Set([...Object.keys(before), ...Object.keys(after)])) {
    const a = before[k], b = after[k];
    if (JSON.stringify(a) === JSON.stringify(b)) continue;
    changes[k] = {};
    if (a !== undefined) changes[k].oldValue = a;
    if (b !== undefined) changes[k].newValue = b;
  }
  if (Object.keys(changes).length === 0) return Promise.resolve();
  return native({ op: "event", type: "storage", payload: JSON.stringify({ area, changes }) }).catch(() => {});
};
const area = (name) => {
  const prefix = PREFIX[name];
  return {
    get: (k, cb) => {
      if (typeof k === "function") { cb = k; k = null; }
      return wrap(readArea(name, keysOf(k)).then((items) =>
        Object.assign(k && typeof k === "object" && !Array.isArray(k) ? Object.assign({}, k) : {}, items)), cb);
    },
    set: (items, cb) => wrap((async () => {
      if (name === "managed") throw new Error("storage.managed is read-only");
      const before = await readArea(name, Object.keys(items));
      const stored = {};
      for (const k in items) stored[prefix + k] = items[k];
      await native({ op: "set", items: stored });
      await announce(name, before, items);
    })(), cb),
    remove: (k, cb) => wrap((async () => {
      const keys = keysOf(k) || [];
      const before = await readArea(name, keys);
      await native({ op: "remove", keys: keys.map((x) => prefix + x) });
      await announce(name, before, {});
    })(), cb),
    clear: (cb) => wrap((async () => {
      const before = await readArea(name, null);
      await native({ op: "remove", keys: Object.keys(before).map((x) => prefix + x) });
      await announce(name, before, {});
    })(), cb),
    getKeys: (cb) => wrap(readArea(name, null).then((items) => Object.keys(items)), cb),
    getBytesInUse: (...args) => {
      const cb = tail(args);
      return wrap(readArea(name, keysOf(args[0])).then((items) => new TextEncoder().encode(JSON.stringify(items)).length), cb);
    },
    setAccessLevel: (details, cb) => done(cb),
    QUOTA_BYTES: 10485760,
    onChanged: event(),
  };
};
const storage = { local: area("local"), sync: area("sync"), session: area("session"), managed: area("managed"), onChanged: storageChanged };

const i18n = {
  getMessage(name, subs) {
    if (name === "@@extension_id") return ID;
    if (name === "@@ui_locale") return navigator.language.replace("-", "_");
    if (name === "@@bidi_dir") return "ltr";
    if (name === "@@bidi_reversed_dir") return "rtl";
    if (name === "@@bidi_start_edge") return "left";
    if (name === "@@bidi_end_edge") return "right";
    const m = MSG[String(name).toLowerCase()];
    if (!m) return "";
    const list = subs == null ? [] : Array.isArray(subs) ? subs.map(String) : [String(subs)];
    const ph = {};
    for (const k in m.placeholders || {}) ph[k.toLowerCase()] = m.placeholders[k].content;
    return m.message.replace(/\$([a-zA-Z0-9_@]+)\$/g, (_, n) => ph[n.toLowerCase()] ?? "")
      .replace(/\$(\d)/g, (_, d) => list[d - 1] ?? "").replace(/\$\$/g, "$");
  },
  getUILanguage: () => navigator.language,
  getAcceptLanguages: (cb) => done(cb, [...navigator.languages]),
  detectLanguage: (text, cb) => done(cb, { isReliable: false, languages: [] }),
};

const ports = new Map();
const portSend = (peer, data) => {
  if (peer === "background") return native({ op: "send", message: { __fotonePort: data }, url: location.href }).catch(() => {});
  return native({ op: "event", type: "port", payload: JSON.stringify(data) }).catch(() => {});
};
const makePort = (portId, name, sender, peer) => {
  const p = {
    name: name || "",
    sender,
    onMessage: event(),
    onDisconnect: event(),
    postMessage: (message) => {
      if (!ports.has(portId)) throw new Error("Attempting to use a disconnected port object");
      portSend(peer, { kind: "message", portId, message: message === undefined ? null : message });
    },
    disconnect: () => { if (ports.delete(portId)) portSend(peer, { kind: "close", portId }); },
  };
  ports.set(portId, p);
  return p;
};
const onMessage = event(), onMessageExternal = event(), onInstalled = event(), onStartup = event(), onConnect = event();
const portArrived = (data, sender) => {
  if (data.kind === "open") {
    if (ROLE !== "background") return;
    fire(onConnect, makePort(data.portId, data.name, sender, "peer"));
    return;
  }
  const p = ports.get(data.portId);
  if (!p) return;
  if (data.kind === "message") { fire(p.onMessage, data.message, p); return; }
  if (data.kind === "close") { ports.delete(data.portId); fire(p.onDisconnect, p); }
};
const openPort = (info) => {
  const portId = ID + ":" + Math.random().toString(36).slice(2) + Date.now().toString(36);
  const p = makePort(portId, info && info.name, undefined, "background");
  portSend("background", { kind: "open", portId, name: p.name });
  return p;
};

const runtime = {
  id: ID,
  getManifest: () => JSON.parse(JSON.stringify(MANIFEST)),
  getURL: own,
  sendMessage: (...a) => {
    const cb = tail(a);
    if (a.length > 1 && (typeof a[0] === "string" || a[0] === null)) a.shift();
    const message = a[0];
    if (ROLE === "background") return wrap(Promise.resolve(undefined), cb);
    return wrap(native({ op: "send", message: message === undefined ? null : message, url: location.href })
      .then((r) => r && r.response !== undefined && r.response !== null ? r.response : undefined), cb);
  },
  connect: (...a) => openPort(typeof a[0] === "string" ? a[1] : a[0]),
  openOptionsPage: (cb) => {
    const page = MANIFEST.options_page || (MANIFEST.options_ui && MANIFEST.options_ui.page);
    if (!page) return wrap(Promise.reject(new Error("Could not create an options page.")), cb);
    return wrap(native({ op: "tab.open", url: own(page), active: true }).then(() => undefined), cb);
  },
  getPlatformInfo: (cb) => done(cb, { os: "linux", arch: "x86-64", nacl_arch: "x86-64" }),
  setUninstallURL: (url, cb) => done(cb),
  reload: () => { native({ op: "reload" }).catch(() => {}); },
  getContexts: (filter, cb) => done(cb, []),
  connectNative: () => { throw new Error("Native messaging is not available."); },
  sendNativeMessage: (...a) => wrap(Promise.reject(new Error("Native messaging is not available.")), tail(a)),
  onMessage, onMessageExternal, onInstalled, onStartup, onConnect,
  onSuspend: event(), onUpdateAvailable: event(), onConnectExternal: event(),
};
Object.defineProperty(runtime, "lastError", { get: () => lastError });

const chrome = Object.assign(globalThis.chrome || {}, {
  runtime,
  storage,
  i18n,
  extension: {
    getURL: own,
    inIncognitoContext: false,
    isAllowedIncognitoAccess: (cb) => done(cb, false),
    isAllowedFileSchemeAccess: (cb) => done(cb, false),
    getViews: () => [],
    getBackgroundPage: () => null,
    sendMessage: (...a) => runtime.sendMessage(...a),
    onMessage,
  },
  dom: { openOrClosedShadowRoot: (el) => el && (el.openOrClosedShadowRoot || el.shadowRoot) || null },
});

const onUpdated = event(), onActivated = event(), onRemoved = event(), onCreated = event();
const onAlarm = event(), onClicked = event(), onMenuClicked = event(), onCommand = event();
const glob = (pattern) => new RegExp("^" + String(pattern).replace(/[.+?^${}()|[\]\\]/g, "\\$&").replace(/\*/g, ".*") + "$");
const matches = (pattern, url) => {
  if (pattern === "<all_urls>") return /^(https?|file|ftp):/.test(url);
  const m = /^(\*|https?|file|ftp|wss?):\/\/([^/]*)(\/.*)$/.exec(pattern);
  const u = /^([a-z]+):\/\/([^/]*)(\/[^#]*)?/i.exec(url);
  if (!m || !u) return false;
  if (m[1] === "*" ? !/^https?$/.test(u[1]) : m[1] !== u[1]) return false;
  const host = m[2];
  if (host.startsWith("*.")) {
    const base = host.slice(2);
    if (u[2] !== base && !u[2].endsWith("." + base)) return false;
  }
  if (host !== "*" && host !== "" && !host.startsWith("*.") && u[2] !== host) return false;
  return glob(m[3]).test(u[3] || "/");
};
const tabList = () => native({ op: "tabs" });
const tabId = (v) => typeof v === "number" ? v : null;
const tabs = {
  query: (info, cb) => wrap(tabList().then(({ tabs: list }) => list.filter((t) => {
    const q = info || {};
    if (q.active !== undefined && t.active !== q.active) return false;
    if (q.highlighted !== undefined && t.highlighted !== q.highlighted) return false;
    if (q.status !== undefined && t.status !== q.status) return false;
    if (q.title !== undefined && !glob(q.title).test(t.title)) return false;
    if (q.url !== undefined && !(Array.isArray(q.url) ? q.url : [q.url]).some((p) => matches(p, t.url))) return false;
    if (q.pinned === true || q.incognito === true || q.discarded === true) return false;
    return true;
  })), cb),
  get: (id, cb) => wrap(tabList().then(({ tabs: list }) => {
    const t = list.find((x) => x.id === id);
    if (!t) throw new Error("No tab with id: " + id + ".");
    return t;
  }), cb),
  getCurrent: (cb) => wrap(tabList().then(({ tabs: list, current }) => list.find((x) => x.id === current)), cb),
  create: (props, cb) => wrap(native({ op: "tab.open", url: resolve((props || {}).url) || "about:blank", active: (props || {}).active !== false })
    .then((r) => r.tab === null ? undefined : r.tab), cb),
  update: (...a) => {
    const cb = tail(a);
    const id = tabId(a[0]) !== null ? a.shift() : null;
    const props = a[0] || {};
    return wrap((async () => {
      if (props.url) await native({ op: "tab.load", tabId: id, url: resolve(props.url) });
      if (props.active) await native({ op: "tab.activate", tabId: id });
      const { tabs: list, active } = await tabList();
      return list.find((x) => x.id === (id === null ? active : id));
    })(), cb);
  },
  reload: (...a) => { const cb = tail(a); return wrap(native({ op: "tab.reload", tabId: tabId(a[0]) }).then(() => undefined), cb); },
  remove: (ids, cb) => wrap(native({ op: "tab.close", tabIds: Array.isArray(ids) ? ids : [ids] }).then(() => undefined), cb),
  sendMessage: (id, message, ...rest) => {
    const cb = tail(rest);
    const sender = JSON.stringify({ id: ID, url: location.href });
    const code = "globalThis.__fotoneDispatch ? __fotoneDispatch(" + JSON.stringify(message === undefined ? null : message) + ", " + sender + ") : Promise.reject(new Error(\"Could not establish connection. Receiving end does not exist.\"))";
    return wrap(native({ op: "tab.eval", tabId: id, content: true, code }).then((r) => r.response === null ? undefined : r.response), cb);
  },
  captureVisibleTab: (...a) => { const cb = tail(a); return wrap(native({ op: "tab.capture" }).then((r) => r.data), cb); },
  detectLanguage: (...a) => done(tail(a), "und"),
  getZoom: (...a) => done(tail(a), 1),
  setZoom: (...a) => done(tail(a)),
  connect: (id, info) => openPort(info || {}),
  onUpdated, onActivated, onRemoved, onCreated,
  onReplaced: event(), onHighlighted: event(), onMoved: event(), onAttached: event(), onDetached: event(),
  TAB_ID_NONE: -1,
};
const scriptFiles = async (files) => {
  let out = "";
  for (const f of files || []) {
    const r = await fetch(own(f));
    if (!r.ok) throw new Error("Could not load file: '" + f + "'.");
    out += await r.text() + "\n";
  }
  return out;
};
const alarms = new Map();
const alarmTimers = new Map();
const scheduleAlarm = (name) => {
  const a = alarms.get(name);
  clearTimeout(alarmTimers.get(name));
  alarmTimers.set(name, setTimeout(() => {
    const now = alarms.get(name);
    if (!now) return;
    fire(onAlarm, Object.assign({}, now));
    if (now.periodInMinutes) {
      now.scheduledTime = Date.now() + now.periodInMinutes * 60000;
      scheduleAlarm(name);
      return;
    }
    alarms.delete(name);
    alarmTimers.delete(name);
  }, Math.max(0, a.scheduledTime - Date.now())));
};
const hostPermissions = () => [...(MANIFEST.host_permissions || []), ...(MANIFEST.permissions || []).filter((x) => x.includes("://") || x === "<all_urls>")];
const permitted = (p) => {
  const perms = new Set(MANIFEST.permissions || []);
  if ((p.permissions || []).some((x) => !perms.has(x))) return false;
  return (p.origins || []).every((o) => hostPermissions().some((h) => h === "<all_urls>" || h === o || matches(h, o.replace(/\*$/, ""))));
};
const setting = (value) => ({
  get: (d, cb) => done(cb, { value, levelOfControl: "controllable_by_this_extension" }),
  set: (d, cb) => done(cb),
  clear: (d, cb) => done(cb),
  onChange: event(),
});
const windowInfo = () => ({ id: 1, focused: true, type: "normal", state: "normal", incognito: false, alwaysOnTop: false });
if (ROLE !== "content") {
  Object.assign(chrome, {
    tabs,
    windows: {
      getCurrent: (...a) => done(tail(a), windowInfo()),
      getLastFocused: (...a) => done(tail(a), windowInfo()),
      getAll: (...a) => done(tail(a), [windowInfo()]),
      get: (...a) => done(tail(a), windowInfo()),
      create: (data, cb) => wrap(native({ op: "tab.open", url: resolve(data && (Array.isArray(data.url) ? data.url[0] : data.url)) || "about:blank", active: true })
        .then((r) => Object.assign(windowInfo(), { tabs: r.tab ? [r.tab] : [] })), cb),
      update: (...a) => done(tail(a), windowInfo()),
      remove: (...a) => done(tail(a)),
      WINDOW_ID_CURRENT: -2, WINDOW_ID_NONE: -1,
      onFocusChanged: event(), onCreated: event(), onRemoved: event(), onBoundsChanged: event(),
    },
    scripting: {
      ExecutionWorld: { ISOLATED: "ISOLATED", MAIN: "MAIN" },
      executeScript: (details, cb) => wrap((async () => {
        const target = details.target || {};
        const code = details.func
          ? "(" + details.func.toString() + ")(..." + JSON.stringify(details.args || []) + ")"
          : await scriptFiles(details.files);
        const r = await native({ op: "tab.eval", tabId: tabId(target.tabId), content: details.world !== "MAIN", code });
        return [{ frameId: 0, documentId: "", result: r.response === null ? undefined : r.response }];
      })(), cb),
      insertCSS: (details, cb) => wrap((async () => {
        const target = details.target || {};
        const css = (details.css || "") + await scriptFiles(details.files);
        const code = "(() => { const s = document.createElement('style'); s.dataset.fotoneExtension = " + JSON.stringify(ID) + "; s.textContent = " + JSON.stringify(css) + "; (document.head || document.documentElement).appendChild(s); })()";
        await native({ op: "tab.eval", tabId: tabId(target.tabId), content: true, code });
      })(), cb),
      removeCSS: (details, cb) => wrap((async () => {
        const target = details.target || {};
        const css = (details.css || "") + await scriptFiles(details.files);
        const code = "(() => { for (const s of document.querySelectorAll('style[data-fotone-extension]')) if (s.dataset.fotoneExtension === " + JSON.stringify(ID) + " && s.textContent === " + JSON.stringify(css) + ") s.remove(); })()";
        await native({ op: "tab.eval", tabId: tabId(target.tabId), content: true, code });
      })(), cb),
      registerContentScripts: (scripts, cb) => done(cb),
      getRegisteredContentScripts: (filter, cb) => done(typeof filter === "function" ? filter : cb, []),
      unregisterContentScripts: (filter, cb) => done(typeof filter === "function" ? filter : cb),
      updateContentScripts: (scripts, cb) => done(cb),
    },
    alarms: {
      create: (...a) => {
        const info = a.length > 0 && typeof a[a.length - 1] === "object" && a[a.length - 1] ? a.pop() : {};
        const name = typeof a[0] === "string" ? a[0] : "";
        const delay = info.when !== undefined ? info.when - Date.now() : (info.delayInMinutes ?? info.periodInMinutes ?? 0) * 60000;
        alarms.set(name, { name, scheduledTime: Date.now() + Math.max(0, delay), periodInMinutes: info.periodInMinutes });
        scheduleAlarm(name);
        return Promise.resolve();
      },
      get: (...a) => {
        const cb = tail(a);
        const found = alarms.get(typeof a[0] === "string" ? a[0] : "");
        return done(cb, found ? Object.assign({}, found) : undefined);
      },
      getAll: (cb) => done(cb, [...alarms.values()].map((x) => Object.assign({}, x))),
      clear: (...a) => {
        const cb = tail(a);
        const name = typeof a[0] === "string" ? a[0] : "";
        const had = alarms.delete(name);
        clearTimeout(alarmTimers.get(name));
        alarmTimers.delete(name);
        return done(cb, had);
      },
      clearAll: (cb) => {
        for (const t of alarmTimers.values()) clearTimeout(t);
        const had = alarms.size > 0;
        alarms.clear();
        alarmTimers.clear();
        return done(cb, had);
      },
      onAlarm,
    },
    action: {
      setBadgeText: (d, cb) => wrap(native({ op: "action.set", badge: String((d || {}).text ?? "") }).then(() => undefined), cb),
      getBadgeText: (d, cb) => wrap(native({ op: "action.get" }).then((r) => r.badge), cb),
      setBadgeBackgroundColor: (d, cb) => done(cb),
      getBadgeBackgroundColor: (d, cb) => done(cb, [0, 0, 0, 0]),
      setBadgeTextColor: (d, cb) => done(cb),
      setTitle: (d, cb) => wrap(native({ op: "action.set", title: String((d || {}).title ?? "") }).then(() => undefined), cb),
      getTitle: (d, cb) => wrap(native({ op: "action.get" }).then((r) => r.title), cb),
      setIcon: (d, cb) => done(cb),
      setPopup: (d, cb) => wrap(native({ op: "action.set", popup: (d || {}).popup ? own(d.popup) : "" }).then(() => undefined), cb),
      getPopup: (d, cb) => wrap(native({ op: "action.get" }).then((r) => r.popup), cb),
      enable: (...a) => done(tail(a)),
      disable: (...a) => done(tail(a)),
      isEnabled: (...a) => done(tail(a), true),
      openPopup: (o, cb) => wrap(native({ op: "action.open" }).then(() => undefined), typeof o === "function" ? o : cb),
      getUserSettings: (cb) => done(cb, { isOnToolbar: true }),
      onClicked,
    },
    contextMenus: {
      create: (props, cb) => { if (typeof cb === "function") setTimeout(cb, 0); return props && props.id; },
      update: (id, props, cb) => done(cb),
      remove: (id, cb) => done(cb),
      removeAll: (cb) => done(cb),
      onClicked: onMenuClicked,
    },
    notifications: {
      create: (...a) => {
        const cb = tail(a);
        const options = a.pop() || {};
        const nid = typeof a[0] === "string" && a[0] !== "" ? a[0] : ID + "-" + Date.now().toString(36);
        return wrap(native({ op: "notify", id: nid, title: options.title || MANIFEST.name || "", message: options.message || "" }).then(() => nid), cb);
      },
      clear: (nid, cb) => wrap(native({ op: "notify.clear", id: nid }).then(() => true), cb),
      getAll: (cb) => done(cb, {}),
      update: (nid, options, cb) => done(cb, false),
      onClicked: event(), onClosed: event(), onButtonClicked: event(),
    },
    commands: { getAll: (cb) => done(cb, []), onCommand },
    permissions: {
      contains: (p, cb) => done(cb, permitted(p || {})),
      getAll: (cb) => done(cb, { permissions: (MANIFEST.permissions || []).filter((x) => !x.includes("://") && x !== "<all_urls>"), origins: hostPermissions() }),
      request: (p, cb) => done(cb, permitted(p || {})),
      remove: (p, cb) => done(cb, false),
      onAdded: event(), onRemoved: event(),
    },
    declarativeNetRequest: {
      getEnabledRulesets: (cb) => wrap(native({ op: "rules.get" }).then((r) => r.enabled), cb),
      updateEnabledRulesets: (o, cb) => wrap(native({ op: "rules.update", enable: (o || {}).enableRulesetIds || [], disable: (o || {}).disableRulesetIds || [] }).then(() => undefined), cb),
      getDynamicRules: (...a) => wrap(native({ op: "rules.get" }).then((r) => r.dynamic), tail(a)),
      updateDynamicRules: (o, cb) => wrap(native({ op: "rules.dynamic", add: (o || {}).addRules || [], remove: (o || {}).removeRuleIds || [] }).then(() => undefined), cb),
      getSessionRules: (...a) => wrap(native({ op: "rules.get" }).then((r) => r.session), tail(a)),
      updateSessionRules: (o, cb) => wrap(native({ op: "rules.session", add: (o || {}).addRules || [], remove: (o || {}).removeRuleIds || [] }).then(() => undefined), cb),
      isRegexSupported: (r, cb) => done(cb, { isSupported: true }),
      getAvailableStaticRuleCount: (cb) => done(cb, 300000),
      setExtensionActionOptions: (o, cb) => done(cb),
      MAX_NUMBER_OF_REGEX_RULES: 1000, MAX_NUMBER_OF_DYNAMIC_RULES: 30000, MAX_NUMBER_OF_ENABLED_STATIC_RULESETS: 50,
      MAX_NUMBER_OF_DYNAMIC_AND_SESSION_RULES: 30000, GUARANTEED_MINIMUM_STATIC_RULES: 30000,
      onRuleMatchedDebug: event(),
    },
    offscreen: {
      createDocument: (p, cb) => wrap(native({ op: "offscreen.open", url: own((p || {}).url || "") }).then(() => undefined), cb),
      closeDocument: (cb) => wrap(native({ op: "offscreen.close" }).then(() => undefined), cb),
      hasDocument: (cb) => wrap(native({ op: "offscreen.has" }).then((r) => r.open), cb),
      Reason: new Proxy({}, { get: (t, key) => String(key) }),
    },
    management: {
      getSelf: (cb) => done(cb, { id: ID, name: MANIFEST.name, version: MANIFEST.version, enabled: true, installType: "normal", type: "extension", mayDisable: true, offlineEnabled: true, permissions: MANIFEST.permissions || [], hostPermissions: hostPermissions() }),
      getAll: (cb) => done(cb, []),
      onEnabled: event(), onDisabled: event(), onInstalled: event(), onUninstalled: event(),
    },
    privacy: {
      services: { passwordSavingEnabled: setting(false), autofillCreditCardEnabled: setting(false), autofillAddressEnabled: setting(false), autofillEnabled: setting(false) },
      network: { webRTCIPHandlingPolicy: setting("default"), networkPredictionEnabled: setting(false) },
      websites: { thirdPartyCookiesAllowed: setting(false), hyperlinkAuditingEnabled: setting(false) },
    },
    webRequest: {
      onBeforeRequest: event(), onBeforeSendHeaders: event(), onSendHeaders: event(), onHeadersReceived: event(),
      onAuthRequired: event(), onResponseStarted: event(), onBeforeRedirect: event(), onCompleted: event(), onErrorOccurred: event(),
      handlerBehaviorChanged: (cb) => done(cb),
    },
    fontSettings: {
      getFontList: (cb) => wrap(native({ op: "fonts" }).then((r) => r.fonts.map((name) => ({ fontId: name, displayName: name }))), cb),
      getFont: (d, cb) => done(cb, { fontId: "", levelOfControl: "controllable_by_this_extension" }),
      onFontChanged: event(),
    },
    sidePanel: { setOptions: (o, cb) => done(cb), setPanelBehavior: (o, cb) => done(cb), open: (o, cb) => done(cb), getOptions: (o, cb) => done(cb, {}) },
    webNavigation: { onCommitted: event(), onCompleted: event(), onBeforeNavigate: event(), onDOMContentLoaded: event(), onHistoryStateUpdated: event(), onErrorOccurred: event(), getFrame: (d, cb) => done(cb, null), getAllFrames: (d, cb) => done(cb, []) },
    idle: { queryState: (s, cb) => done(cb, "active"), setDetectionInterval: () => {}, onStateChanged: event() },
  });
  if (MANIFEST.manifest_version === 2) chrome.browserAction = chrome.action;
}
globalThis.chrome = chrome;
if (ROLE !== "content" && MANIFEST.manifest_version === 2) globalThis.browser = chrome;

globalThis.__fotoneEvent = (type, payload) => {
  const data = payload ? JSON.parse(payload) : null;
  if (type === "storage") {
    fire(storageChanged, data.changes, data.area);
    if (storage[data.area]) fire(storage[data.area].onChanged, data.changes);
    return;
  }
  if (type === "port") { portArrived(data, undefined); return; }
  if (ROLE !== "background") return;
  if (type === "action") fire(onClicked, data);
  if (type === "menu") fire(onMenuClicked, data.info, data.tab);
  if (type === "tabUpdated") fire(onUpdated, data.tabId, data.changes, data.tab);
  if (type === "tabActivated") fire(onActivated, data);
  if (type === "tabRemoved") fire(onRemoved, data.tabId, { windowId: 1, isWindowClosing: false });
  if (type === "tabCreated") fire(onCreated, data);
};
globalThis.__fotoneDispatch = (message, sender) => new Promise((resolveReply) => {
  if (message && typeof message === "object" && message.__fotonePort) {
    portArrived(message.__fotonePort, sender);
    resolveReply(null);
    return;
  }
  let finished = false, later = false;
  const reply = (v) => { if (!finished) { finished = true; resolveReply(v === undefined ? null : v); } };
  for (const f of onMessage.list.slice()) {
    let r;
    try { r = f(message, sender, reply); } catch (e) { console.error(e); continue; }
    if (r === true) later = true;
    else if (r && typeof r.then === "function") { later = true; r.then(reply, () => reply(null)); }
  }
  if (!later) reply(null);
});
if (ROLE === "background") {
  globalThis.__fotoneStarted = (first) => {
    storage.session.clear().catch(() => {});
    fire(first ? onInstalled : onStartup, first ? { reason: "install" } : undefined);
  };
}
