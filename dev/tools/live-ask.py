#!/usr/bin/env python3
"""FM3 F3.6 live smoke: open ASK-PANE in the running editor, type, submit.

The editor must be started with the dev eval socket enabled (run.sh --dev) and
an isolated EIKONAL_STATE_DIR.  We drive the live frame through
`(:op :eval-frame)` (the same channel the agent tool uses) because Mutter
RemoteDesktop key injection can be inhibited by the session ("Session creation
inhibited" on 2026-12-12); the key events still go through ASK-PANE's real
key-press handler and the live frame is screenshotted via `(:op :screenshot)`.

Usage:
  python3 dev/tools/live-ask.py --socket /tmp/eikonal-live/repl.sock \
      --result /tmp/eikonal-live/result.sexp \
      --open-png /tmp/eikonal-live/open.ppm \
      --submitted-png /tmp/eikonal-live/submitted.ppm \
      --note hello
"""

import argparse
import socket
import time


def call(path, request):
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    sock.connect(path)
    sock.sendall((request + "\n").encode())
    data = b""
    sock.settimeout(30)
    while not data.endswith(b"\n"):
        chunk = sock.recv(65536)
        if not chunk:
            break
        data += chunk
    sock.close()
    return data.decode(errors="replace")


def eval_frame(path, form, package="EIKONAL.EDITOR.BASE"):
    escaped = form.replace("\\", "\\\\").replace('"', '\\"')
    req = (f'(:version 1 :op :eval-frame :form "{escaped}" '
           f':package "{package}" :timeout 10)')
    return call(path, req)


def screenshot(path, out, label):
    resp = call(path, f'(:version 1 :op :screenshot :path "{out}")')
    status = "OK" if ":STATUS :OK" in resp else "FAILED"
    print(f"{label}: {status} {resp[:160]}")
    return status == "OK"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--socket", required=True)
    parser.add_argument("--result", required=True)
    parser.add_argument("--open-png", required=True)
    parser.add_argument("--submitted-png", required=True)
    parser.add_argument("--note", default="hello")
    parser.add_argument("--settle", type=float, default=0.25)
    args = parser.parse_args()

    open_form = f'''
(defparameter *live-ask-state*
  (ask-pane
   (list (list :name :name :prompt "Name: " :type 'string :default "pane")
         (list :name :note :prompt "Note: " :type 'string))
   :callback (lambda (result cancelled invalid)
               (with-open-file (stream "{args.result}"
                                       :direction :output
                                       :if-exists :supersede
                                       :if-does-not-exist :create)
                 (prin1 (list result cancelled invalid) stream)))))
'''
    resp = eval_frame(args.socket, open_form)
    if ":STATUS :OK" not in resp:
        raise SystemExit("open failed: " + resp[:400])
    print("open: OK")
    time.sleep(args.settle)

    def key(character, name):
        form = (
            "(eikonal.editor.base::ask-pane-key-press *live-ask-state* "
            "(make-instance 'eikonal.clim:key-press-event :sheet "
            "(eikonal.editor.base::ask-pane-state-pane *live-ask-state*) "
            f":x 0 :y 0 :key-name :{name} "
            f":key-character {character} :modifier-state 0))")
        return eval_frame(args.socket, form)

    if ":STATUS :OK" not in key("#\\Tab", "tab"):
        raise SystemExit("tab failed")
    for character in args.note:
        resp = key("#\\" + character, character)
        if ":STATUS :OK" not in resp:
            raise SystemExit("type failed: " + resp[:300])
        time.sleep(0.08)
    time.sleep(args.settle)
    screenshot(args.socket, args.open_png, "typed screenshot")

    resp = key("(code-char 13)", "return")
    if ":STATUS :OK" not in resp:
        raise SystemExit("submit failed: " + resp[:300])
    time.sleep(0.5)
    screenshot(args.socket, args.submitted_png, "submitted screenshot")

    with open(args.result, "r", encoding="utf-8") as stream:
        print("result:", stream.read().strip())


if __name__ == "__main__":
    main()
