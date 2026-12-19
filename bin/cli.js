#!/usr/bin/env node
'use strict';

const { spawnSync } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');

const pkgRoot = path.resolve(__dirname, '..');
const installSh = path.join(pkgRoot, 'install.sh');
const userArgs = process.argv.slice(2);

const AGENTS = [
  { id: 'antigravity', label: 'Antigravity' },
  { id: 'claude', label: 'Claude Code' },
  { id: 'codex', label: 'Codex' },
  { id: 'cursor', label: 'Cursor' },
  { id: 'opencode', label: 'OpenCode' },
  { id: 'pi', label: 'Pi' },
  { id: 'hermes', label: 'Hermes' },
  { id: 'openclaw', label: 'OpenClaw' },
  { id: 'windsurf', label: 'Windsurf' },
  { id: 'copilot', label: 'GitHub Copilot' },
  { id: 'cline', label: 'Cline' },
  { id: 'roo', label: 'Roo Code' },
  { id: 'kilo', label: 'Kilo Code' },
  { id: 'amp', label: 'Amp' },
  { id: 'goose', label: 'Goose' },
  { id: 'kiro', label: 'Kiro' },
  { id: 'droid', label: 'Factory Droid' },
  { id: 'augment', label: 'Augment' },
  { id: 'trae', label: 'Trae' },
];

function runInstallSh(args) {
  const res = spawnSync('bash', [installSh, ...args], { stdio: 'inherit' });
  if (res.error) {
    console.error(`Error: failed to run install.sh with bash: ${res.error.message}`);
    process.exit(1);
  }
  process.exit(res.status === null ? 1 : res.status);
}

function expandTilde(p) {
  if (p === '~') return os.homedir();
  if (p.startsWith('~/')) return path.join(os.homedir(), p.slice(2));
  return p;
}

function agentDetectDir(id, scope, baseDir) {
  const home = os.homedir();
  const xdg = process.env.XDG_CONFIG_HOME || path.join(home, '.config');
  if (scope === 'global') {
    switch (id) {
      case 'antigravity': return path.join(baseDir, '.gemini', 'config');
      case 'opencode': return path.join(xdg, 'opencode');
      case 'amp': return path.join(xdg, 'amp');
      case 'goose': return path.join(xdg, 'goose');
      case 'pi': return path.join(baseDir, '.pi', 'agent');
      case 'hermes': return process.env.HERMES_HOME || path.join(home, '.hermes');
      case 'windsurf': return path.join(baseDir, '.codeium', 'windsurf');
      case 'copilot': return path.join(baseDir, '.copilot');
      case 'kilo': return path.join(baseDir, '.kilocode');
      case 'droid': return path.join(baseDir, '.factory');
      default: return path.join(baseDir, `.${id}`);
    }
  }
  switch (id) {
    case 'antigravity': return path.join(baseDir, '.agent');
    case 'copilot': return path.join(baseDir, '.github');
    case 'kilo': return path.join(baseDir, '.kilocode');
    case 'droid': return path.join(baseDir, '.factory');
    default: return path.join(baseDir, `.${id}`);
  }
}

function isDir(p) {
  try {
    return fs.statSync(p).isDirectory();
  } catch {
    return false;
  }
}

function isSymlink(p) {
  try {
    return fs.lstatSync(p).isSymbolicLink();
  } catch {
    return false;
  }
}

function readExistingNoteDir(configFile) {
  try {
    if (fs.existsSync(configFile)) {
      const content = fs.readFileSync(configFile, 'utf8');
      for (const key of ['NOTE_REPO_DIR', 'SJNOTE_DIR']) {
        const re = new RegExp(`^\\s*(?:export\\s+)?${key}=(.*)$`, 'gm');
        let m;
        let last = '';
        while ((m = re.exec(content)) !== null) {
          last = m[1].trim();
        }
        if (last) {
          if (last.startsWith('"') && last.includes('"', 1)) {
            return last.slice(1, last.indexOf('"', 1));
          }
          if (last.startsWith("'") && last.includes("'", 1)) {
            return last.slice(1, last.indexOf("'", 1));
          }
          return last.split('#')[0].trim();
        }
      }
    }
  } catch {
    // ignore read errors
  }
  return process.env.NOTE_REPO_DIR || process.env.SJNOTE_DIR || '';
}

function shouldUseTui() {
  if (!process.stdin.isTTY || !process.stdout.isTTY) return false;
  if (userArgs.length === 0) return true;
  if (userArgs.every((a) => a === '-i' || a === '--interactive')) return true;
  return false;
}

async function runTui() {
  const clack = await import('@clack/prompts');
  const { intro, outro, select, multiselect, text, confirm, note, cancel, isCancel } = clack;

  const abortIfCancelled = (val) => {
    if (isCancel(val)) {
      cancel('已取消。');
      process.exit(0);
    }
    return val;
  };

  console.log('');
  intro(' git-note-skill ');

  const action = abortIfCancelled(
    await select({
      message: '请选择操作',
      options: [
        { value: 'install', label: '安装 (install)', hint: '安装 skill 并关联智能体' },
        { value: 'update', label: '更新 (update)', hint: '更新版本，保留现有配置' },
        { value: 'status', label: '查看状态 (status)', hint: '查看安装路径、软链与笔记库' },
        { value: 'uninstall', label: '卸载 (uninstall)', hint: '支持按智能体多选移除或全部卸载' },
      ],
    })
  );

  const scope = abortIfCancelled(
    await select({
      message: '请选择安装范围',
      options: [
        { value: 'global', label: '全局 (global)', hint: '~/.agents/skills/git-note' },
        { value: 'project', label: '项目级 (project)', hint: '<dir>/.agents/skills/git-note' },
      ],
    })
  );

  let projectDir = '.';
  if (scope === 'project') {
    projectDir = abortIfCancelled(
      await text({
        message: '请输入项目目录',
        initialValue: '.',
        validate(value) {
          const resolved = expandTilde((value || '.').trim());
          if (!isDir(resolved)) return `目录不存在: ${resolved}`;
        },
      })
    );
    projectDir = expandTilde((projectDir || '.').trim());
  }

  const baseDir = scope === 'global' ? os.homedir() : path.resolve(projectDir);
  const xdg = process.env.XDG_CONFIG_HOME || path.join(os.homedir(), '.config');
  const configFile = scope === 'global'
    ? path.join(xdg, 'git-note', 'config')
    : path.join(baseDir, '.git-note.env');
  const targetDir = path.join(baseDir, '.agents', 'skills', 'git-note');

  const cliArgs = ['-y', `--${action}`];
  if (scope === 'global') {
    cliArgs.push('--global');
  } else {
    cliArgs.push('--project', baseDir);
  }
  if (action === 'install') {
    cliArgs.push('--from-local', pkgRoot);
  }

  let summaryAgents = '';
  let summaryNote = '';

  if (action === 'install' || action === 'update') {
    const detected = [];
    const options = AGENTS.map((a) => {
      const detectPath = agentDetectDir(a.id, scope, baseDir);
      const exists = isDir(detectPath);
      if (exists) detected.push(a.id);
      return {
        value: a.id,
        label: a.label,
        hint: exists ? '已检测到' : undefined,
      };
    });

    const selectedAgents = abortIfCancelled(
      await multiselect({
        message: `选择要关联软链的智能体（${targetDir} 将始终安装；空格勾选，回车确认）`,
        options,
        initialValues: detected,
        required: false,
      })
    );

    const agentsArg = selectedAgents.length === 0 ? 'none' : selectedAgents.join(',');
    cliArgs.push('--agents', agentsArg);
    summaryAgents = selectedAgents.length === 0 ? '仅核心目录 (无额外软链)' : selectedAgents.join(', ');

    const existingNote = readExistingNoteDir(configFile);
    let chosenNote = '';

    while (true) {
      const noteInput = abortIfCancelled(
        await text({
          message: existingNote
            ? `笔记 Git 仓库路径（直接回车沿用: ${existingNote}）`
            : '笔记 Git 仓库路径（支持 ~，直接回车暂不配置）',
          placeholder: existingNote || '/path/to/your/notes',
          defaultValue: '',
        })
      );

      const trimmed = (noteInput || '').trim();
      if (!trimmed) {
        chosenNote = '';
        break;
      }

      const expanded = expandTilde(trimmed);
      if (!isDir(expanded)) {
        const ok = abortIfCancelled(
          await confirm({
            message: `目录尚不存在 (${expanded})，仍要写入配置吗？`,
            initialValue: false,
          })
        );
        if (ok) {
          chosenNote = expanded;
          break;
        }
        continue;
      }

      const gitCheck = spawnSync('git', ['-C', expanded, 'rev-parse', '--is-inside-work-tree'], { stdio: 'ignore' });
      if (gitCheck.status !== 0) {
        const ok = abortIfCancelled(
          await confirm({
            message: `该目录还不是 Git 仓库 (${expanded})，仍要写入配置吗？`,
            initialValue: false,
          })
        );
        if (ok) {
          chosenNote = expanded;
          break;
        }
        continue;
      }

      chosenNote = expanded;
      break;
    }

    if (chosenNote) {
      cliArgs.push('--note-dir', chosenNote);
      summaryNote = chosenNote;
    } else {
      summaryNote = existingNote ? `(沿用) ${existingNote}` : '(暂不配置)';
    }
  } else if (action === 'uninstall') {
    const linked = [];
    const options = AGENTS.map((a) => {
      const lp = path.join(agentDetectDir(a.id, scope, baseDir), 'skills', 'git-note');
      const isLinked = isSymlink(lp);
      if (isLinked) linked.push(a.id);
      return {
        value: a.id,
        label: a.label,
        hint: isLinked ? '已链接' : undefined,
      };
    });

    const mode = abortIfCancelled(
      await select({
        message: '请选择卸载方式',
        options: [
          { value: 'full', label: '全部卸载', hint: `移除所有软链并删除 ${targetDir}` },
          { value: 'selective', label: '仅卸载指定智能体软链', hint: '保留核心目录与其他智能体' },
        ],
      })
    );

    if (mode === 'selective') {
      const toRemove = abortIfCancelled(
        await multiselect({
          message: '选择要移除软链的智能体（空格勾选，回车确认）',
          options,
          initialValues: linked,
          required: true,
        })
      );
      cliArgs.push('--agents', toRemove.join(','));
      summaryAgents = `仅移除: ${toRemove.join(', ')}`;
    } else {
      summaryAgents = '全部移除 (含核心目录)';
    }
  }

  const summaryLines = [
    `操作:     ${action}`,
    `范围:     ${scope} (${baseDir})`,
    `核心目录: ${targetDir}`,
  ];
  if (summaryAgents) summaryLines.push(`智能体:   ${summaryAgents}`);
  if (summaryNote) summaryLines.push(`笔记仓库: ${summaryNote}`);

  note(summaryLines.join('\n'), '执行确认');

  const confirmed = abortIfCancelled(
    await confirm({
      message: '确认执行？',
      initialValue: true,
    })
  );

  if (!confirmed) {
    cancel('已取消。');
    process.exit(0);
  }

  const res = spawnSync('bash', [installSh, ...cliArgs], { stdio: 'inherit' });
  if (res.error || res.status !== 0) {
    process.exit(res.status || 1);
  }
  outro('完成');
}

if (shouldUseTui()) {
  runTui().catch((err) => {
    console.error(err);
    process.exit(1);
  });
} else {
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
  runInstallSh(args);
}
