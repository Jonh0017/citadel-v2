// Monta o Citadel para PC (Windows x64): copia só o necessário para uma pasta limpa,
// empacota com o @electron/packager e liga os "fuses" de segurança no executável.
// Uso: node scripts/pack.mjs https://chat.<dominio>   (a última linha impressa é a pasta do app)
import { cp, mkdir, readdir, readFile, rm, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { packager } from '@electron/packager';
import { flipFuses, FuseV1Options, FuseVersion } from '@electron/fuses';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const repo = path.resolve(root, '..');
const url = process.argv[2] ?? '';
if (!/^https:\/\/chat\.[a-z0-9.-]+\/?$/.test(url)) {
  console.error('uso: node scripts/pack.mjs https://chat.<dominio>');
  process.exit(1);
}
const readJSON = async (file) => JSON.parse(await readFile(file, 'utf8'));
const { version } = await readJSON(path.join(root, 'package.json'));
const electronVersion = (await readJSON(path.join(root, 'node_modules', 'electron', 'package.json'))).version;
const out = path.join(repo, 'dist', 'desktop');
const stage = path.join(out, 'stage');
const icon = path.join(repo, 'deploy', 'cinny', 'icons', 'citadel.ico');

// Só o código do app e o endereço do Citadel: nada de node_modules nem ferramentas de build.
await rm(stage, { recursive: true, force: true });
await mkdir(path.join(stage, 'assets'), { recursive: true });
await cp(path.join(root, 'src'), path.join(stage, 'src'), { recursive: true });
await cp(icon, path.join(stage, 'assets', 'citadel.ico'));
await writeFile(path.join(stage, 'app-config.json'), `${JSON.stringify({ url }, null, 2)}\n`);
await writeFile(path.join(stage, 'package.json'),
  `${JSON.stringify({ name: 'citadel', productName: 'Citadel', version, main: 'src/main.js', private: true }, null, 2)}\n`);

const [appDir] = await packager({
  dir: stage,
  out,
  overwrite: true,
  platform: 'win32',
  arch: 'x64',
  electronVersion,
  name: 'Citadel',
  executableName: 'Citadel',
  appVersion: version,
  buildVersion: version,
  appCopyright: 'Citadel',
  icon,
  asar: true,
  prune: false,
  quiet: true,
  win32metadata: {
    CompanyName: 'Citadel',
    ProductName: 'Citadel',
    FileDescription: 'Citadel',
    InternalName: 'Citadel',
    OriginalFilename: 'Citadel.exe',
  },
});

// Textos internos do Chromium só em português e inglês (os outros ~50 idiomas pesam no download).
const locales = path.join(appDir, 'locales');
for (const file of await readdir(locales)) {
  if (file !== 'pt-BR.pak' && file !== 'en-US.pak') await rm(path.join(locales, file));
}

// O executável não vira um Node genérico, não aceita depurador por linha de comando nem
// NODE_OPTIONS, só carrega o app de dentro do .asar e guarda cookies cifrados.
await flipFuses(path.join(appDir, 'Citadel.exe'), {
  version: FuseVersion.V1,
  [FuseV1Options.RunAsNode]: false,
  [FuseV1Options.EnableCookieEncryption]: true,
  [FuseV1Options.EnableNodeOptionsEnvironmentVariable]: false,
  [FuseV1Options.EnableNodeCliInspectArguments]: false,
  [FuseV1Options.OnlyLoadAppFromAsar]: true,
  [FuseV1Options.GrantFileProtocolExtraPrivileges]: false,
});
await rm(stage, { recursive: true, force: true });
console.log(appDir);
