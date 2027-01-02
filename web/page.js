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
// are big, so they load the first time a receipt is read.
let recognition;
function openRecognition() {
  return new Promise((resolve, reject) => {
    const script = document.createElement('script');
    script.src = 'ocr/ort.wasm.min.js';
    script.onload = () => {
      ort.env.wasm.wasmPaths = new URL('ocr/', document.baseURI).href;
      ort.env.logLevel = 'error';
      // In the background, so that the app stays responsive.
      ort.env.wasm.proxy = true;
      resolve();
    };
    script.onerror = () => {
      recognition = undefined;
      reject(new Error('Text recognition is not part of this build'));
    };
    document.head.append(script);
  });
}
window.openTextModel = async (name) => {
  await (recognition ??= openRecognition());
  return ort.InferenceSession.create(new URL(`ocr/${name}.onnx`, document.baseURI).href);
};
window.runTextModel = async (session, input, shape) => {
  const out = await session.run({ [session.inputNames[0]]: new ort.Tensor('float32', input, shape) });
  return session.outputNames.map((name) => out[name].data);
};
window.closeTextModel = (session) => session.release();
