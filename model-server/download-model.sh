#!/bin/bash
# Downloads one model's GGUF files from Hugging Face and checks them against the pins.
# Everything is named outright in model-server/models/<key>.env: the commit (HF_REVISION), the
# file names (QUANT_FILE) and their SHA-256s (QUANT_SHA256). Nothing is searched for or guessed,
# and any difference from the pins stops the run before or after the download.
# Usage: model-server/download-model.sh <model-key>     (keys: files in model-server/models/)
# Uses curl, shasum and osascript (all ship with macOS).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
key="${1:?usage: download-model.sh <model-key>  (see model-server/models/)}"
env_file="$here/models/$key.env"
[ -f "$env_file" ] || { echo "No $env_file. Keys are the file names in $here/models/." >&2; exit 1; }
HF_REPO=""; HF_REVISION=""; QUANT=""; QUANT_FILE=""; QUANT_SHA256=""; ALIAS=""
# shellcheck source=/dev/null  # the model file is picked at run time
. "$env_file"

# Check the pins before anything is fetched: a missing or malformed pin is a repo bug, not a download problem.
bad() { echo "$1 in models/$key.env: $2" >&2; exit 1; }
hex_only() { [ -z "$(printf '%s' "$1" | tr -d '0-9a-f')" ]; }
[ -n "$HF_REPO" ] || bad HF_REPO "empty. Set it to the Hugging Face repo, owner/name."
[ -n "$HF_REVISION" ] || bad HF_REVISION "empty. Pin the full 40-character commit, not a branch."
{ [ "${#HF_REVISION}" -eq 40 ] && hex_only "$HF_REVISION"; } || \
  bad HF_REVISION "'$HF_REVISION' is not a 40-character hex commit. Pin the full commit, not a branch or a short id."
[ -n "$QUANT_FILE" ] || bad QUANT_FILE "empty. Name every file this model needs, space-separated."
[ -n "$QUANT_SHA256" ] || bad QUANT_SHA256 "empty. Give one SHA-256 per QUANT_FILE entry, in the same order."
# Both are space-separated lists, split on purpose.
# shellcheck disable=SC2206
files=($QUANT_FILE)
# shellcheck disable=SC2206
shas=($QUANT_SHA256)
[ "${#files[@]}" -eq "${#shas[@]}" ] || \
  bad QUANT_SHA256 "${#shas[@]} SHA-256s for ${#files[@]} files in QUANT_FILE. One each, in the same order."
i=0
while [ "$i" -lt "${#shas[@]}" ]; do
  { [ "${#shas[$i]}" -eq 64 ] && hex_only "${shas[$i]}"; } || \
    bad QUANT_SHA256 "'${shas[$i]}' is not a 64-character hex SHA-256."
  i=$((i + 1))
done

dest="$HOME/ai-dev-stack-models/$key"
mkdir -p "$dest"
tree="$dest/.hf-tree.json"
api="https://huggingface.co/api/models/$HF_REPO"
curl -fsSL "$api/tree/$HF_REVISION?recursive=true" -o "$tree" || {
  echo "Could not read $HF_REPO at $HF_REVISION. The repo or the pinned commit is gone, or the network is down." >&2
  rm -f "$tree"; exit 1; }

# Every pinned file must be at the pinned commit with the pinned SHA-256. Hugging Face lists the
# SHA-256 as each file's LFS oid, so a repo that moved or re-quantized a file is caught here,
# before any of it is downloaded.
i=0
while [ "$i" -lt "${#files[@]}" ]; do
  name="${files[$i]}"; want="${shas[$i]}"
  found=$(osascript -l JavaScript "$here/json-pick.js" "$tree" lookup "$name")
  if [ -z "$found" ]; then
    echo "$name is not in $HF_REPO at $HF_REVISION. The .gguf files there:" >&2
    osascript -l JavaScript "$here/json-pick.js" "$tree" paths >&2
    echo "Fix QUANT_FILE, QUANT_SHA256 and HF_REVISION in models/$key.env together." >&2
    rm -f "$tree"; exit 1
  fi
  got=${found%%$'\t'*}
  if [ "$got" != "$want" ]; then
    echo "$name at $HF_REVISION has SHA-256 $got, but models/$key.env pins $want." >&2
    echo "Nothing was downloaded. Do not edit the pin to match: find out why the file changed first." >&2
    rm -f "$tree"; exit 1
  fi
  i=$((i + 1))
done

record="$dest/SOURCE.txt"
{
  echo "model_key=$key"
  echo "hf_repo=$HF_REPO"
  echo "hf_revision=$HF_REVISION"
  echo "quant=$QUANT"
  echo "alias=$ALIAS"
  echo "downloaded=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} > "$record"

i=0
while [ "$i" -lt "${#files[@]}" ]; do
  name="${files[$i]}"; want="${shas[$i]}"
  size=$(osascript -l JavaScript "$here/json-pick.js" "$tree" lookup "$name" | cut -f2)
  echo "Downloading $name ($((size / 1000000)) MB) at $HF_REVISION"
  curl -fL --retry 3 -C - -o "$dest/$name" "https://huggingface.co/$HF_REPO/resolve/$HF_REVISION/$name"
  got=$(shasum -a 256 "$dest/$name" | awk '{print $1}')
  if [ "$got" != "$want" ]; then
    echo "SHA-256 mismatch for $name: got $got, models/$key.env pins $want. Delete the file and re-run." >&2
    rm -f "$tree"; exit 1
  fi
  echo "file=$name sha256=$want bytes=$size" >> "$record"
  i=$((i + 1))
done
rm -f "$tree"
echo
echo "Verified. Paste this back to Claude (it goes into the setup record):"
cat "$record"
