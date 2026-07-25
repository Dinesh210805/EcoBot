'use strict';

/* ============================================================
   EcoBot frontend — thin client over the FastAPI /api/v1 API.
   Same-origin: served by FastAPI, so fetch paths are relative.
   ============================================================ */

const BASE = '/api/v1';

const state = {
  sessionId: null,
  pendingId: null,
  pendingKind: null, // 'image' | 'voice'
  mode: 'text',
  photoFile: null,
  voiceBlob: null,
  recorder: null,
  chunks: [],
};

const BIN_VAR = {
  green: '--bin-green', blue: '--bin-blue', red: '--bin-red',
  black: '--bin-black', grey: '--bin-grey',
};
const BIN_NAME = {
  green: 'Green bin', blue: 'Blue bin', red: 'Red bin',
  black: 'Black bin', grey: 'Grey bin',
};
const CAT_ICON = {
  wet_waste: '🥬', dry_waste: '♻', hazardous: '☣', e_waste: '🔌',
  sanitary: '🧻', construction: '🧱', non_recyclable: '🗑',
};

/* ── DOM helper ───────────────────────────────────────────── */
const $ = (id) => document.getElementById(id);
const escHtml = (s) => String(s ?? '')
  .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
  .replace(/"/g, '&quot;').replace(/'/g, '&#39;');

/* ── API layer ────────────────────────────────────────────── */
async function apiFetch(path, options = {}) {
  const isForm = options.body instanceof FormData;
  const headers = isForm ? {} : { 'Content-Type': 'application/json' };
  const res = await fetch(BASE + path, { ...options, headers: { ...headers, ...options.headers } });
  const data = await res.json().catch(() => ({ detail: 'Invalid response from server' }));
  if (!res.ok) throw new Error(data.detail || `HTTP ${res.status}`);
  return data;
}

const api = {
  health: () => apiFetch('/health'),
  categories: () => apiFetch('/categories'),
  classifyText: (text, sessionId, location) =>
    apiFetch('/classify/text', {
      method: 'POST',
      body: JSON.stringify({ text, session_id: sessionId, location: location || null, include_facilities: true }),
    }),
  uploadImage: (file, sessionId, location) =>
    apiFetch('/classify/image', { method: 'POST', body: formData(file, sessionId, location) }),
  uploadVoice: (file, sessionId, location) =>
    apiFetch('/classify/voice', { method: 'POST', body: formData(file, sessionId, location) }),
  confirm: (kind, pendingId, confirmed, corrected, sessionId, location) =>
    apiFetch(`/classify/${kind}/confirm`, {
      method: 'POST',
      body: JSON.stringify({
        pending_id: pendingId, confirmed,
        corrected_item: corrected || null,
        session_id: sessionId, location: location || null, include_facilities: true,
      }),
    }),
  batch: (items, sessionId, location) =>
    apiFetch('/classify/batch', {
      method: 'POST',
      body: JSON.stringify({ items, session_id: sessionId, location: location || null }),
    }),
  chat: (message, sessionId, location) =>
    apiFetch('/chat', {
      method: 'POST',
      body: JSON.stringify({ message, session_id: sessionId, location: location || null }),
    }),
  facilities: (city, pincode, category, limit) =>
    apiFetch('/facilities', {
      method: 'POST',
      body: JSON.stringify({ city: city || null, pincode: pincode || null, category: category || null, limit }),
    }),
};

function formData(file, sessionId, location) {
  const fd = new FormData();
  fd.append('file', file);
  if (sessionId) fd.append('session_id', sessionId);
  if (location) fd.append('location', location);
  return fd;
}

/* ── Utilities ────────────────────────────────────────────── */
function toast(msg, type = 'info') {
  const el = document.createElement('div');
  el.className = `toast ${type}`;
  el.textContent = msg;
  $('toast-container').appendChild(el);
  requestAnimationFrame(() => requestAnimationFrame(() => el.classList.add('show')));
  setTimeout(() => { el.classList.remove('show'); setTimeout(() => el.remove(), 320); }, 3600);
}

function setLoading(btn, on, label) {
  if (on) { btn._html = btn.innerHTML; btn.innerHTML = '<span class="spinner"></span>'; btn.disabled = true; }
  else { btn.innerHTML = label ?? btn._html ?? btn.innerHTML; btn.disabled = false; }
}

const getLocation = () => $('location-input').value.trim();

function adoptSession(id) {
  if (!id) return;
  state.sessionId = id;
  const composer = $('followup');
  composer.hidden = false;
  $('chat-input').disabled = false;
  $('chat-send').disabled = false;
}

/* ── Thread rendering ─────────────────────────────────────── */
const thread = () => $('thread');

function appendResult(r) {
  const bin = (r.bin_color || 'grey').toLowerCase();
  const el = document.createElement('article');
  el.className = 'result';
  el.style.setProperty('--bin', `var(${BIN_VAR[bin] || '--bin-grey'})`);
  el.innerHTML = resultHTML(r, bin);
  thread().appendChild(el);
  el.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
  adoptSession(r.session_id);
}

function resultHTML(r, bin) {
  const icon = CAT_ICON[r.category] || '♻';
  const tags = [
    r.recyclable ? '<span class="tag yes">Recyclable</span>' : '<span class="tag no">Not recyclable</span>',
    r.confidence ? `<span class="tag ${r.confidence === 'high' ? 'yes' : 'warn'}">${escHtml(r.confidence)} confidence</span>` : '',
    r.special_facility_required ? '<span class="tag warn">Special facility</span>' : '',
  ].join('');

  let body = `<div class="tags">${tags}</div>`;
  if (r.reason) body += section('Why this bin', `<p class="block-text">${escHtml(r.reason)}</p>`);
  if (r.preparation_steps?.length) {
    const steps = r.preparation_steps
      .map((s, i) => `<li><span class="n">${i + 1}</span><span>${escHtml(s)}</span></li>`).join('');
    body += section('Prepare it', `<ul class="steps">${steps}</ul>`);
  }
  if (r.safety_notes) body += `<div class="note safety">⚠ ${escHtml(r.safety_notes)}</div>`;
  if (r.environmental_fact) body += `<div class="note env">🌱 ${escHtml(r.environmental_fact)}</div>`;
  if (r.clarification_question) body += `<div class="note special">${escHtml(r.clarification_question)}</div>`;
  if (r.nearby_facilities?.length) {
    body += section('Nearby drop-offs', `<div class="facs">${r.nearby_facilities.slice(0, 3).map(facilityHTML).join('')}</div>`);
  }

  return `
    <div class="result-cap">
      <div class="result-glyph">${icon}</div>
      <div class="result-cap-text">
        <div class="result-item">${escHtml(r.item || 'Item')}</div>
        <div class="result-bin"><b>${escHtml(BIN_NAME[bin] || bin)}</b> · ${escHtml(r.bin_label || r.category || '')}</div>
      </div>
    </div>
    <div class="result-body">${body}</div>`;
}

const section = (label, inner) => `<div><p class="block-label">${label}</p>${inner}</div>`;

function facilityHTML(f) {
  const meta = [
    f.operating_hours ? `🕑 ${escHtml(f.operating_hours)}` : '',
    f.contact ? `☎ ${escHtml(f.contact)}` : '',
  ].filter(Boolean).map((m) => `<span>${m}</span>`).join('');
  return `
    <div class="fac">
      <div class="fac-name">${escHtml(f.name || '')}${f.verified ? '<span class="fac-verified">Verified</span>' : ''}</div>
      <div class="fac-addr">${escHtml(f.address || '')}${f.city ? ', ' + escHtml(f.city) : ''}${f.pincode ? ' · ' + escHtml(f.pincode) : ''}</div>
      ${meta ? `<div class="fac-meta">${meta}</div>` : ''}
    </div>`;
}

function appendBubble(role, text, thinking = false) {
  const el = document.createElement('div');
  el.className = `bubble ${role}${thinking ? ' thinking' : ''}`;
  el.innerHTML = thinking ? '<span class="spinner"></span>' : escHtml(text);
  thread().appendChild(el);
  el.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
  return el;
}

/* ── Segmented control ────────────────────────────────────── */
function initSegmented() {
  const segs = [...document.querySelectorAll('.seg')];
  const indicator = document.querySelector('.seg-indicator');
  segs.forEach((seg, i) => {
    seg.addEventListener('click', () => {
      segs.forEach((s) => { s.classList.remove('is-active'); s.setAttribute('aria-selected', 'false'); });
      seg.classList.add('is-active');
      seg.setAttribute('aria-selected', 'true');
      indicator.style.transform = `translateX(${i * 100}%)`;
      state.mode = seg.dataset.mode;
      document.querySelectorAll('.panel').forEach((p) => { p.hidden = p.dataset.panel !== state.mode; });
      hideConfirm();
    });
  });
}

/* ── Text ─────────────────────────────────────────────────── */
function initText() {
  $('text-form').addEventListener('submit', async (e) => {
    e.preventDefault();
    const input = $('text-input');
    const text = input.value.trim();
    if (!text) { toast('Type an item first', 'info'); return; }
    const btn = e.submitter || $('text-form').querySelector('button');
    setLoading(btn, true);
    try {
      const r = await api.classifyText(text, state.sessionId, getLocation());
      appendResult(r);
      input.value = '';
    } catch (err) { toast(err.message, 'error'); }
    finally { setLoading(btn, false, 'Classify'); }
  });
}

/* ── Photo ────────────────────────────────────────────────── */
function initPhoto() {
  const drop = $('photo-drop');
  const input = $('photo-input');
  const preview = $('photo-preview');
  const empty = $('photo-empty');
  const clear = $('photo-clear');
  const btn = $('photo-btn');

  const setFile = (file) => {
    if (!file) return;
    state.photoFile = file;
    preview.src = URL.createObjectURL(file);
    preview.hidden = false; empty.hidden = true; clear.hidden = false;
    btn.disabled = false;
    hideConfirm();
  };
  const reset = () => {
    state.photoFile = null; input.value = '';
    preview.hidden = true; empty.hidden = false; clear.hidden = true;
    btn.disabled = true;
  };

  input.addEventListener('change', () => setFile(input.files[0]));
  drop.addEventListener('keydown', (e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); input.click(); } });
  drop.addEventListener('dragover', (e) => { e.preventDefault(); drop.classList.add('drag-over'); });
  drop.addEventListener('dragleave', () => drop.classList.remove('drag-over'));
  drop.addEventListener('drop', (e) => { e.preventDefault(); drop.classList.remove('drag-over'); setFile(e.dataTransfer.files[0]); });
  clear.addEventListener('click', (e) => { e.preventDefault(); e.stopPropagation(); reset(); });

  btn.addEventListener('click', async () => {
    if (!state.photoFile) return;
    setLoading(btn, true);
    try {
      const p = await api.uploadImage(state.photoFile, state.sessionId, getLocation());
      showConfirm('image', p.pending_id, p.confirmation_question || `Is this ${p.identified_item}?`);
    } catch (err) { toast(err.message, 'error'); }
    finally { setLoading(btn, false, 'Identify'); }
  });
}

/* ── Voice (record + upload) ──────────────────────────────── */
function initVoice() {
  const recBtn = $('record-btn');
  const recLabel = $('record-label');
  const input = $('voice-input');
  const playback = $('voice-playback');
  const status = $('voice-status');
  const btn = $('voice-btn');

  const setBlob = (blob, name) => {
    state.voiceBlob = blob;
    if (blob.name === undefined) blob.name = name;
    playback.src = URL.createObjectURL(blob);
    playback.hidden = false;
    btn.disabled = false;
    hideConfirm();
  };

  input.addEventListener('change', () => { if (input.files[0]) { setBlob(input.files[0], input.files[0].name); status.hidden = true; } });

  recBtn.addEventListener('click', async () => {
    if (state.recorder && state.recorder.state === 'recording') { state.recorder.stop(); return; }
    if (!navigator.mediaDevices?.getUserMedia) { toast('Recording not supported — upload audio instead', 'error'); return; }
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
      state.chunks = [];
      const rec = new MediaRecorder(stream);
      rec.ondataavailable = (e) => state.chunks.push(e.data);
      rec.onstop = () => {
        stream.getTracks().forEach((t) => t.stop());
        recBtn.classList.remove('is-recording');
        recLabel.textContent = 'Record';
        const blob = new File(state.chunks, 'recording.webm', { type: 'audio/webm' });
        setBlob(blob, 'recording.webm');
        status.hidden = true;
      };
      state.recorder = rec;
      rec.start();
      recBtn.classList.add('is-recording');
      recLabel.textContent = 'Stop';
      status.hidden = false; status.textContent = 'Recording… tap Stop when done.';
    } catch {
      toast('Microphone access denied', 'error');
    }
  });

  btn.addEventListener('click', async () => {
    if (!state.voiceBlob) return;
    setLoading(btn, true);
    try {
      const p = await api.uploadVoice(state.voiceBlob, state.sessionId, getLocation());
      const q = p.confirmation_question || (p.transcription ? `I heard: "${p.transcription}". Correct?` : `Is this ${p.identified_item}?`);
      showConfirm('voice', p.pending_id, q);
    } catch (err) { toast(err.message, 'error'); }
    finally { setLoading(btn, false, 'Transcribe'); }
  });
}

/* ── Confirm step (shared by photo + voice) ───────────────── */
function showConfirm(kind, pendingId, question) {
  state.pendingKind = kind;
  state.pendingId = pendingId;
  $('confirm-q').textContent = question;
  $('correct-row').hidden = true;
  $('correct-input').value = '';
  $('confirm-box').hidden = false;
}
function hideConfirm() {
  $('confirm-box').hidden = true;
  state.pendingId = null;
  state.pendingKind = null;
}

async function runConfirm(confirmed, corrected) {
  const btn = confirmed ? $('confirm-yes') : $('correct-row').querySelector('button');
  setLoading(btn, true);
  try {
    const r = await api.confirm(state.pendingKind, state.pendingId, confirmed, corrected, state.sessionId, getLocation());
    hideConfirm();
    appendResult(r);
  } catch (err) { toast(err.message, 'error'); }
  finally { setLoading(btn, false, confirmed ? "Yes, that's it" : 'Classify'); }
}

function initConfirm() {
  $('confirm-yes').addEventListener('click', () => runConfirm(true, null));
  $('confirm-no').addEventListener('click', () => { $('correct-row').hidden = false; $('correct-input').focus(); });
  $('correct-row').addEventListener('submit', (e) => {
    e.preventDefault();
    const val = $('correct-input').value.trim();
    if (!val) { toast('Tell me what it is', 'info'); return; }
    runConfirm(false, val);
  });
}

/* ── Follow-up chat ───────────────────────────────────────── */
function initChat() {
  $('followup').addEventListener('submit', async (e) => {
    e.preventDefault();
    const input = $('chat-input');
    const msg = input.value.trim();
    if (!msg || !state.sessionId) return;
    appendBubble('user', msg);
    input.value = '';
    const thinking = appendBubble('bot', '', true);
    try {
      const res = await api.chat(msg, state.sessionId, getLocation());
      thinking.remove();
      appendBubble('bot', res.reply || 'No response.');
      if (res.classification) appendResult(res.classification);
    } catch (err) {
      thinking.remove();
      appendBubble('bot', `Sorry — ${err.message}`);
    }
  });
}

/* ── Batch ────────────────────────────────────────────────── */
function initBatch() {
  $('batch-btn').addEventListener('click', async (e) => {
    const items = $('batch-input').value.split('\n').map((l) => l.trim()).filter(Boolean).slice(0, 20);
    const out = $('batch-out');
    if (!items.length) { toast('Add at least one item', 'info'); return; }
    setLoading(e.currentTarget, true);
    try {
      const r = await api.batch(items, state.sessionId, getLocation());
      adoptSession(r.session_id);
      const rows = r.items.map((it) => {
        const bin = (it.bin_color || 'grey').toLowerCase();
        return `<tr>
          <td>${escHtml(it.item)}</td>
          <td><span class="bindot" style="background:var(${BIN_VAR[bin] || '--bin-grey'})"></span>${escHtml(BIN_NAME[bin] || bin)}</td>
          <td>${escHtml(it.category || '')}</td>
          <td>${it.recyclable ? 'Yes' : 'No'}</td>
          <td>${it.is_hazardous ? '⚠' : ''}</td>
        </tr>`;
      }).join('');
      out.innerHTML = `
        <p class="batch-summary"><b>${r.total}</b> items · <b>${r.hazardous_count}</b> hazardous</p>
        <table class="batch-table">
          <thead><tr><th>Item</th><th>Bin</th><th>Category</th><th>Recyclable</th><th>Hazard</th></tr></thead>
          <tbody>${rows}</tbody>
        </table>`;
    } catch (err) { out.innerHTML = `<p class="error">${escHtml(err.message)}</p>`; }
    finally { setLoading(e.currentTarget, false, 'Classify all'); }
  });
}

/* ── Facilities ───────────────────────────────────────────── */
function initFacilities() {
  const run = async (btn) => {
    const city = $('fac-city').value.trim();
    const pin = $('fac-pin').value.trim();
    const out = $('fac-out');
    if (!city && !pin) { toast('Enter a city or pincode', 'info'); return; }
    setLoading(btn, true);
    try {
      const r = await api.facilities(city, pin, $('fac-cat').value || null, 8);
      out.innerHTML = r.facilities?.length
        ? `<div class="facs">${r.facilities.map(facilityHTML).join('')}</div>`
        : '<p class="muted">No facilities found. Try another city or category.</p>';
    } catch (err) { out.innerHTML = `<p class="error">${escHtml(err.message)}</p>`; }
    finally { setLoading(btn, false, 'Search'); }
  };
  $('fac-btn').addEventListener('click', (e) => run(e.currentTarget));
  [$('fac-city'), $('fac-pin')].forEach((el) =>
    el.addEventListener('keydown', (e) => { if (e.key === 'Enter') run($('fac-btn')); }));
}

/* ── Bins legend ──────────────────────────────────────────── */
async function initBins() {
  const grid = $('bins-grid');
  try {
    const data = await api.categories();
    const cats = Array.isArray(data) ? data : (data.categories || []);
    grid.innerHTML = cats.map((c) => {
      const bin = (c.bin_color || 'grey').toLowerCase();
      return `<div class="bin-chip" style="--bin: var(${BIN_VAR[bin] || '--bin-grey'})">
        <div class="swatch"></div>
        <div class="name">${escHtml(c.label || c.key || '')}</div>
        <div class="label">${escHtml(BIN_NAME[bin] || bin)}</div>
      </div>`;
    }).join('');
  } catch {
    grid.innerHTML = '<p class="muted">Could not load categories.</p>';
  }
}

/* ── Health ───────────────────────────────────────────────── */
async function initHealth() {
  const dot = $('health-dot');
  try {
    const h = await api.health();
    const up = h.status === 'healthy' || h.status === 'ok';
    dot.className = `health-dot ${up ? 'up' : 'down'}`;
    $('health').title = up ? 'All systems up' : 'Backend degraded';
  } catch {
    dot.className = 'health-dot down';
    $('health').title = 'Backend offline';
  }
}

/* ── Boot ─────────────────────────────────────────────────── */
document.addEventListener('DOMContentLoaded', () => {
  initSegmented();
  initText();
  initPhoto();
  initVoice();
  initConfirm();
  initChat();
  initBatch();
  initFacilities();
  initBins();
  initHealth();
});
