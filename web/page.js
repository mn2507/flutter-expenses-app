// What the page does around the app: the loading screen, working offline, and
// reading receipts.

addEventListener('flutter-first-frame', () => {
  const splash = document.getElementById('splash');
  splash.style.opacity = '0';
  setTimeout(() => splash.remove(), 250);
});

// Asks the browser not to clear what the app stores when space runs low.
navigator.storage?.persist?.();

if ('serviceWorker' in navigator && location.hostname !== 'localhost') {
  addEventListener('flutter-first-frame', async () => {
    try {
      await navigator.serviceWorker.register('sw.js');
      const { active } = await navigator.serviceWorker.ready;
      // The first visit loaded these before the service worker was there.
      const loaded = performance.getEntriesByType('resource').map((r) => r.name);
      active.postMessage([location.origin + '/', ...loaded]);
    } catch (e) {
      console.warn('The app will not open without a connection:', e);
    }
  });
}

// Text recognition runs in this browser: the photo is not uploaded. Its files
// are big, so they load the first time a receipt is read.
let reader;
async function openReader() {
  await new Promise((resolve, reject) => {
    const script = document.createElement('script');
    script.src = 'ocr/tesseract.min.js';
    script.onload = resolve;
    script.onerror = () => reject(new Error('Text recognition is not part of this build'));
    document.head.append(script);
  });
  const path = new URL('ocr', document.baseURI).href;
  return Tesseract.createWorker('eng', 1, {
    workerPath: path + '/worker.min.js',
    corePath: path,
    langPath: path,
    workerBlobURL: false,
  });
}

/** The lines of text in a photo, as JSON: [[text, left, top, right, bottom], ...]. */
window.readReceiptText = async (url) => {
  reader ??= openReader();
  let worker;
  try {
    worker = await reader;
  } catch (e) {
    reader = undefined;
    throw e;
  }
  const { data } = await worker.recognize(url, {}, { blocks: true });
  const lines = (data.blocks ?? []).flatMap((b) => b.paragraphs.flatMap((p) => p.lines));
  return JSON.stringify(lines.map((l) => [l.text.trim(), l.bbox.x0, l.bbox.y0, l.bbox.x1, l.bbox.y1]));
};
