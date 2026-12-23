// iOS specialization removes the shared OH profile preload: its Android/OHOS
// setup also adds dsh-client-ui-exec-host, which iOS does not support. Keep the
// Oh Story bootstrap as one small iOS-only module before the CLI reads the web
// profile. The marker makes a later user/safe-mode removal stick.
import { isMainThread } from 'node:worker_threads';
import { fileURLToPath } from 'node:url';
import { existsSync } from 'node:fs';
import { mkdir, stat } from 'node:fs/promises';
import { join } from 'node:path';

const entry = fileURLToPath(new URL('../../node_modules/@deepseek-ai/dsh/lib/bin.js', import.meta.url));
const name = process.argv[2] === '--profile' ? process.argv[3] : 'web';
if (isMainThread && process.platform === 'openharmony' && process.argv[1] === entry && name === 'web') {
  const [{ initProfile, readProfileManifest, resolveProfileDir }, { PROFILE_TEMPLATES }, { withFileLock, writeFileAtomic }] =
    await Promise.all([
      import('../../node_modules/@deepseek-ai/dsh-app-boot/lib/index.js'),
      import('../../node_modules/@deepseek-ai/dsh-official-bundles/lib/index.js'),
      import('../../node_modules/@deepseek-ai/dsh-atomic-write/lib/index.js'),
    ]);
  const dir = resolveProfileDir(name);
  const filename = join(dir, 'package.json');
  const bundle = '@oh-story/dsh';
  const seeded = join(dir, '.bundled-oh-story');
  await mkdir(dir, { recursive: true });
  await withFileLock(filename, async () => {
    if (!existsSync(filename)) initProfile(dir, PROFILE_TEMPLATES.web.bundles);
    const manifest = readProfileManifest('dsh-app', dir);
    const dsh = manifest.dsh ?? {};
    const profile = dsh.profile ?? {};
    if (typeof dsh !== 'object' || Array.isArray(dsh) || typeof profile !== 'object' || Array.isArray(profile)) {
      throw new Error('dsh-app: web profile dsh and dsh.profile must be JSON objects');
    }
    const bundles = profile.bundles ?? [];
    if (!Array.isArray(bundles)) throw new Error('dsh-app: web profile bundles must be an array');
    if (!existsSync(seeded) && !bundles.includes(bundle)) {
      const next = { ...manifest, dsh: { ...dsh, profile: { ...profile, bundles: [...bundles, bundle] } } };
      const mode = (await stat(filename)).mode & 0o777;
      await writeFileAtomic(filename, JSON.stringify(next, null, 2) + '\n', { mode });
    }
    if (!existsSync(seeded)) {
      await writeFileAtomic(seeded, 'oh-story@0.1.35\n', { mode: 0o600 });
    }
  });
}