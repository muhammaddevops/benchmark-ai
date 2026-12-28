#!/usr/bin/env bash
# Fanar 2 27B's GGUF chat template wraps its tool instructions in Jinja {% raw %}, which Ollama's template engine
# rejects ("Unknown statement: raw", HTTP 500). This writes a copy of the GGUF with the same template minus {% raw %}
# (it renders the identical prompt) that also prefills an empty <think> block unless thinking is asked for (a phone
# agent), and registers it in Ollama as fanar-2-27b-instruct:i1-q3_k_m. Needs ~14 GB free while it runs.
set -euo pipefail
SRC=hf.co/mradermacher/Fanar-2-27B-Instruct-i1-GGUF:i1-Q3_K_M
DST=fanar-2-27b-instruct:i1-q3_k_m
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
ollama pull "$SRC"
BLOB=$(ollama show --modelfile "$SRC" | awk '/^FROM /{print $2; exit}')
python3 -m venv "$WORK/venv" && "$WORK/venv/bin/pip" -q install gguf
curl -sfL https://huggingface.co/QCRI/Fanar-2-27B-Instruct/raw/main/chat_template.jinja -o "$WORK/t.jinja"
python3 -I - "$WORK/t.jinja" "$WORK/fixed.jinja" <<'PY'
import json, re, sys
t = open(sys.argv[1]).read()
m = re.search(r"\{% raw %\}(.*?)\{% endraw %\}", t, re.S)
t = t.replace(m.group(0), "{{ " + json.dumps(m.group(1)) + " }}")
t = t.replace("(no_thinking is defined and no_thinking)", "not (enable_thinking is defined and enable_thinking)")
open(sys.argv[2], "w").write(t)
PY
"$WORK/venv/bin/gguf-new-metadata" --chat-template-file "$WORK/fixed.jinja" --force "$BLOB" "$WORK/fanar2.gguf"
printf 'FROM %s\nPARAMETER stop "<end_of_turn>"\n' "$WORK/fanar2.gguf" > "$WORK/Modelfile"
(cd "$WORK" && ollama create "$DST" -f Modelfile)
ollama rm "$SRC"
echo "ready: $DST"
