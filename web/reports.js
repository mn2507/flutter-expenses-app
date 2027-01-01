// Tells our server what goes wrong in the page around the app: the lock screen,
// the files the app consists of, reading receipts and the service worker. What
// goes wrong in the app itself, lib/services/problem_reports.dart reports.
//
// Only after the person agreed, and only the kind of error, where in the code it
// happened and a fixed word for the part of the page. Messages can quote
// anything, so they stay out.

(() => {
  let left = 5;
  const sent = new Set();

  const hex = (bytes) => [...bytes].map((b) => b.toString(16).padStart(2, '0')).join('');

  /** The places in the code from a stack, the last call at the end. */
  const framesOf = (stack) =>
    String(stack)
      .split('\n')
      .map((line) => line.match(/^\s*(?:at )?(?:(.*?)(?: \(|@))?(https?:\/\/[^\s)]+?):(\d+):(\d+)\)?$/))
      .filter((m) => m && new URL(m[2]).origin === location.origin)
      .map(([, name, url, line, column]) => ({
        function: /^[\w$.<> ]{1,80}$/.test(name ?? '') ? name : '?',
        filename: 'app://' + new URL(url).pathname,
        lineno: Number(line),
        colno: Number(column),
        in_app: true,
      }))
      .reverse();

  async function send({ name, stack }, area) {
    const type = /^\w{1,60}$/.test(name ?? '') ? name : 'Error';
    const frames = framesOf(stack);
    // Nothing of ours, such as a fault in a browser extension.
    if (stack && !frames.length) return;
    const cause = JSON.stringify([area, type, frames.at(-1)]);
    if (localStorage.getItem('reports') !== 'on' || left <= 0 || sent.has(cause)) return;
    left--;
    sent.add(cause);
    const app = await (await fetch('version.json')).json();
    const event = {
      event_id: hex(crypto.getRandomValues(new Uint8Array(16))),
      timestamp: Date.now() / 1000,
      platform: 'javascript',
      level: 'error',
      environment: 'release',
      release: `${app.package_name}@${app.version}+${app.build_number}`,
      tags: { area },
      exception: { values: [{ type, ...(frames.length && { stacktrace: { frames } }) }] },
      // Sentry reads the names and versions of the browser and system from this.
      request: { headers: { 'User-Agent': navigator.userAgent } },
      sdk: { name: 'whalespend.page', version: '1', settings: { infer_ip: 'never' } },
    };
    const lines = [{ event_id: event.event_id }, { type: 'event' }, event];
    await fetch('api/problem', { method: 'POST', body: lines.map((l) => JSON.stringify(l)).join('\n') });
  }

  /** [area] is a fixed word, never anything that was read or typed. */
  window.reportProblem = (error, area) => send(error ?? {}, area).catch(() => {});

  addEventListener(
    'error',
    (event) => {
      if (event.error) reportProblem(event.error, 'page');
      // A file of the app that did not load. Without a connection that is normal.
      else if (event.target?.tagName === 'SCRIPT' && navigator.onLine) reportProblem({ name: 'LoadError' }, 'page.load');
    },
    true,
  );
  addEventListener('unhandledrejection', (event) => navigator.onLine && reportProblem(event.reason, 'page.promise'));
  navigator.serviceWorker?.addEventListener('message', (event) => reportProblem(event.data, 'page.offline'));
})();
