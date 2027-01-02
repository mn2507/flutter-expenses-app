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

// The camera at the back, for taking a picture of a receipt.
window.openCamera = async () => {
  let stream;
  try {
    stream = await navigator.mediaDevices.getUserMedia({
      audio: false,
      video: { facingMode: 'environment', width: { ideal: 3840 }, height: { ideal: 2160 } },
    });
  } catch (e) {
    const problem = { NotAllowedError: 'refused', NotFoundError: 'missing', TypeError: 'missing' }[e.name];
    return { problem: problem ?? e.name };
  }
  const [track] = stream.getVideoTracks();
  const video = document.createElement('video');
  video.muted = true;
  video.playsInline = true;
  video.srcObject = stream;
  video.style.cssText = 'width:100%;height:100%;object-fit:cover';
  // Some browsers refuse to play what is not on the page yet; show() tries again.
  video.play().catch(() => {});
  return {
    video,
    hasLight: !!track.getCapabilities?.().torch,
    show: (parent) => {
      parent.append(video);
      video.play().catch(() => {});
    },
    light: (on) => track.applyConstraints({ advanced: [{ torch: on }] }),
    close: () => {
      for (const t of stream.getTracks()) t.stop();
      video.srcObject = null;
    },
  };
};
window.takePicture = async (video) => {
  const { videoWidth: width, videoHeight: height } = video;
  if (!width) throw new Error('The camera shows nothing yet');
  const scale = Math.min(1, 2400 / Math.max(width, height));
  const canvas = document.createElement('canvas');
  canvas.width = Math.round(width * scale);
  canvas.height = Math.round(height * scale);
  canvas.getContext('2d').drawImage(video, 0, 0, canvas.width, canvas.height);
  const blob = await new Promise((resolve) => canvas.toBlob(resolve, 'image/jpeg', 0.85));
  return new Uint8Array(await blob.arrayBuffer());
};
