// Runs before the Tempo page. Gives it two things Safari on iPhone lacks: haptics and a focus-end notification.
(() => {
  const post = m => { try { webkit.messageHandlers.tempo.postMessage(m) } catch (e) {} };
  navigator.vibrate = p => { post({ haptic: Array.isArray(p) ? 'done' : p >= 12 ? 'medium' : 'light' }); return true };
  // The page saves everything through localStorage 'tempo' data, so the running timer can be read from there.
  let last = 0;
  const watch = v => {
    try {
      const s = JSON.parse(v);
      if (!s || !Array.isArray(s.tasks) || !s.focus) return;
      const f = s.focus, end = f.run && f.end > Date.now() ? f.end : 0;
      if (end === last) return;
      last = end;
      const t = end && s.tasks.find(x => x.id === f.id);
      post({ focusEnd: end, title: t ? t.title : '', min: f.min || 0 });
    } catch (e) {}
  };
  const set = Storage.prototype.setItem;
  Storage.prototype.setItem = function (k, v) { set.call(this, k, v); if (k === 'tempo.v1') watch(v) };
  try { watch(localStorage.getItem('tempo.v1')) } catch (e) {}
})();
