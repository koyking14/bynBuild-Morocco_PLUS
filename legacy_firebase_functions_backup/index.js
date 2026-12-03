const { onSchedule } = require('firebase-functions/v2/scheduler');
const { onRequest } = require('firebase-functions/v2/https');
const crypto = require('node:crypto');
const { defineSecret } = require('firebase-functions/params');
const admin = require('firebase-admin');
admin.initializeApp();
const db = admin.firestore();
const fm = admin.messaging();
const KEY = defineSecret('API_FOOTBALL_KEY');
const API_DAILY_BUDGET = 80; // Keep 20 requests in reserve under API-Football's 100/day free quota.
const API_MINUTE_BUDGET = 8; // Stay below the free plan's 10 requests/minute ceiling.
function cacheTtl(path) {
  const u = new URL(path, 'https://v3.football.api-sports.io');
  // Live data is refreshed centrally every two minutes, not once per user.
  if (u.pathname === '/fixtures' && u.searchParams.has('live')) return 2 * 60 * 1000;
  // A single `ids` request can include the match centre data in one API call.
  if (u.pathname === '/fixtures' && (u.searchParams.has('id') || u.searchParams.has('ids'))) return 2 * 60 * 1000;
  if (u.pathname.startsWith('/fixtures/events') || u.pathname.startsWith('/fixtures/lineups') || u.pathname.startsWith('/fixtures/statistics') || u.pathname.startsWith('/fixtures/players')) return 2 * 60 * 1000;
  if (u.pathname === '/teams') return 7 * 24 * 60 * 60 * 1000;
  if (u.pathname === '/players/squads' || u.pathname === '/coachs') return 12 * 60 * 60 * 1000;
  if (u.pathname === '/standings') return 6 * 60 * 60 * 1000;
  if (u.pathname === '/players/topscorers') return 12 * 60 * 60 * 1000;
  if (u.pathname === '/players' || u.pathname === '/leagues') return 24 * 60 * 60 * 1000;
  if (u.searchParams.has('date')) return 3 * 60 * 60 * 1000;
  if (u.searchParams.has('h2h') || u.searchParams.has('team')) return 6 * 60 * 60 * 1000;
  return 30 * 60 * 1000;
}

function normalizePath(p) {
  const u = new URL(p, 'https://v3.football.api-sports.io');
  const allowed = new Set([
    '/fixtures', '/fixtures/events', '/fixtures/lineups', '/fixtures/statistics', '/fixtures/players',
    '/teams', '/players/squads', '/players', '/players/topscorers', '/coachs', '/standings', '/leagues'
  ]);
  if (!allowed.has(u.pathname)) throw new Error('Unsupported API endpoint');
  const entries = [...u.searchParams.entries()].sort(([a], [b]) => a.localeCompare(b));
  const query = new URLSearchParams(entries).toString();
  return u.pathname + (query ? '?' + query : '');
}

async function cachedApi(p) {
  const normalized = normalizePath(p);
  // Version the cache namespace so old 30-minute live snapshots are never reused after deployment.
  const id = crypto.createHash('sha256').update('morocco-plus-cache-v2:' + normalized).digest('hex');
  const ref = db.doc('apiCache/' + id);
  const now = Date.now();
  const snap = await ref.get();
  const stale = snap.exists ? snap.data() : null;
  if (stale && stale.expiresAt > now) return stale.payload;

  // When no Morocco match is scheduled around now and no live fixture is being tracked,
  // answer the shared livescore request with an empty snapshot instead of spending API quota.
  const liveUrl = new URL(normalized, 'https://v3.football.api-sports.io');
  const isLiveRequest = liveUrl.pathname === '/fixtures' && liveUrl.searchParams.get('live') === 'all';
  const staleMaxAge = isLiveRequest ? 5 * 60 * 1000 : 24 * 60 * 60 * 1000;
  if (isLiveRequest) {
    const [soon, active] = await Promise.all([
      db.collection('upcoming')
        .where('ts', '>=', now - 4 * 60 * 60 * 1000)
        .where('ts', '<=', now + 5 * 60 * 1000).limit(1).get(),
      db.collection('liveState').limit(1).get(),
    ]);
    if (soon.empty && active.empty) {
      const emptyPayload = { get: '/fixtures', parameters: { live: 'all' }, errors: [], results: 0, paging: { current: 1, total: 1 }, response: [] };
      await ref.set({ payload: emptyPayload, savedAt: now, expiresAt: now + 5 * 60 * 1000 });
      return emptyPayload;
    }
  }

  const day = new Date(now).toISOString().slice(0, 10);
  const minute = new Date(now).toISOString().slice(0, 16);
  const usageRef = db.doc('apiUsage/' + day);
  const minuteRef = db.doc('apiMinuteUsage/' + minute.replace(/[^0-9]/g, ''));
  const lockRef = db.doc('apiLocks/' + id);
  const reservation = await db.runTransaction(async (tx) => {
    const [usageSnap, minuteSnap, lockSnap] = await Promise.all([tx.get(usageRef), tx.get(minuteRef), tx.get(lockRef)]);
    const used = usageSnap.exists ? (usageSnap.data().used || 0) : 0;
    const minuteUsed = minuteSnap.exists ? (minuteSnap.data().used || 0) : 0;
    if (lockSnap.exists && (lockSnap.data().until || 0) > now) return 'busy';
    if (used >= API_DAILY_BUDGET) return 'daily';
    if (minuteUsed >= API_MINUTE_BUDGET) return 'minute';
    tx.set(usageRef, { used: used + 1, updatedAt: now }, { merge: true });
    tx.set(minuteRef, { used: minuteUsed + 1, updatedAt: now }, { merge: true });
    tx.set(lockRef, { until: now + 25000, startedAt: now });
    return 'ok';
  });

  if (reservation !== 'ok') {
    if (stale && now - stale.savedAt < staleMaxAge) return stale.payload;
    const message = reservation === 'daily'
      ? 'تم بلوغ حد الاستخدام اليومي الآمن للتطبيق. ستعود البيانات بعد تجدد الحصة.'
      : reservation === 'busy'
        ? 'يتم تحديث هذه البيانات الآن. حاول بعد لحظات.'
        : 'طلبات كثيرة في هذه الدقيقة. انتظر قليلًا ثم أعد المحاولة.';
    const error = new Error(message);
    error.status = 429;
    throw error;
  }

  try {
    const response = await fetch('https://v3.football.api-sports.io' + normalized, {
      headers: { 'x-apisports-key': KEY.value() },
      signal: AbortSignal.timeout(15000),
    });
    const payload = await response.json();
    if (!response.ok || (payload.errors && Object.keys(payload.errors).length)) {
      if (stale && now - stale.savedAt < staleMaxAge) return stale.payload;
      const error = new Error((payload.errors && Object.values(payload.errors)[0]) || `API-Football HTTP ${response.status}`);
      error.status = response.status || 502;
      throw error;
    }
    const fixtureIdsRequest = new URL(normalized, 'https://v3.football.api-sports.io').pathname === '/fixtures'
      && (new URL(normalized, 'https://v3.football.api-sports.io').searchParams.has('id')
        || new URL(normalized, 'https://v3.football.api-sports.io').searchParams.has('ids'));
    const finalStatuses = new Set(['FT', 'AET', 'PEN', 'AWD', 'WO', 'CANC', 'ABD']);
    const rows = Array.isArray(payload.response) ? payload.response : [];
    // Finished match centres are immutable for practical purposes; cache them longer
    // so opening an old match does not consume the free API quota every few minutes.
    const ttl = fixtureIdsRequest && rows.length > 0
      && rows.every((f) => finalStatuses.has(f.fixture?.status?.short))
      ? 7 * 24 * 60 * 60 * 1000
      : cacheTtl(normalized);
    await ref.set({ payload, savedAt: now, expiresAt: now + ttl });
    await lockRef.delete().catch(() => {});
    return payload;
  } catch (e) {
    await lockRef.delete().catch(() => {});
    if (stale && now - stale.savedAt < staleMaxAge) return stale.payload;
    throw e;
  }
}

async function api(p) {
  const payload = await cachedApi(p);
  return payload.response || [];
}

exports.api = onRequest({ region: 'us-central1', cors: true, secrets: [KEY], timeoutSeconds: 30 }, async (req, res) => {
  if (req.method !== 'GET') return res.status(405).json({ errors: { method: 'GET only' }, response: [] });
  try {
    const route = String(req.query.path || '').replace(/^\/+/, '');
    // Lightweight deployment check. It deliberately does not call API-Football.
    if (!route || route === 'health') {
      return res.status(200).json({ ok: true, service: 'Morocco+', function: 'api', region: 'us-central1' });
    }
    const allowedParams = {
      fixtures: new Set(['id', 'ids', 'live', 'date', 'timezone', 'h2h', 'last', 'team', 'next', 'league', 'season', 'from', 'to', 'status', 'round', 'venue']),
      'fixtures/events': new Set(['fixture', 'team', 'player', 'type']),
      'fixtures/lineups': new Set(['fixture', 'team', 'player', 'type']),
      'fixtures/statistics': new Set(['fixture', 'team', 'type', 'half']),
      'fixtures/players': new Set(['fixture', 'team']),
      teams: new Set(['search', 'id', 'country', 'league', 'season', 'code', 'venue']),
      'players/squads': new Set(['team']),
      players: new Set(['id', 'search', 'team', 'league', 'season', 'page']),
      'players/topscorers': new Set(['league', 'season']),
      coachs: new Set(['team', 'id', 'search']),
      standings: new Set(['league', 'season', 'team']),
      leagues: new Set(['id', 'name', 'country', 'code', 'season', 'team', 'type', 'current', 'search', 'last']),
    };
    if (!Object.prototype.hasOwnProperty.call(allowedParams, route)) {
      return res.status(400).json({ errors: { path: 'Unsupported API endpoint' }, response: [] });
    }
    const params = new URLSearchParams();
    for (const [key, value] of Object.entries(req.query)) {
      if (key === 'path') continue;
      if (!allowedParams[route].has(key) || typeof value !== 'string' || value.length > 200) {
        return res.status(400).json({ errors: { query: 'Unsupported query parameter' }, response: [] });
      }
      params.set(key, value);
    }
    const query = params.toString();
    const payload = await cachedApi('/' + route + (query ? '?' + query : ''));
    return res.status(200).json(payload);
  } catch (e) {
    console.error('API proxy error:', e.message);
    return res.status(e.status || 502).json({ errors: { proxy: e.message }, response: [] });
  }
});

let cache;
async function teams() {
  if (cache && Date.now() - cache.t < 36e5) return cache.m;
  const m = {};
  for (const x of await api('/teams?search=morocco'))
    if (x.team.national && x.team.name.toLowerCase().startsWith('morocco')) m[x.team.id] = x.team.name;
  cache = { t: Date.now(), m };
  return m;
}

const send = (tid, ev, title, body, fid) =>
  fm.send({
    condition: `'team_${tid}' in topics && 'ev_${ev}' in topics`,
    notification: { title, body },
    data: { fixtureId: String(fid) },
    android: { priority: 'high', ttl: 120000 },
  }).catch((e) => console.error(e.message));

const tidOf = (t, f) => (t[f.teams.home.id] ? f.teams.home.id : f.teams.away.id);
const score = (f) => `${f.teams.home.name} ${f.goals.home ?? 0} - ${f.goals.away ?? 0} ${f.teams.away.name}`;

async function tick(t) {
  const list = (await api('/fixtures?live=all')).filter((f) => t[f.teams.home.id] || t[f.teams.away.id]);
  for (const f of list) {
    const id = f.fixture.id, ref = db.doc('liveState/' + id);
    const s = (await ref.get()).data();
    const st = f.fixture.status.short, evs = f.events || [], tid = tidOf(t, f), sc = score(f), out = [];
    if (!s) {
      // The first poll may happen after kickoff (for example after a deploy).
      // Still notify that the Moroccan match is currently in progress.
      if (['1H', '2H', 'HT', 'ET', 'BT', 'P', 'LIVE', 'INT'].includes(st)) {
        out.push(['start', st === '1H' ? '🟢 انطلقت المباراة' : '🟢 المباراة جارية الآن', sc]);
      }
    } else {
      if (st === 'HT' && s.st !== 'HT') out.push(['ht', '⏸ نهاية الشوط الأول', sc]);
      if (st === '2H' && s.st === 'HT') out.push(['start', '▶️ بداية الشوط الثاني', sc]);
      for (const e of evs.slice(s.n || 0)) {
        const m = `${e.time.elapsed}' ${e.player?.name || ''}`;
        const d = e.detail || '';
        if (e.type === 'Goal' && d !== 'Missed Penalty') out.push(['goal', '⚽ هدف! ' + m, sc]);
        else if (d === 'Missed Penalty') out.push(['pen', '❌ ركلة جزاء ضائعة', m + ' — ' + sc]);
        else if (e.type === 'Card' && (d.includes('Red') || d.includes('Second'))) out.push(['red', '🟥 بطاقة حمراء', m + ' — ' + sc]);
        else if (e.type === 'Var' && d.includes('Goal cancelled')) out.push(['var', '🚫 إلغاء هدف', m + ' — ' + sc]);
        else if (e.type === 'Var' && d.includes('Penalty confirmed')) out.push(['pen', '🎯 ركلة جزاء', m + ' — ' + sc]);
      }
    }
    await Promise.all(out.map((o) => send(tid, o[0], o[1], o[2], id)));
    await ref.set({ st, n: evs.length, day: f.fixture.date.slice(0, 10) });
  }
  const all = await db.collection('liveState').get();
  const missing = all.docs.filter((d) => !list.some((f) => String(f.fixture.id) === d.id));
  const dates = [...new Set(missing.map((d) => d.data().day).filter(Boolean))];
  const byDate = new Map();
  for (const day of dates) {
    const fixtures = await api('/fixtures?date=' + day);
    byDate.set(day, new Map(fixtures.map((f) => [String(f.fixture.id), f])));
  }
  for (const d of missing) {
    const day = d.data().day;
    const f = day ? byDate.get(day)?.get(d.id) : (await api('/fixtures?id=' + d.id))[0];
    if (f && ['FT', 'AET', 'PEN'].includes(f.fixture.status.short)) await send(tidOf(t, f), 'end', '🏁 نهاية المباراة', score(f), d.id);
    if (!f || ['FT', 'AET', 'PEN'].includes(f.fixture.status.short) || !['1H', '2H', 'HT', 'ET', 'BT', 'P', 'LIVE', 'INT'].includes(f.fixture.status.short)) {
      await Promise.all([d.ref.delete(), db.doc('upcoming/' + d.id).delete()]);
    }
  }
}

exports.live = onSchedule({ schedule: 'every 2 minutes', secrets: [KEY], timeoutSeconds: 120 }, async () => {
  const now = Date.now();
  const soon = await db.collection('upcoming').where('ts', '>=', now - 4 * 36e5).where('ts', '<=', now + 3e5).limit(1).get();
  const live = await db.collection('liveState').limit(1).get();
  if (soon.empty && live.empty) return;
  const t = await teams();
  await tick(t);
});

function moroccoDate(date) {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Africa/Casablanca', year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts(date);
  const values = Object.fromEntries(parts.map((p) => [p.type, p.value]));
  return `${values.year}-${values.month}-${values.day}`;
}

exports.sync = onSchedule({ schedule: 'every 12 hours', secrets: [KEY] }, async () => {
  const t = await teams();
  for (let d = 0; d < 3; d++) {
    const day = moroccoDate(new Date(Date.now() + d * 864e5));
    for (const f of await api('/fixtures?date=' + day + '&timezone=Africa/Casablanca')) {
      if (!(t[f.teams.home.id] || t[f.teams.away.id])) continue;
      await db.doc('upcoming/' + f.fixture.id).set({ ts: Date.parse(f.fixture.date), tid: tidOf(t, f), title: `${f.teams.home.name} - ${f.teams.away.name}` }, { merge: true });
    }
  }
});

exports.remind = onSchedule('every 5 minutes', async () => {
  const now = Date.now();
  const snap = await db.collection('upcoming').where('ts', '>', now).where('ts', '<', now + 25 * 36e5).get();
  for (const d of snap.docs) {
    const x = d.data(), left = x.ts - now;
    for (const [k, ms, txt] of [['r24', 864e5, 'غدًا'], ['r1', 36e5, 'بعد ساعة'], ['r15', 9e5, 'بعد 15 دقيقة']]) {
      if (left <= ms && left > ms - 6e5 && !(x.sent || {})[k]) {
        await d.ref.update({ ['sent.' + k]: true });
        await send(x.tid, k, '⏰ تذكير بالمباراة', `${x.title} — ${txt}`, d.id);
      }
    }
  }
});
