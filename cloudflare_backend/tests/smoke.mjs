import worker from '../src/index.js';

const db = {
  prepare(sql) {
    return {
      async first() {
        if (sql.includes("name='api_cache'")) return { name: 'api_cache' };
        return null;
      },
    };
  },
};

const health = await worker.fetch(new Request('https://example.workers.dev/?path=health'), { DB: db });
if (health.status !== 200) throw new Error(`Health route returned ${health.status}`);
const healthBody = await health.json();
if (healthBody.ok !== true || healthBody.database !== 'connected' || healthBody.apiFootballSecret !== false) throw new Error('Health route payload is wrong');

const unknown = await worker.fetch(new Request('https://example.workers.dev/?path=not-a-route'), { DB: db });
if (unknown.status !== 400) throw new Error(`Unknown route returned ${unknown.status}, expected 400`);

const options = await worker.fetch(new Request('https://example.workers.dev/', { method: 'OPTIONS' }), { DB: db });
if (options.status !== 204) throw new Error(`OPTIONS returned ${options.status}, expected 204`);

console.log('Morocco+ Worker smoke tests passed.');
