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
      if (navigator.onLine) reportProblem(e, 'page.offline');
    }
  });
}

// Text recognition runs in this browser: the photo is not uploaded. Its files
// are big, so they load the first time a receipt is read, and those of another
// language the first time there is a receipt in it.
const languages = {
  // Before Chinese, whose characters it shares.
  'jpn+eng': /[\u3040-\u9fff]/,
  'chi_sim+eng': /[\u3400-\u9fff]/,
  'kor+eng': /[\uac00-\ud7af]/,
  'tam+eng': /[\u0b80-\u0bff]/,
  'hin+eng': /[\u0900-\u097f]/,
};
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

const linesOf = (data) => (data.blocks ?? []).flatMap((b) => b.paragraphs.flatMap((p) => p.lines));

/** The lines of text in a picture, in whichever language it is. */
async function readInAnyLanguage(worker, url) {
  const read = async (language) => {
    await worker.reinitialize(language);
    return (await worker.recognize(url, { rotateAuto: true }, { blocks: true })).data;
  };
  const english = await read('eng');
  // Malay, Indonesian and others in the same letters read well enough as
  // English. Foreign letters don't, and neither does a blurred photo.
  if (english.confidence >= 65) return linesOf(english);
  for (const [language, letters] of Object.entries(languages)) {
    const lines = linesOf(await read(language));
    const own = lines.flatMap((l) => l.words).filter((w) => letters.test(w.text));
    // Only the right language is sure of its own letters.
    if (own.length >= 3 && own.reduce((sum, w) => sum + w.confidence, 0) / own.length >= 80) return lines;
  }
  return linesOf(english);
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
  const lines = await readInAnyLanguage(worker, url);
  return JSON.stringify(
    lines.flatMap(columns).map((words) => {
      const boxes = words.map((w) => w.bbox);
      return [
        // Chinese and Japanese have no spaces between words.
        words.map((w) => w.text).join(' ').replace(/(?<=[\u3040-\u9fff]) (?=[\u3040-\u9fff])/g, ''),
        boxes[0].x0,
        Math.min(...boxes.map((b) => b.y0)),
        boxes.at(-1).x1,
        Math.max(...boxes.map((b) => b.y1)),
      ];
    }),
  );
};
