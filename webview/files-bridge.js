(function () {
  if (window.showOpenFilePicker || !window.webkit || !window.webkit.messageHandlers.fotoneFiles) return;
  const port = window.webkit.messageHandlers.fotoneFiles;
  const call = async (req) => {
    const r = JSON.parse(await port.postMessage(JSON.stringify(req)));
    if (r.error) throw new DOMException(r.message || r.error, r.error);
    return r;
  };
  const decode = (s) => { const b = atob(s); const u = new Uint8Array(b.length); for (let i = 0; i < b.length; i++) u[i] = b.charCodeAt(i); return u; };
  const encode = (u) => { let s = ""; for (let i = 0; i < u.length; i += 32768) s += String.fromCharCode.apply(null, u.subarray(i, i + 32768)); return btoa(s); };
  const gesture = () => {
    if (window.top !== window) throw new DOMException("Cross origin sub frames aren't allowed to show a file picker.", "SecurityError");
    if (navigator.userActivation && !navigator.userActivation.isActive) throw new DOMException("Must be handling a user gesture to show a file picker.", "SecurityError");
  };
  const make = (e) => e.kind === "directory" ? new DirectoryHandle(e) : new FileHandle(e);
  const bytesOf = async (d) => {
    if (typeof d === "string") return new TextEncoder().encode(d);
    if (d instanceof Blob) return new Uint8Array(await d.arrayBuffer());
    if (d instanceof ArrayBuffer) return new Uint8Array(d);
    if (ArrayBuffer.isView(d)) return new Uint8Array(d.buffer, d.byteOffset, d.byteLength);
    throw new TypeError("Invalid data for a file write.");
  };
  class Handle {
    constructor(e) { Object.defineProperty(this, "kind", { value: e.kind, enumerable: true }); Object.defineProperty(this, "name", { value: e.name, enumerable: true }); Object.defineProperty(this, "id", { value: e.id }); }
    async isSameEntry(o) { return o instanceof Handle && (await call({ op: "same", a: this.id, b: o.id })).same; }
    async queryPermission(d) { return (await call({ op: "query", id: this.id, write: !!(d && d.mode === "readwrite") })).state; }
    async requestPermission(d) { return (await call({ op: "permit", id: this.id, write: !!(d && d.mode === "readwrite") })).state; }
  }
  class Writable extends WritableStream {
    constructor(id, data) {
      const st = { data, size: data.length, pos: 0 };
      const put = (u, at) => {
        const end = at + u.length;
        if (end > st.data.length) { const n = new Uint8Array(Math.max(end, st.data.length * 2)); n.set(st.data.subarray(0, st.size)); st.data = n; }
        if (at > st.size) st.data.fill(0, st.size, at);
        st.data.set(u, at); st.size = Math.max(st.size, end); st.pos = end;
      };
      super({
        write: async (chunk) => {
          if (chunk && typeof chunk === "object" && "type" in chunk && !(chunk instanceof Blob) && !ArrayBuffer.isView(chunk) && !(chunk instanceof ArrayBuffer)) {
            if (chunk.type === "seek") { st.pos = chunk.position; return; }
            if (chunk.type === "truncate") { if (chunk.size > st.size) put(new Uint8Array(0), chunk.size); st.size = chunk.size; st.pos = Math.min(st.pos, st.size); return; }
            put(await bytesOf(chunk.data), chunk.position ?? st.pos); return;
          }
          put(await bytesOf(chunk), st.pos);
        },
        close: async () => { await call({ op: "write", id, data: encode(st.data.subarray(0, st.size)) }); },
      });
    }
    async write(d) { const w = this.getWriter(); try { await w.write(d); } finally { w.releaseLock(); } }
    async seek(position) { return this.write({ type: "seek", position }); }
    async truncate(size) { return this.write({ type: "truncate", size }); }
    async close() { const w = this.getWriter(); try { await w.close(); } finally { w.releaseLock(); } }
  }
  class FileHandle extends Handle {
    async getFile() { const r = await call({ op: "read", id: this.id }); return new File([decode(r.data)], this.name, { type: r.type, lastModified: r.modified }); }
    async createWritable(o) {
      await call({ op: "permit", id: this.id, write: true, need: true });
      const keep = o && o.keepExistingData;
      return new Writable(this.id, keep ? decode((await call({ op: "read", id: this.id })).data) : new Uint8Array(0));
    }
  }
  class DirectoryHandle extends Handle {
    async *entries() { for (const e of (await call({ op: "list", id: this.id })).entries) yield [e.name, make(e)]; }
    async *values() { for await (const [, h] of this.entries()) yield h; }
    async *keys() { for await (const [n] of this.entries()) yield n; }
    [Symbol.asyncIterator]() { return this.entries(); }
    async getFileHandle(name, o) { return make(await call({ op: "child", id: this.id, name: String(name), kind: "file", create: !!(o && o.create) })); }
    async getDirectoryHandle(name, o) { return make(await call({ op: "child", id: this.id, name: String(name), kind: "directory", create: !!(o && o.create) })); }
    async removeEntry(name, o) { await call({ op: "remove", id: this.id, name: String(name), recursive: !!(o && o.recursive) }); }
    async resolve(h) { return h instanceof Handle ? (await call({ op: "resolve", id: this.id, target: h.id })).path : null; }
  }
  const types = (o) => (o && o.types || []).map((t) => ({ description: t.description || "", accept: Object.entries(t.accept || {}).map(([m, e]) => [m, [].concat(e)]) }));
  window.showOpenFilePicker = async (o) => { gesture(); return (await call({ op: "open", multiple: !!(o && o.multiple), all: !(o && o.excludeAcceptAllOption), types: types(o) })).handles.map(make); };
  window.showSaveFilePicker = async (o) => { gesture(); return make(await call({ op: "save", name: String(o && o.suggestedName || ""), all: !(o && o.excludeAcceptAllOption), types: types(o) })); };
  window.showDirectoryPicker = async (o) => { gesture(); return make(await call({ op: "dir", write: !!(o && o.mode === "readwrite") })); };
})();