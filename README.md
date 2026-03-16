# codex-cli-skill

A thin wrapper for running [OpenAI Codex](https://github.com/openai/codex) non-interactively from [Claude Code](https://github.com/anthropics/claude-code).

Lets Claude launch Codex as a background sub-agent — for parallel code audits, reviews, patches, and cross-validation — without blocking the main conversation.

---

## What it does

- Pipes a prompt file into `codex exec` with the right sandbox flags
- Captures Codex's response to a file via `-o`
- Streams live progress to `/tmp/codex_<prompt>.txt` via `tee`
- Prepends a context-skip header so Codex doesn't waste budget reading unrelated files
- Optionally injects live API docs via [chub](https://www.npmjs.com/package/@aisuite/chub)
- Auto-detects the Codex binary and workspace root (or reads from env vars)

When launched from Claude Code via `Bash run_in_background=true`, Claude gets a task notification the moment Codex finishes.

---

## Requirements

- [Codex CLI](https://github.com/openai/codex) installed and authenticated (`codex login status`)
- macOS (tested) or Linux
- Optional: `chub` for API doc injection (`npm install -g @aisuite/chub`)

---

## Installation

```bash
# Clone or copy run_codex.sh into your project's scripts or skills directory
chmod +x run_codex.sh

# Optional: set env vars (or let the script auto-detect)
export WORKSPACE=/path/to/your/project   # defaults to git root or cwd
export CODEX_BIN=/path/to/codex          # defaults to PATH or /Applications/Codex.app/...
```

---

## Usage

```bash
# Read-only (code audit, review, analysis)
./run_codex.sh prompt.md response.md

# With network access (APIs, pip install, yfinance, etc.)
# WARNING: -c sandbox_permissions does NOT grant network — only -s danger-full-access does
./run_codex.sh prompt.md response.md "" --network

# Write files + network
./run_codex.sh prompt.md response.md "" --write-workspace --network

# Write a specific output file + network
./run_codex.sh prompt.md response.md output.py --network

# Inject live API docs to prevent hallucinated params
./run_codex.sh prompt.md response.md "" --network --chub=anthropic/claude-api,pandas/package

# Override model
./run_codex.sh prompt.md response.md "" --network --model=o3
```

### Flags

| Flag | Effect |
|------|--------|
| `--network` | Full network + disk access via `-s danger-full-access`. Required for any task using APIs, pip, or external data. |
| `--write-workspace` | Grants Codex write access to the entire workspace (via `--add-dir`). Only needed without `--network`. |
| `--with-context` | Allows Codex to read context/memory files. Default: skipped to save token budget. |
| `--model=<id>` | Override default model (e.g. `--model=o3`). |
| `--chub=<id1>,<id2>` | Fetch live API docs from Context Hub and append to prompt. |

---

## Using from Claude Code

The intended workflow is to call this from Claude Code's `Bash` tool with `run_in_background=true`:

```
# In Claude Code:
# Claude writes the prompt file, then launches Codex in the background:
bash skills/codex/run_codex.sh codex_audit_prompt.md codex_audit_response.md "" --network
# Claude gets notified when done, then reads the response file.
```

This lets Claude and Codex work in parallel — Claude can continue other tasks while Codex runs a lengthy audit.

Live progress is always readable at `/tmp/codex_<prompt_name>.txt`.

---

## Context skip header

By default, the script prepends this to every prompt:

> Do NOT read any context/memory/soul files. Do NOT run find, ls, grep -R, or any directory exploration commands. Do NOT read files that are not explicitly named in the task. Start the task immediately.

This prevents Codex from spending its entire token budget exploring the repo before starting. Pass `--with-context` to disable it.

---

## chub — API doc injection

[chub](https://www.npmjs.com/package/@aisuite/chub) fetches accurate, up-to-date API reference docs and appends them to the prompt. This prevents Codex from hallucinating parameter names or method signatures.

```bash
npm install -g @aisuite/chub

# Find the right ID
chub search anthropic
chub search pandas

# Inject into prompt
./run_codex.sh prompt.md response.md "" --network --chub=anthropic/claude-api,pandas/package
```

---

## Example: parallel audit from Claude Code

**1. Claude writes a prompt:**
```markdown
# Audit: check for division by zero and missing guards

Read `src/calculator.py` and list every place where division could fail.
```

**2. Claude launches Codex in the background:**
```bash
bash run_codex.sh audit_prompt.md audit_response.md "" --network
```

**3. Claude continues working. When Codex finishes, Claude reads `audit_response.md`.**

---

## Tips

- Write prompts as `.md` files with explicit file paths — Codex performs better with clear scope
- Add `"After each section, print: DONE: <label>"` to prompts for live progress in the tee log
- Don't give `--write-workspace` unless you want Codex modifying files
- Always `python3 -m py_compile` any files Codex patches before using them in production
- Verify Codex is authenticated: `codex login status`
