# Model server

llama.cpp `llama-server`, serving one model at a time on `127.0.0.1:8080`, with the Anthropic Messages API that Claude Code speaks. Host rule: this and Docker are the only things that run on the Mac. Everything here uses tools that ship with macOS (curl, shasum, tar, osascript).

| File | What it does |
|---|---|
| `pins.env` | llama.cpp release tag, its SHA-256 once recorded, and the server settings shared by every model. The SHA-256 is empty until the first install prints it; only installs after it are checked. When `LLAMA_TAG` changes, empty `LLAMA_SHA256` in the same commit. |
| `sampling.env` | Default sampling, the same for all three candidates. `TEMP`, `TOP_P` and `TOP_K` **checked against all three model cards on 2026-12-20** and quoted in the file itself. **`MIN_P` is not**: only Qwen4's card publishes one, and `MIN_P=0` disables a sampler llama.cpp defaults to 0.05 — the file says so, and the pre-run re-check settles it. `show-sampling.sh` re-prints what the cards say. |
| `models/<key>.env` | One per model: Hugging Face repo, the pinned commit, the exact files and their SHA-256s, the quantization, the alias the server answers to. |
| `install-llama-cpp.sh` | Downloads the pinned release to `~/ai-dev-stack-tools/llama.cpp/<tag>/`. |
| `download-model.sh <key>` | Downloads the pinned GGUF files to `~/ai-dev-stack-models/<key>/`, refuses any difference from the pins, writes `SOURCE.txt`. |
| `serve.sh <key>` | Starts the server with the pilot's flags; logs to `~/ai-dev-stack-runs/llama-server/`. |
| `show-sampling.sh` | Prints the sampling lines from each model's original card. |
| `json-pick.js` | Reads Hugging Face's JSON answers (osascript). |

## Models

| Key | Repo | Quant | Why |
|---|---|---|---|
| `qwen4-35b-a3b` | `ggml-org/Qwen4-35B-A3B-GGUF` | Q4_K_M | Co-candidate (owner, 2026-12-20), replacing Qwen3.6-35B-A3B. Qwen publishes no GGUF (`Qwen/Qwen4-35B-A3B-GGUF` is not public); its release blog points at this repo ("You can find them in this GGUF repository", [blog/qwen4](https://huggingface.co/blog/qwen4), 2026-12-04). Three shards, 32.90 GB on disk, of which a 10.73 GiB per-layer embedding table is read on demand (see **Memory**). The repo's mmproj (vision) and MTP sidecar files are not pinned, so they are not downloaded. |
| `kat-coder-v2.5-dev` | `bartowski/Kwaipilot_KAT-Coder-V2.5-Dev-GGUF` | Q4_K_M | Co-candidate (plan), 21.39 GB. **Naming:** Kwaipilot's open weights are `KAT-Coder-V2.5-Dev`; "KAT-Coder-Pro V2.5" is their hosted model (web search, 2026-11-16: model pages on Hugging Face, OpenRouter, Vercel). Kwaipilot publishes no GGUF; of the 73 repos Hugging Face lists as quantizations of its weights, bartowski's is the only one from a maker used elsewhere here (checked 2026-12-20). *Inferred: the plan's "KAT-Coder-V2.5" means the -Dev weights.* |
| `flint-1.1` | `ggml-org/Flint-v1.1-GGUF` | Q4_K_M | Co-candidate (owner, 2026-12-20), added for Stage 1. 23.39 GB. Recursive publishes no GGUF and its card links only a generic quantization search; this repo's card names `RecursiveSI/flint-v1.1` as its source model. |

One quant type for all three, plain Q4_K_M, but not one quantizer: bartowski has no Flint build and ggml-org no KAT build, so the 2026-11-29 "same maker" ruling cannot hold across three models (owner, 2026-12-20). The quantizer is a recorded variable per model, in each `SOURCE.txt`. Fallbacks per the plan: Q5/Q6 of the stronger one, then Qwen3-Coder-30B-A3B; each would get its own `models/` file.

Each `models/<key>.env` pins the Hugging Face commit (`HF_REVISION`, the full 40 characters), every file the model needs (`QUANT_FILE`) and each file's SHA-256 (`QUANT_SHA256`), in the same order (owner, 2026-12-20, Q2 A). `download-model.sh` fetches exactly those files and refuses any difference, at the listing before it downloads anything and again against the bytes on disk. It searches for nothing.

## Flags (llama.cpp `tools/server/README.md` at tag b13526)

- `-c 131072`: 128K, above the plan's 100K floor. All three are trained well past it (KAT and Flint to 262,144, Qwen4 to 1,048,576).
- `-np 1`: one slot, so the whole window serves the one session.
- `--cache-ram 8192`: prompt cache in RAM, so Claude Code's small background requests do not cost the main conversation's cached prefix. It was 16384; 8192, llama.cpp's own default, leaves room for Qwen4 (owner, 2026-12-20). If the step-9 cache check shows reprefills, raising it is one line in `pins.env` and a quick re-run.
- `--port 8080`: stated, because the server's default is now 9931.
- `--jinja`: the model's own chat template (on by default; stated so the record shows it).
- `--metrics --log-timestamps --log-file`: evidence.
- Not set, on purpose: KV-cache quantization (default f16; one less variable, and 64 GB has room), speculative decoding / MTP (a speed change; later, with its own suite run), `--api-key` (loopback only).

## Memory

Resident weights: about 21.4 GB (Qwen4), 21.4 GB (KAT), 23.4 GB (Flint), plus the KV cache and the prompt cache. All three stay inside the plan's "model and cache ≤ about 32 GB" on the 64 GB M1 Max.

Qwen4 is 32.90 GB on disk but not in memory. Its `per_layer_token_embd.weight` is 10.73 GiB (IQ4_NL, read from the file's own header), and llama.cpp reads such a table's rows from disk on demand instead of keeping it resident:

- `qwen4exp` marks that tensor `TENSOR_READ_LAZY` — `src/models/qwen4exp.cpp:235` at b13526.
- The default lazy mode is `LLAMA_LAZY_MODE_AUTO` (`common/common.h:524`, `src/llama-model.cpp:3290`), which the header defines as "lazy only for marked tensors larger than 4 GiB (requires mmap)" (`include/llama.h:223`), implemented at `src/llama-model-loader.cpp:1194-1197`.
- `serve.sh` passes neither `--mlock` nor `--no-mmap`, so mmap is on and the condition holds. No flag is needed, and `-lzm off` would undo it.

The rest is calculated, not measured: about 2.7 GB of KV for Qwen4 at `-c 131072` (10 full-attention layers of 40, `head_count_kv` 2 × key/value length 256, from the GGUF's `attention.recurrent_layers`), plus its sparse-attention indexer cache, 30 SSM states and the compute buffers. The server log prints the real figures at start-up; they go in the setup record.

## Checks after starting

```
curl -s http://127.0.0.1:8080/health
curl -s http://127.0.0.1:8080/v1/models | head -c 400; echo
curl -s http://127.0.0.1:8080/v1/messages -H 'content-type: application/json' \
  -d '{"model":"x","max_tokens":32,"messages":[{"role":"user","content":"Reply with the word OK."}]}'; echo
```

**Prompt-cache check:** the server answers Anthropic requests with `cache_read_input_tokens` (`tools/server/server-task.cpp`), and Claude Code writes that into each transcript. `suite/check-run.sh` prints it per turn: on turn 2 of a session, cache_read should be most of the prompt. The server log's `prompt eval time = … / N tokens` lines show the same thing from the other side (N small on a cache hit).
