const API_BASE = 'https://v3.football.api-sports.io';
const API_DAILY_BUDGET = 75; // API-Football free quota is 100/day; keep a reserve.
const API_MINUTE_BUDGET = 8; // API-Football free limit is 10/minute.
const LIVE_STATUSES = new Set(['1H', '2H', 'HT', 'ET', 'BT', 'P', 'LIVE', 'INT']);
const FINAL_STATUSES = new Set(['FT', 'AET', 'PEN', 'AWD', 'WO', 'CANC', 'ABD']);
let fcmTokenCache = { token: '', expiresAt: 0, email: '' };

const ALLOWED_PARAMS = {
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

function json(data, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
      'access-control-allow-origin': '*',
      'access-control-allow-methods': 'GET,POST,OPTIONS',
      'access-control-allow-headers': 'Content-Type,Authorization',
      ...extraHeaders,
    },
  });
}

function normalizePath(path) {
  const u = new URL(path, API_BASE);
  if (!ALLOWED_PARAMS[u.pathname.replace(/^\//, '')]) throw new Error('Unsupported API endpoint');
  const route = u.pathname.replace(/^\//, '');
  const allowed = ALLOWED_PARAMS[route];
  const params = new URLSearchParams();
  for (const [key, value] of u.searchParams.entries()) {
    if (!allowed.has(key) || value.length > 200) throw new Error('Unsupported query parameter');
    params.append(key, value);
  }
  params.sort();
  return `/${route}${params.size ? `?${params.toString()}` : ''}`;
}

function ttlFor(path) {
  const u = new URL(path, API_BASE);
  if (u.pathname === '/fixtures' && u.searchParams.has('live')) return 2 * 60 * 1000;
  if (u.pathname === '/fixtures' && (u.searchParams.has('id') || u.searchParams.has('ids'))) return 2 * 60 * 1000;
  if (u.pathname.startsWith('/fixtures/events') || u.pathname.startsWith('/fixtures/lineups') || u.pathname.startsWith('/fixtures/statistics') || u.pathname.startsWith('/fixtures/players')) return 2 * 60 * 1000;
  if (u.pathname === '/teams') return 7 * 86400000;
  if (u.pathname === '/players/squads' || u.pathname === '/coachs') return 12 * 3600000;
  if (u.pathname === '/standings') return 6 * 3600000;
  if (u.pathname === '/players/topscorers') return 12 * 3600000;
  if (u.pathname === '/players' || u.pathname === '/leagues') return 86400000;
  if (u.searchParams.has('date')) return 3 * 3600000;
  if (u.searchParams.has('h2h') || u.searchParams.has('team')) return 6 * 3600000;
  return 30 * 60000;
}

async function cachedApi(path, env) {
  if (!env.API_FOOTBALL_KEY) throw httpError(503, 'Cloudflare Secret API_FOOTBALL_KEY is not configured.');
  const normalized = normalizePath(path);
  const cacheKey = await sha256(`morocco-plus-v1:${normalized}`);
  const now = Date.now();
  const cached = await env.DB.prepare('SELECT payload_json, saved_at, expires_at FROM api_cache WHERE cache_key = ?').bind(cacheKey).first();
  const stale = cached ? {
    payload: JSON.parse(cached.payload_json),
    savedAt: Number(cached.saved_at),
    expiresAt: Number(cached.expires_at),
  } : null;
  if (stale && stale.expiresAt > now) return stale.payload;

  const liveUrl = new URL(normalized, API_BASE);
  const isLiveRequest = liveUrl.pathname === '/fixtures' && liveUrl.searchParams.get('live') === 'all';
  const staleMaxAge = isLiveRequest ? 5 * 60000 : 24 * 3600000;

  if (isLiveRequest) {
    const soon = await env.DB.prepare(
      'SELECT fixture_id FROM upcoming WHERE ts >= ? AND ts <= ? LIMIT 1'
    ).bind(now - 4 * 3600000, now + 20 * 60000).first();
    const active = await env.DB.prepare('SELECT fixture_id FROM live_state LIMIT 1').first();
    if (!soon && !active) {
      const empty = { get: '/fixtures', parameters: { live: 'all' }, errors: [], results: 0, paging: { current: 1, total: 1 }, response: [] };
      await saveCache(env, cacheKey, empty, now, 5 * 60000);
      return empty;
    }
  }

  const lock = await env.DB.prepare(`
    INSERT INTO api_locks (cache_key, until_ms) VALUES (?, ?)
    ON CONFLICT(cache_key) DO UPDATE SET until_ms = excluded.until_ms
    WHERE api_locks.until_ms <= ?
  `).bind(cacheKey, now + 25000, now).run();
  if ((lock.meta?.changes || 0) === 0) {
    if (stale && now - stale.savedAt < staleMaxAge) return stale.payload;
    throw httpError(429, 'يتم تحديث هذه البيانات الآن. حاول بعد لحظات.');
  }

  const day = new Date(now).toISOString().slice(0, 10);
  const minute = new Date(now).toISOString().slice(0, 16).replace(/\D/g, '');
  try {
    const daily = await env.DB.prepare(`
      INSERT INTO api_usage (day, used) VALUES (?, 1)
      ON CONFLICT(day) DO UPDATE SET used = used + 1 WHERE used < ?
    `).bind(day, API_DAILY_BUDGET).run();
    if ((daily.meta?.changes || 0) === 0) {
      if (stale && now - stale.savedAt < staleMaxAge) return stale.payload;
      throw httpError(429, 'تم بلوغ حد الاستخدام اليومي الآمن لواجهة المباريات. ستعود البيانات بعد تجدد الحصة.');
    }

    const perMinute = await env.DB.prepare(`
      INSERT INTO api_minute_usage (minute_key, used) VALUES (?, 1)
      ON CONFLICT(minute_key) DO UPDATE SET used = used + 1 WHERE used < ?
    `).bind(minute, API_MINUTE_BUDGET).run();
    if ((perMinute.meta?.changes || 0) === 0) {
      await env.DB.prepare('UPDATE api_usage SET used = MAX(0, used - 1) WHERE day = ?').bind(day).run();
      if (stale && now - stale.savedAt < staleMaxAge) return stale.payload;
      throw httpError(429, 'طلبات كثيرة في هذه الدقيقة. انتظر قليلاً ثم أعد المحاولة.');
    }

    const response = await fetch(API_BASE + normalized, {
      headers: { 'x-apisports-key': env.API_FOOTBALL_KEY },
      signal: AbortSignal.timeout(15000),
    });
    const payload = await response.json();
    if (!response.ok || (payload.errors && Object.keys(payload.errors).length > 0)) {
      if (stale && now - stale.savedAt < staleMaxAge) return stale.payload;
      const firstError = payload.errors && Object.values(payload.errors)[0];
      throw httpError(response.status || 502, String(firstError || `API-Football HTTP ${response.status}`));
    }

    const parsedUrl = new URL(normalized, API_BASE);
    const isFixtureIds = parsedUrl.pathname === '/fixtures' && (parsedUrl.searchParams.has('id') || parsedUrl.searchParams.has('ids'));
    const rows = Array.isArray(payload.response) ? payload.response : [];
    const isImmutable = isFixtureIds && rows.length > 0 && rows.every((f) => FINAL_STATUSES.has(f.fixture?.status?.short));
    await saveCache(env, cacheKey, payload, now, isImmutable ? 7 * 86400000 : ttlFor(normalized));
    return payload;
  } catch (error) {
    if (stale && now - stale.savedAt < staleMaxAge) return stale.payload;
    throw error;
  } finally {
    await env.DB.prepare('DELETE FROM api_locks WHERE cache_key = ?').bind(cacheKey).run().catch(() => {});
  }
}

async function saveCache(env, key, payload, now, ttl) {
  await env.DB.prepare(`
    INSERT INTO api_cache (cache_key, payload_json, saved_at, expires_at)
    VALUES (?, ?, ?, ?)
    ON CONFLICT(cache_key) DO UPDATE SET payload_json=excluded.payload_json, saved_at=excluded.saved_at, expires_at=excluded.expires_at
  `).bind(key, JSON.stringify(payload), now, now + ttl).run();
}

async function sha256(text) {
  const bytes = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(bytes)].map((x) => x.toString(16).padStart(2, '0')).join('');
}

function httpError(status, message) {
  const error = new Error(message);
  error.status = status;
  return error;
}

async function getApiRows(path, env) {
  const payload = await cachedApi(path, env);
  return Array.isArray(payload.response) ? payload.response : [];
}

async function getMoroccoTeams(env) {
  const rows = await getApiRows('/teams?search=morocco', env);
  const result = {};
  for (const row of rows) {
    const team = row.team || {};
    if (team.national === true && String(team.name || '').toLowerCase().startsWith('morocco')) {
      result[team.id] = team.name;
    }
  }
  return result;
}

function moroccoDate(date) {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Africa/Casablanca', year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts(date);
  const values = Object.fromEntries(parts.map((p) => [p.type, p.value]));
  return `${values.year}-${values.month}-${values.day}`;
}

function teamIdFor(teams, fixture) {
  const home = fixture.teams?.home?.id;
  const away = fixture.teams?.away?.id;
  return teams[home] ? home : (teams[away] ? away : null);
}

function scoreText(fixture) {
  return `${fixture.teams?.home?.name || 'المغرب'} ${fixture.goals?.home ?? 0} - ${fixture.goals?.away ?? 0} ${fixture.teams?.away?.name || ''}`;
}

function b64url(input) {
  const bytes = typeof input === 'string' ? new TextEncoder().encode(input) : new Uint8Array(input);
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
}

function pemToArrayBuffer(pem) {
  const body = pem.replace(/-----BEGIN PRIVATE KEY-----/g, '').replace(/-----END PRIVATE KEY-----/g, '').replace(/\s/g, '');
  const binary = atob(body);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes.buffer;
}

async function getFcmAccessToken(env) {
  if (!env.FCM_SERVICE_ACCOUNT_JSON) throw new Error('FCM_SERVICE_ACCOUNT_JSON secret is not configured');
  const account = JSON.parse(env.FCM_SERVICE_ACCOUNT_JSON);
  if (fcmTokenCache.token && fcmTokenCache.expiresAt > Date.now() + 60000 && fcmTokenCache.email === account.client_email) {
    return { token: fcmTokenCache.token, projectId: account.project_id };
  }
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claim = b64url(JSON.stringify({
    iss: account.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: account.token_uri || 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  }));
  const unsigned = `${header}.${claim}`;
  const key = await crypto.subtle.importKey(
    'pkcs8', pemToArrayBuffer(account.private_key),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign'],
  );
  const signature = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(unsigned));
  const assertion = `${unsigned}.${b64url(signature)}`;
  const tokenResponse = await fetch(account.token_uri || 'https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }),
  });
  const tokenData = await tokenResponse.json();
  if (!tokenResponse.ok || !tokenData.access_token) throw new Error(`FCM OAuth error: ${tokenData.error_description || tokenData.error || tokenResponse.status}`);
  fcmTokenCache = { token: tokenData.access_token, expiresAt: Date.now() + (Number(tokenData.expires_in || 3600) * 1000), email: account.client_email };
  return { token: tokenData.access_token, projectId: account.project_id };
}

async function sendTopicNotification(env, teamId, eventKey, title, body, fixtureId) {
  try {
    const auth = await getFcmAccessToken(env);
    const condition = `'team_${teamId}' in topics && 'ev_${eventKey}' in topics`;
    const response = await fetch(`https://fcm.googleapis.com/v1/projects/${auth.projectId}/messages:send`, {
      method: 'POST',
      headers: { authorization: `Bearer ${auth.token}`, 'content-type': 'application/json' },
      body: JSON.stringify({
        message: {
          condition,
          notification: { title, body },
          data: { fixtureId: String(fixtureId) },
          android: { priority: 'HIGH', ttl: '120s' },
        },
      }),
    });
    if (!response.ok) {
      const detail = await response.text();
      console.error('FCM send failed', response.status, detail.slice(0, 500));
      return false;
    }
    return true;
  } catch (error) {
    console.error('FCM notification error:', error.message);
    return false;
  }
}

async function syncUpcoming(env) {
  const teams = await getMoroccoTeams(env);
  const teamIds = new Set(Object.keys(teams).map(Number));
  const statements = [];
  for (let offset = 0; offset < 3; offset++) {
    const day = moroccoDate(new Date(Date.now() + offset * 86400000));
    const fixtures = await getApiRows(`/fixtures?date=${day}&timezone=Africa/Casablanca`, env);
    for (const fixture of fixtures) {
      const teamId = teamIdFor(teams, fixture);
      if (!teamId || !teamIds.has(teamId)) continue;
      const id = Number(fixture.fixture?.id);
      const timestamp = Date.parse(fixture.fixture?.date || '');
      if (!Number.isFinite(id) || !Number.isFinite(timestamp)) continue;
      const title = `${fixture.teams.home.name} - ${fixture.teams.away.name}`;
      statements.push(env.DB.prepare(`
        INSERT INTO upcoming (fixture_id, ts, team_id, title, sent_json)
        VALUES (?, ?, ?, ?, '{}')
        ON CONFLICT(fixture_id) DO UPDATE SET ts=excluded.ts, team_id=excluded.team_id, title=excluded.title
      `).bind(String(id), timestamp, teamId, title));
    }
  }
  for (let i = 0; i < statements.length; i += 50) {
    await env.DB.batch(statements.slice(i, i + 50));
  }
  await env.DB.prepare('DELETE FROM api_cache WHERE expires_at < ? AND saved_at < ?').bind(Date.now(), Date.now() - 7 * 86400000).run();
  await env.DB.prepare('DELETE FROM upcoming WHERE ts < ?').bind(Date.now() - 2 * 86400000).run();
  await env.DB.prepare('DELETE FROM api_locks WHERE until_ms < ?').bind(Date.now()).run();
  await env.DB.prepare('DELETE FROM api_minute_usage WHERE minute_key < ?').bind(new Date(Date.now() - 2 * 86400000).toISOString().slice(0, 16).replace(/\D/g, '')).run();
  return { synced: statements.length };
}

async function runLiveUpdate(env) {
  const now = Date.now();
  const upcoming = await env.DB.prepare(
    'SELECT fixture_id FROM upcoming WHERE ts >= ? AND ts <= ? LIMIT 1'
  ).bind(now - 4 * 3600000, now + 20 * 60000).first();
  const existingLive = await env.DB.prepare('SELECT fixture_id FROM live_state LIMIT 1').first();
  if (!upcoming && !existingLive) return { skipped: 'no-nearby-Morocco-match' };

  const teams = await getMoroccoTeams(env);
  // API-Football's live=all response includes the event timeline for in-play fixtures.
  // Reuse that single shared call instead of requesting every match separately.
  const details = (await getApiRows('/fixtures?live=all', env))
    .filter((f) => teamIdFor(teams, f));
  const liveIds = new Set();

  for (const fixture of details) {
    const id = String(fixture.fixture.id);
    liveIds.add(id);
    const teamId = teamIdFor(teams, fixture);
    const status = fixture.fixture.status.short;
    const events = Array.isArray(fixture.events) ? fixture.events : [];
    const state = await env.DB.prepare('SELECT status, event_count FROM live_state WHERE fixture_id = ?').bind(id).first();
    const score = scoreText(fixture);
    const notifications = [];

    if (!state) {
      if (LIVE_STATUSES.has(status)) {
        notifications.push(['start', status === '1H' ? '🟢 انطلقت المباراة' : '🟢 المباراة جارية الآن', score]);
      }
    } else {
      if (status === 'HT' && state.status !== 'HT') notifications.push(['ht', '⏸ نهاية الشوط الأول', score]);
      if (status === '2H' && state.status === 'HT') notifications.push(['start', '▶️ بداية الشوط الثاني', score]);
      for (const event of events.slice(Number(state.event_count || 0))) {
        const minute = `${event.time?.elapsed ?? ''}' ${event.player?.name || ''}`.trim();
        const detail = event.detail || '';
        if (event.type === 'Goal' && detail !== 'Missed Penalty') notifications.push(['goal', `⚽ هدف! ${minute}`, score]);
        else if (detail === 'Missed Penalty') notifications.push(['pen', '❌ ركلة جزاء ضائعة', `${minute} — ${score}`]);
        else if (event.type === 'Card' && (detail.includes('Red') || detail.includes('Second'))) notifications.push(['red', '🟥 بطاقة حمراء', `${minute} — ${score}`]);
        else if (event.type === 'Var' && detail.includes('Goal cancelled')) notifications.push(['var', '🚫 إلغاء هدف', `${minute} — ${score}`]);
        else if (event.type === 'Var' && detail.includes('Penalty confirmed')) notifications.push(['pen', '🎯 ركلة جزاء', `${minute} — ${score}`]);
      }
    }
    for (const notification of notifications) {
      await sendTopicNotification(env, teamId, notification[0], notification[1], notification[2], id);
    }
    await env.DB.prepare(`
      INSERT INTO live_state (fixture_id, status, event_count, day)
      VALUES (?, ?, ?, ?)
      ON CONFLICT(fixture_id) DO UPDATE SET status=excluded.status, event_count=excluded.event_count, day=excluded.day
    `).bind(id, status, events.length, String(fixture.fixture.date || '').slice(0, 10)).run();
  }

  const tracked = await env.DB.prepare('SELECT fixture_id, day FROM live_state').all();
  const missing = (tracked.results || []).filter((row) => !liveIds.has(row.fixture_id));
  const days = [...new Set(missing.map((row) => row.day).filter(Boolean))];
  const byDate = new Map();
  for (const day of days) {
    const rows = await getApiRows(`/fixtures?date=${day}&timezone=Africa/Casablanca`, env);
    byDate.set(day, new Map(rows.map((row) => [String(row.fixture.id), row])));
  }
  for (const row of missing) {
    const fixture = byDate.get(row.day)?.get(row.fixture_id);
    if (fixture && FINAL_STATUSES.has(fixture.fixture.status.short)) {
      await sendTopicNotification(env, teamIdFor(teams, fixture), 'end', '🏁 نهاية المباراة', scoreText(fixture), row.fixture_id);
    }
    if (!fixture || FINAL_STATUSES.has(fixture.fixture.status.short) || !LIVE_STATUSES.has(fixture.fixture.status.short)) {
      await env.DB.batch([
        env.DB.prepare('DELETE FROM live_state WHERE fixture_id = ?').bind(row.fixture_id),
        env.DB.prepare('DELETE FROM upcoming WHERE fixture_id = ?').bind(row.fixture_id),
      ]);
    }
  }
  return { liveMatches: details.length };
}

async function sendReminders(env) {
  const now = Date.now();
  const result = await env.DB.prepare(
    'SELECT fixture_id, ts, team_id, title, sent_json FROM upcoming WHERE ts > ? AND ts < ?'
  ).bind(now, now + 25 * 3600000).all();
  let sent = 0;
  for (const match of result.results || []) {
    const remaining = Number(match.ts) - now;
    let alreadySent = {};
    try { alreadySent = JSON.parse(match.sent_json || '{}'); } catch { alreadySent = {}; }
    const reminders = [
      ['r24', 86400000, 'غدًا'],
      ['r1', 3600000, 'بعد ساعة'],
      ['r15', 900000, 'بعد 15 دقيقة'],
    ];
    for (const [key, threshold, label] of reminders) {
      if (remaining <= threshold && remaining > threshold - 6 * 60000 && !alreadySent[key]) {
        const ok = await sendTopicNotification(env, match.team_id, key, '⏰ تذكير بالمباراة', `${match.title} — ${label}`, match.fixture_id);
        if (ok) {
          alreadySent[key] = true;
          await env.DB.prepare('UPDATE upcoming SET sent_json = ? WHERE fixture_id = ?').bind(JSON.stringify(alreadySent), match.fixture_id).run();
          sent++;
        }
      }
    }
  }
  return { remindersSent: sent };
}

async function handleAdminSync(request, env) {
  if (!env.ADMIN_TOKEN) return json({ error: 'ADMIN_TOKEN secret is not configured' }, 503);
  const auth = request.headers.get('authorization') || '';
  if (auth !== `Bearer ${env.ADMIN_TOKEN}`) return json({ error: 'Unauthorized' }, 401);
  try {
    const result = await syncUpcoming(env);
    return json({ ok: true, ...result });
  } catch (error) {
    return json({ ok: false, error: error.message }, error.status || 500);
  }
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: {
      'access-control-allow-origin': '*', 'access-control-allow-methods': 'GET,POST,OPTIONS',
      'access-control-allow-headers': 'Content-Type,Authorization', 'access-control-max-age': '86400',
    } });

    if (url.pathname === '/_admin/sync') {
      if (request.method !== 'POST') return json({ error: 'POST only' }, 405);
      return handleAdminSync(request, env);
    }
    if (request.method !== 'GET') return json({ errors: { method: 'GET only' }, response: [] }, 405);

    const route = (url.searchParams.get('path') || '').replace(/^\/+/, '');
    if (!route || route === 'health') {
      try {
        const schema = await env.DB.prepare("SELECT name FROM sqlite_master WHERE type='table' AND name='api_cache'").first();
        if (!schema) throw new Error('D1 migrations have not been applied');
        return json({ ok: true, service: 'Morocco+', backend: 'Cloudflare Workers + D1', database: 'connected', apiFootballSecret: Boolean(env.API_FOOTBALL_KEY), fcmSecret: Boolean(env.FCM_SERVICE_ACCOUNT_JSON) });
      } catch (error) {
        return json({ ok: false, service: 'Morocco+', error: 'D1 database is not connected' }, 503);
      }
    }
    try {
      const allowed = ALLOWED_PARAMS[route];
      if (!allowed) return json({ errors: { path: 'Unsupported API endpoint' }, response: [] }, 400);
      const params = new URLSearchParams();
      for (const [key, value] of url.searchParams.entries()) {
        if (key === 'path') continue;
        if (!allowed.has(key) || value.length > 200) return json({ errors: { query: 'Unsupported query parameter' }, response: [] }, 400);
        params.set(key, value);
      }
      const target = `/${route}${params.toString() ? `?${params.toString()}` : ''}`;
      const payload = await cachedApi(target, env);
      return json(payload, 200);
    } catch (error) {
      console.error('Morocco+ API error:', error.message);
      return json({ errors: { proxy: error.message }, response: [] }, error.status || 502);
    }
  },

  async scheduled(controller, env, ctx) {
    if (controller.cron === '*/5 * * * *') {
      ctx.waitUntil((async () => {
        const live = await runLiveUpdate(env).catch((error) => { console.error('Live schedule failed:', error.message); });
        const reminders = await sendReminders(env).catch((error) => { console.error('Reminder schedule failed:', error.message); });
        console.log('Five-minute jobs completed', { live, reminders });
      })());
    } else if (controller.cron === '0 */12 * * *') {
      ctx.waitUntil(syncUpcoming(env).then((result) => console.log('Upcoming fixtures synced', result)).catch((error) => console.error('Sync schedule failed:', error.message)));
    }
  },
};
