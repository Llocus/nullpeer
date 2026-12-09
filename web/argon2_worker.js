let ready = false;
let failure = null;

try {
  importScripts('argon2.umd.min.js');
  ready = typeof hashwasm !== 'undefined' && typeof hashwasm.argon2id === 'function';
} catch (error) {
  failure = error && error.message ? error.message : String(error);
}

self.onmessage = async (event) => {
  const { id, password, salt, iterations, memorySize, hashLength, parallelism } = event.data;
  if (!ready) {
    self.postMessage({ id, success: false, error: failure || 'argon2 unavailable' });
    return;
  }
  try {
    const hash = await hashwasm.argon2id({
      password: new Uint8Array(password),
      salt: new Uint8Array(salt),
      iterations,
      memorySize,
      hashLength,
      parallelism,
      outputType: 'binary',
    });
    self.postMessage({ id, success: true, hash: Array.from(hash) });
  } catch (error) {
    self.postMessage({ id, success: false, error: error && error.message ? error.message : String(error) });
  }
};
