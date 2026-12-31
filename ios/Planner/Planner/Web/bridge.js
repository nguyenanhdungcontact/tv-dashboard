// Runs before the Tempo page. Gives it two things Safari on iPhone lacks: haptics and a focus-end notification.
// It also hands the data to the app for the widgets.
(() => {
  const post = m => { try { webkit.messageHandlers.tempo.postMessage(m) } catch (e) {} };
  navigator.vibrate = p => { post({ haptic: Array.isArray(p) ? 'done' : p >= 12 ? 'medium' : 'light' }); return true };
  // The page saves everything through localStorage 'tempo' data, so the running timer can be read from there.
  let last = 0;
  const watch = v => {
    try {
      const s = JSON.parse(v);
      if (!s || !Array.isArray(s.tasks)) return;
      if (s.updatedAt) post({ state: v });
      if (!s.focus) return;
      const f = s.focus, end = f.run && f.end > Date.now() ? f.end : 0;
      if (end === last) return;
      last = end;
      const t = end && s.tasks.find(x => x.id === f.id);
      post({ focusEnd: end, title: t ? t.title : '', min: f.min || 0 });
    } catch (e) {}
  };
  const set = Storage.prototype.setItem;
  Storage.prototype.setItem = function (k, v) { set.call(this, k, v); if (k === 'tempo.v1') watch(v) };
  // The widgets read the same synced copy as the page, so they need its address.
  const get = window.fetch;
  let told = false;
  window.fetch = function (u, o) {
    if (!told && /^https:.*\/sync\/[^/]+\/tempo\.json$/.test(String(u))) { told = true; post({ remote: String(u) }) }
    return get.call(this, u, o);
  };
  addEventListener('online', () => post({ online: true }));
  try { watch(localStorage.getItem('tempo.v1')) } catch (e) {}
})();
