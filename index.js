// NobleHost generic Node egg runs this file on every start.
// Hermes itself is Python, so this launcher spawns bootstrap.sh (bash)
// and stays alive until it exits, piping all output to the panel console.
const { spawn } = require('child_process');
const path = require('path');

const script = path.join(__dirname, 'bootstrap.sh');
console.log('[launcher] starting Hermes bootstrap:', script);

const child = spawn('bash', [script], {
  stdio: 'inherit',
  cwd: __dirname,
  env: process.env,
});

child.on('exit', (code) => {
  console.log(`[launcher] bootstrap exited with code ${code}`);
  process.exit(code === null ? 1 : code);
});

child.on('error', (err) => {
  console.error('[launcher] failed to start bootstrap:', err);
  process.exit(1);
});
