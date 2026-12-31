// Simulator builds only: reads the real store but never writes to it. Writes stay in this page and are logged.
// Launch with PLANNER_OFFLINE_SECONDS=20 to start without the store and reconnect later.
(() => {
  const isFB = u => String(u).includes('firebasedatabase.app'), real = window.fetch.bind(window), RealES = window.EventSource;
  const log = m => webkit.messageHandlers.tempo.postMessage({ log: m });
  let doc, offline = window.__offlineSeconds > 0;
  const sum = t => { const d = JSON.parse(t); return d ? `projects=${d.projects?.length} tasks=${d.tasks?.length} updatedAt=${d.updatedAt} last=${d.tasks?.at(-1)?.title}` : 'null' };
  if (offline) setTimeout(() => { offline = false; log('back online'); dispatchEvent(new Event('online')) }, window.__offlineSeconds * 1000);
  window.fetch = async (u, o = {}) => {
    if (!isFB(u)) return real(u, o);
    if (offline) throw new TypeError('offline');
    if (o.method && o.method !== 'GET') { doc = o.body; log('PUT held back: ' + sum(doc)); return new Response(doc) }
    if (doc !== undefined) return new Response(doc);
    const t = await (await real(u, o)).text(); log('GET: ' + sum(t)); return new Response(t);
  };
  window.EventSource = function (u) { if (offline) throw new Error('offline'); return new RealES(u) };
})();
