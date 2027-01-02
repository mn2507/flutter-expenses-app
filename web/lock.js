// The app lock. A passkey on this device, used with a fingerprint, face or
// screen lock, gives a secret (WebAuthn's "prf") that is not stored anywhere.
// Two keys come from it: one encrypts what the app stores in this browser, the
// other has to accompany every request for access to Google Drive. Without the
// passkey neither works, whatever someone does to this page.

(() => {
  // {id, transports, state}. The state is "new" until the data is encrypted.
  const STORED = 'lock';
  const INPUT = new TextEncoder().encode('whalespend app lock');
  const IDLE = 5 * 60 * 1000;

  const lock = () => JSON.parse(localStorage.getItem(STORED));
  const random = (n) => crypto.getRandomValues(new Uint8Array(n));

  function toBase64(bytes) {
    let text = '';
    for (const b of bytes) text += String.fromCharCode(b);
    return btoa(text);
  }
  const fromBase64 = (text) => Uint8Array.from(atob(text), (c) => c.charCodeAt(0));

  class NoSecret extends Error {}

  /** Asks for the fingerprint, face or screen lock and gives the keys. */
  async function ask(signal) {
    const { id, transports } = lock();
    const used = await navigator.credentials.get({
      signal,
      publicKey: {
        challenge: random(32),
        allowCredentials: [{ type: 'public-key', id: fromBase64(id), transports }],
        userVerification: 'required',
        extensions: { prf: { eval: { first: INPUT } } },
      },
    });
    const secret = used.getClientExtensionResults().prf?.results?.first;
    if (!secret) throw new NoSecret();
    const root = await crypto.subtle.importKey('raw', secret, 'HKDF', false, ['deriveKey', 'deriveBits']);
    const from = (info) => ({
      name: 'HKDF',
      hash: 'SHA-256',
      salt: new Uint8Array(),
      info: new TextEncoder().encode(info),
    });
    const key = await crypto.subtle.deriveKey(from('data'), root, { name: 'AES-GCM', length: 256 }, false, [
      'encrypt',
      'decrypt',
    ]);
    return {
      session: toBase64(new Uint8Array(await crypto.subtle.deriveBits(from('session'), root, 256))),
      async seal(text) {
        const iv = random(12);
        const data = await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, new TextEncoder().encode(text));
        return toBase64(iv) + toBase64(new Uint8Array(data));
      },
      async open(sealed) {
        const iv = fromBase64(sealed.slice(0, 16));
        const data = await crypto.subtle.decrypt({ name: 'AES-GCM', iv }, key, fromBase64(sealed.slice(16)));
        return new TextDecoder().decode(data);
      },
    };
  }

  // The app covers itself after this long out of view. From then on, only
  // unlocking counts as use, or moving the mouse would keep the keys here.
  const AWAY = 30 * 1000;
  let away = false;
  let restartIdleTimer = () => {};

  /** Shows the lock screen until the user unlocks. */
  function askOnScreen() {
    const element = (id) => document.getElementById(id);
    const isNew = lock().state === 'new';
    element('lock').hidden = false;
    element('lock-other').textContent = isNew ? 'Keep it unlocked' : 'Can’t unlock?';
    return new Promise((resolve) => {
      const done = (keys) => {
        element('lock').remove();
        if (keys) startIdleTimer();
        resolve(keys);
      };
      const withoutLock = () => {
        localStorage.removeItem(STORED);
        done(null);
      };
      let asking;
      const unlock = async () => {
        // Pressing the button again starts over, in case the question got lost.
        asking?.abort();
        const mine = (asking = new AbortController());
        element('lock-problem').textContent = '';
        try {
          done(await ask(mine.signal));
        } catch (e) {
          if (!(e instanceof NoSecret)) return;
          if (isNew) return withoutLock();
          reportProblem(e, 'lock.key');
          element('lock-problem').textContent =
            'This browser could not get the key from your passkey. Please try again.';
        }
      };
      element('lock-open').onclick = unlock;
      element('lock-other').onclick = () => {
        if (isNew) return withoutLock();
        element('lock-help').hidden = false;
        element('lock-other').hidden = true;
      };
      element('lock-erase').onclick = erase;
      if (document.hasFocus()) unlock();
    });
  }

  /** For when the passkey is gone: removes what can no longer be read. */
  async function erase() {
    await fetch('auth/logout', { method: 'POST' }).catch(() => {});
    localStorage.removeItem(STORED);
    tabs.postMessage('');
    for (const { name } of await indexedDB.databases()) {
      await new Promise((resolve) => (indexedDB.deleteDatabase(name).onsuccess = resolve));
    }
    location.reload();
  }

  // Opening the page anew is what forgets the keys and the data in memory.
  function startIdleTimer() {
    let timer;
    const restart = (restartIdleTimer = () => {
      if (away) return;
      clearTimeout(timer);
      timer = setTimeout(() => location.reload(), IDLE);
    });
    let left = 0;
    addEventListener('visibilitychange', () => {
      if (document.hidden) left = Date.now();
      else if (Date.now() - left > AWAY) away = true;
    });
    for (const type of ['pointerdown', 'pointermove', 'keydown', 'wheel', 'touchmove']) {
      addEventListener(type, restart, { capture: true, passive: true });
    }
    restart();
  }

  // Tabs that were open when the lock was turned on or off start again too.
  const tabs = new BroadcastChannel('lock');
  tabs.onmessage = () => location.reload();

  let keys = lock() ? askOnScreen() : Promise.resolve(null);

  /** Used by lib/services/app_lock_web.dart. */
  window.appLock = {
    async available() {
      return (await window.PublicKeyCredential?.isUserVerifyingPlatformAuthenticatorAvailable?.()) ?? false;
    },

    /** Makes the passkey. The data is encrypted when the page opens again. */
    async turnOn() {
      const made = await navigator.credentials.create({
        publicKey: {
          challenge: random(32),
          rp: { name: 'Whalespend' },
          user: { id: random(16), name: 'Whalespend lock', displayName: 'Whalespend lock' },
          pubKeyCredParams: [
            { type: 'public-key', alg: -7 },
            { type: 'public-key', alg: -257 },
          ],
          authenticatorSelection: {
            authenticatorAttachment: 'platform',
            residentKey: 'required',
            userVerification: 'required',
          },
          extensions: { prf: { eval: { first: INPUT } } },
        },
      });
      if (!made.getClientExtensionResults().prf?.enabled) return false;
      const transports = made.response.getTransports?.() ?? ['internal'];
      localStorage.setItem(
        STORED,
        JSON.stringify({ id: toBase64(new Uint8Array(made.rawId)), transports, state: 'new' }),
      );
      return true;
    },

    /** The keys, once the user unlocked, or null without a lock. Given once. */
    take() {
      const taken = keys;
      keys = Promise.resolve(null);
      return taken;
    },

    /** Asks again and tells whether it is the same passkey. */
    async check(session) {
      const same = (await ask()).session === session;
      if (same) {
        away = false;
        restartIdleTimer();
      }
      return same;
    },

    state: () => lock()?.state ?? '',
    encrypted: () => localStorage.setItem(STORED, JSON.stringify({ ...lock(), state: 'on' })),
    remove() {
      localStorage.removeItem(STORED);
      tabs.postMessage('');
    },
    restartOtherTabs: () => tabs.postMessage(''),
    restart() {
      tabs.postMessage('');
      location.reload();
    },
  };
})();
