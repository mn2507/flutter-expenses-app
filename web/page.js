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

/** Splits a line where a wide gap separates two columns, such as a label and its value. */
function columns({ words }) {
  const parts = [];
  for (const word of words) {
    const last = parts.at(-1)?.at(-1);
    if (last && word.bbox.x0 - last.bbox.x1 < 1.5 * (last.bbox.y1 - last.bbox.y0)) parts.at(-1).push(word);
    else parts.push([word]);
  }
  return parts;
}

/** The pieces of text in a picture, as JSON: [[text, left, top, right, bottom], ...]. */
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
  return JSON.stringify(
    lines.flatMap(columns).map((words) => {
      const boxes = words.map((w) => w.bbox);
      return [
        words.map((w) => w.text).join(' '),
        boxes[0].x0,
        Math.min(...boxes.map((b) => b.y0)),
        boxes.at(-1).x1,
        Math.max(...boxes.map((b) => b.y1)),
      ];
    }),
  );
};
