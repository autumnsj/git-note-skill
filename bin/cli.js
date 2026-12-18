#!/usr/bin/env node
'use strict';

const { spawnSync } = require('child_process');
const path = require('path');

const pkgRoot = path.resolve(__dirname, '..');
const installSh = path.join(pkgRoot, 'install.sh');
const userArgs = process.argv.slice(2);

const skipLocalFlags = new Set([
  '--repo',
  '--ref',
  '--from-local',
  '--update',
  '--uninstall',
  '--status',
  '-h',
  '--help',
]);

const hasSkipFlag = userArgs.some((arg) => skipLocalFlags.has(arg));
const args = hasSkipFlag ? userArgs : ['--from-local', pkgRoot, ...userArgs];

const res = spawnSync('bash', [installSh, ...args], { stdio: 'inherit' });

if (res.error) {
  console.error(`Error: failed to run install.sh with bash: ${res.error.message}`);
  process.exit(1);
}

process.exit(res.status === null ? 1 : res.status);
