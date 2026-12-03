const { onSchedule } = require('firebase-functions/v2/scheduler');
const { defineSecret } = require('firebase-functions/params');
const admin = require('firebase-admin');
admin.initializeApp();
const db = admin.firestore();
const fm = admin.messaging();
const KEY = defineSecret('API_FOOTBALL_KEY');
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function api(p) {
  const r = await fetch('https://v3.football.api-sports.io' + p, { headers: { 'x-apisports-key': KEY.value() } });
  return (await r.json()).response || [];
}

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
      if (st === '1H') out.push(['start', '🟢 انطلقت المباراة', sc]);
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
    await ref.set({ st, n: evs.length });
  }
  const all = await db.collection('liveState').get();
  for (const d of all.docs) {
    if (list.some((f) => String(f.fixture.id) === d.id)) continue;
    const f = (await api('/fixtures?id=' + d.id))[0];
    if (f && ['FT', 'AET', 'PEN'].includes(f.fixture.status.short)) await send(tidOf(t, f), 'end', '🏁 نهاية المباراة', score(f), d.id);
    if (!f || !['1H', '2H', 'HT', 'ET', 'BT', 'P', 'LIVE', 'INT'].includes(f.fixture.status.short)) await d.ref.delete();
  }
}

exports.live = onSchedule({ schedule: 'every 1 minutes', secrets: [KEY], timeoutSeconds: 120 }, async () => {
  const now = Date.now();
  const soon = await db.collection('upcoming').where('ts', '>=', now - 4 * 36e5).where('ts', '<=', now + 3e5).limit(1).get();
  const live = await db.collection('liveState').limit(1).get();
  if (soon.empty && live.empty) return;
  const t = await teams();
  for (let i = 0; i < 5; i++) {
    await tick(t);
    if (i < 4) await sleep(11000);
  }
});

exports.sync = onSchedule({ schedule: 'every 60 minutes', secrets: [KEY] }, async () => {
  const t = await teams();
  for (let d = 0; d < 3; d++) {
    const day = new Date(Date.now() + d * 864e5).toISOString().slice(0, 10);
    for (const f of await api('/fixtures?date=' + day)) {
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
