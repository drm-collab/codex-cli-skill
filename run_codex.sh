#!/bin/bash
# run_codex.sh — Launch a Codex task non-interactively with proper flags
#
# Usage: run_codex.sh <prompt_file> <response_file> [extra_writable_file_or_dir] [flags...]
#
# Flags:
#   --write-workspace   Add full workspace dir to --add-dir (needed to create new files)
#   --network           Use danger-full-access sandbox (needed for APIs, pip install, etc.)
#                       This is the ONLY way to give Codex network access — -c sandbox_permissions
#                       does NOT enable networking. Always pass --network for data-fetching tasks.
#   --with-context      Allow Codex to read OpenAI context files (default: skipped to save budget)
#   --model=<id>        Override the default model
#   --chub=<id1>,<id2>  Inject live API docs via Context Hub (requires `chub` CLI)
#
# Setup:
#   Set CODEX_BIN to your Codex binary path, or let this script auto-detect.
#   Set WORKSPACE to your project root, or it defaults to the current directory.
#
# Examples:
#   ./run_codex.sh prompt.md response.md                                  # read-only + response
#   ./run_codex.sh prompt.md response.md "" --network                     # + network access
#   ./run_codex.sh prompt.md response.md "" --write-workspace --network   # + write + network
#   ./run_codex.sh prompt.md response.md output.py --network              # + specific writable file
#   ./run_codex.sh prompt.md response.md "" --chub=anthropic/claude-api   # + inject API docs

PROMPT="$1"
RESPONSE="$2"
EXTRA="${3:-}"
WRITE_WORKSPACE=0
NETWORK=0
WITH_CONTEXT=0
MODEL=""
CHUB_APIS=""

# Scan all args for flags
for arg in "$@"; do
    [[ "$arg" == "--write-workspace" ]] && WRITE_WORKSPACE=1
    [[ "$arg" == "--network" ]]         && NETWORK=1
    [[ "$arg" == "--with-context" ]]    && WITH_CONTEXT=1
    [[ "$arg" == --model=* ]]           && MODEL="${arg#--model=}"
    [[ "$arg" == --chub=* ]]            && CHUB_APIS="${arg#--chub=}"
done

# ── Path detection ────────────────────────────────────────────────────────────

# Workspace: env var → git root → current directory
if [[ -z "$WORKSPACE" ]]; then
    WORKSPACE="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
fi

# Codex binary: env var → common install locations
if [[ -z "$CODEX_BIN" ]]; then
    if   command -v codex &>/dev/null; then
        CODEX_BIN="$(command -v codex)"
    elif [[ -f "/Applications/Codex.app/Contents/Resources/codex" ]]; then
        CODEX_BIN="/Applications/Codex.app/Contents/Resources/codex"
    else
        echo "ERROR: Codex binary not found. Install from https://github.com/openai/codex or set CODEX_BIN."
        exit 1
    fi
fi

if [[ -z "$PROMPT" || -z "$RESPONSE" ]]; then
    echo "Usage: run_codex.sh <prompt_file> <response_file> [extra_writable] [--write-workspace] [--network]"
    exit 1
fi

LOG="/tmp/codex_$(basename "${PROMPT%.md}").txt"

# ── Context skip header ───────────────────────────────────────────────────────
# Prevents Codex from spending its entire budget reading context/memory files
# before starting the actual task. Remove --with-context flag to re-enable.
CONTEXT_SKIP_HEADER=""
if [[ "$WITH_CONTEXT" -eq 0 ]]; then
    CONTEXT_SKIP_HEADER="IMPORTANT: Do NOT read any context/memory/soul files. Do NOT run find, ls, grep -R, or any directory exploration commands. Do NOT read files that are not explicitly named in the task. This prompt contains everything you need — start the task immediately.\n\n---\n\n"
fi

# ── --add-dir flags (only needed without danger-full-access) ──────────────────
ADD_DIR_FLAGS=""
if [[ "$NETWORK" -eq 0 ]]; then
    ADD_DIR_FLAGS="--add-dir ${WORKSPACE}/${RESPONSE}"
    if [[ -n "$EXTRA" && "$EXTRA" != "--write-workspace" && "$EXTRA" != "--network" ]]; then
        if [[ "$EXTRA" == /* ]]; then
            ADD_DIR_FLAGS="$ADD_DIR_FLAGS --add-dir ${EXTRA}"
        else
            ADD_DIR_FLAGS="$ADD_DIR_FLAGS --add-dir ${WORKSPACE}/${EXTRA}"
        fi
    fi
    if [[ "$WRITE_WORKSPACE" -eq 1 ]]; then
        ADD_DIR_FLAGS="$ADD_DIR_FLAGS --add-dir ${WORKSPACE}"
    fi
fi

# ── Sandbox mode ──────────────────────────────────────────────────────────────
if [[ "$NETWORK" -eq 1 ]]; then
    SANDBOX_FLAGS="-s danger-full-access"
else
    SANDBOX_FLAGS="-c 'sandbox_permissions=[\"disk-full-read-access\",\"disk-write-access\"]'"
fi

MODEL_FLAG=""
[[ -n "$MODEL" ]] && MODEL_FLAG="-m $MODEL"

# ── chub API doc injection ────────────────────────────────────────────────────
CHUB_BLOCK=""
if [[ -n "$CHUB_APIS" ]]; then
    IFS=',' read -ra APIS <<< "$CHUB_APIS"
    for api in "${APIS[@]}"; do
        api="$(echo "$api" | tr -d ' ')"
        doc="$(chub get "$api" --lang py 2>/dev/null)"
        if [[ -n "$doc" ]]; then
            CHUB_BLOCK="${CHUB_BLOCK}\n\n--- API REFERENCE: ${api} ---\n${doc}\n--- END ${api} ---"
        else
            echo "  (chub: no doc found for '$api', skipping)"
        fi
    done
    [[ -n "$CHUB_BLOCK" ]] && CHUB_BLOCK="\n\n## API Reference Docs (from chub)\n${CHUB_BLOCK}\n\n---\n"
fi

# ── Launch ────────────────────────────────────────────────────────────────────
echo "Codex starting: $PROMPT → $RESPONSE"
echo "  workspace:  $WORKSPACE"
echo "  codex bin:  $CODEX_BIN"
[[ -n "$MODEL" ]]               && echo "  model:      $MODEL"
[[ "$NETWORK" -eq 1 ]]          && echo "  sandbox:    danger-full-access (network enabled)"
[[ "$WRITE_WORKSPACE" -eq 1 ]]  && echo "  write:      full workspace"
[[ "$WITH_CONTEXT" -eq 0 ]]     && echo "  context:    skipped (saves budget)"
[[ -n "$CHUB_APIS" ]]           && echo "  chub docs:  $CHUB_APIS"
echo "  log:        $LOG"

if [[ "$NETWORK" -eq 1 ]]; then
    { printf "%b" "$CONTEXT_SKIP_HEADER"; cat "${WORKSPACE}/${PROMPT}"; printf "%b" "$CHUB_BLOCK"; } | "$CODEX_BIN" exec \
        -s danger-full-access \
        $MODEL_FLAG \
        -o "${WORKSPACE}/${RESPONSE}" \
        - 2>&1 | tee "$LOG"
else
    { printf "%b" "$CONTEXT_SKIP_HEADER"; cat "${WORKSPACE}/${PROMPT}"; printf "%b" "$CHUB_BLOCK"; } | "$CODEX_BIN" exec \
        -c 'sandbox_permissions=["disk-full-read-access","disk-write-access"]' \
        $ADD_DIR_FLAGS \
        $MODEL_FLAG \
        -o "${WORKSPACE}/${RESPONSE}" \
        - 2>&1 | tee "$LOG"
fi

echo "Codex done. Response at: ${WORKSPACE}/${RESPONSE}"
