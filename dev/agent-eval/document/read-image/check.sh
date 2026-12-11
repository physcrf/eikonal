#!/bin/sh
# Acceptance for the read-image task: the turn used read_image and its answer
# names the red background and the blue shape.  $1 is result.json.
set -e
result=${1:-result.json}
python3 - "$result" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
tools = data.get("tools") or []
answer = "\n".join(m.get("text") or ""
                   for m in data.get("messages", [])
                   if m.get("role") == "assistant").lower()
assert "read_image" in tools, f"read_image was not used: {tools}"
assert "red" in answer, "answer does not name red"
assert "blue" in answer, "answer does not name blue"
print("READ-IMAGE-OK: read_image used; red and blue reported")
PY
