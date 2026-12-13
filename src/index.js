import { Hono } from 'hono';

const app = new Hono();
const quotes = [
  'The secret of getting ahead is getting started.',
  'It always seems impossible until it is done.',
  'Great things are done by a series of small things brought together.',
  'Believe you can and you are halfway there.',
  'Success is the sum of small efforts repeated day in and day out.',
];

let requestsTotal = 0;
let workResult = 1;

app.use('*', async (_context, next) => {
  requestsTotal += 1;
  await next();
});

app.get('/healthz', (context) => context.text('ok'));
app.get('/readyz', (context) => context.text('ok'));
app.get('/metrics', (context) => context.text(
  '# HELP http_requests_total Total HTTP requests received.\n' +
  '# TYPE http_requests_total counter\n' +
  `http_requests_total ${requestsTotal}\n`,
  200,
  { 'Content-Type': 'text/plain; version=0.0.4; charset=utf-8' },
));

app.get('/api/quote', (context) => {
  const deadline = performance.now() + 100;
  let result = workResult;
  while (performance.now() < deadline) {
    for (let i = 0; i < 1000; i += 1) {
      result = Math.imul(result ^ i, 1664525) + 1013904223;
    }
  }
  workResult = result;
  return context.json({ quote: quotes[Math.floor(Math.random() * quotes.length)] });
});

const server = Bun.serve({
  port: Number(process.env.PORT || 3000),
  fetch: app.fetch,
});

for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => server.stop());
}
