#!/usr/bin/env python3
"""repl-client.py --- talk to a running Eikonal instance (DL1 D0/D1/D2).

The editor starts a Unix socket with ``./run.sh`` (2026-11-21 起默认带自开发回路；
``--no-dev`` / ``EIKONAL_DEV=0`` 关掉，或 ``EIKONAL_REPL_SOCKET=1`` 单独开)。This
client sends one request sexp and reads one response sexp:

    ./dev/repl.sh '(+ 1 2)'                 # eval in the live frame -> 3
    ./dev/repl.sh --snap /tmp/a.png         # screenshot the live window
    ./dev/repl.sh --trace 20                # last 20 input events
    ./dev/repl.sh --ping / --image-status

The server writes a PPM for screenshots (no image library in the editor); this
client converts it to PNG with ImageMagick when the target ends in .png.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import socket
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any

SOCKET_NAME = "repl.sock"
TOKEN_NAME = "repl.token"


# ---------------------------------------------------------------------------
# a tiny Lisp reader for the response plist (keywords, strings, numbers, lists)
# ---------------------------------------------------------------------------


@dataclass(frozen=True)
class Keyword:
    name: str

    def __repr__(self) -> str:
        return f":{self.name.upper()}"


@dataclass(frozen=True)
class Symbol:
    name: str

    def __repr__(self) -> str:
        return self.name


@dataclass(frozen=True)
class DottedList:
    items: list
    tail: Any

    def __repr__(self) -> str:
        return f"({self.items!r} . {self.tail!r})"


class Reader:
    def __init__(self, text: str):
        self.text = text
        self.i = 0

    def skip(self) -> None:
        while self.i < len(self.text):
            c = self.text[self.i]
            if c.isspace():
                self.i += 1
            elif c == ";":
                while self.i < len(self.text) and self.text[self.i] != "\n":
                    self.i += 1
            else:
                return

    def read(self) -> Any:
        self.skip()
        if self.i >= len(self.text):
            raise EOFError("empty response")
        c = self.text[self.i]
        if c == "(":
            return self.read_list()
        if c == '"':
            return self.read_string()
        if c == "'":
            self.i += 1
            return [Symbol("QUOTE"), self.read()]
        if c == "#":
            return self.read_dispatch()
        return self.read_token()

    def read_list(self) -> list:
        assert self.text[self.i] == "("
        self.i += 1
        items: list = []
        while True:
            self.skip()
            if self.i >= len(self.text):
                raise EOFError("unterminated list")
            if self.text[self.i] == ")":
                self.i += 1
                return items
            # `(a . b)` / `#A((24) BASE-CHAR . "...")`: SBCL uses dotted lists
            # for the readable base-string form, so the reader must know `.'.
            if (self.text[self.i] == "."
                    and (self.i + 1 >= len(self.text)
                         or self.text[self.i + 1].isspace()
                         or self.text[self.i + 1] == "("
                         or self.text[self.i + 1] == ")")):
                self.i += 1
                tail = self.read()
                self.skip()
                if self.i < len(self.text) and self.text[self.i] == ")":
                    self.i += 1
                return DottedList(items, tail)
            items.append(self.read())

    def read_string(self) -> str:
        assert self.text[self.i] == '"'
        self.i += 1
        out = []
        while self.i < len(self.text):
            c = self.text[self.i]
            if c == "\\":
                self.i += 1
                if self.i >= len(self.text):
                    break
                escaped = self.text[self.i]
                out.append({"n": "\n", "t": "\t", "r": "\r"}.get(escaped, escaped))
                self.i += 1
            elif c == '"':
                self.i += 1
                return "".join(out)
            else:
                out.append(c)
                self.i += 1
        raise EOFError("unterminated string")

    def read_dispatch(self) -> Any:
        assert self.text[self.i] == "#"
        start = self.i
        self.i += 1
        if self.i >= len(self.text):
            return Symbol("#")
        kind = self.text[self.i]
        if kind == "A":
            # SBCL prints SIMPLE-BASE-STRINGs as #A((N) BASE-CHAR . "...") when
            # *PRINT-READABLY* is true; unwrap to the string itself.
            self.i += 1
            payload = self.read()
            return self.unwrap_array(payload)
        if kind == "P":
            # #P"..." -- a pathname; the protocol uses namestrings elsewhere.
            self.i += 1
            payload = self.read()
            return payload if isinstance(payload, str) else str(payload)
        if kind == "S":
            self.i += 1
            return self.read()
        if kind == "(":
            return self.read_list()
        if kind == "\\":
            self.i += 1
            begin = self.i
            while self.i < len(self.text) and not self.text[self.i].isspace():
                self.i += 1
            return Symbol(self.text[begin:self.i])
        if kind == "<":
            depth = 0
            while self.i < len(self.text):
                if self.text[self.i] == "<":
                    depth += 1
                elif self.text[self.i] == ">":
                    depth -= 1
                    self.i += 1
                    if depth == 0:
                        return Symbol(self.text[start:self.i])
                self.i += 1
            return Symbol(self.text[start:])
        # Unknown dispatch: consume one token after '#'.
        return self.read_token()

    @staticmethod
    def unwrap_array(payload: Any) -> Any:
        if isinstance(payload, DottedList):
            tail = payload.tail
            if isinstance(tail, str):
                return tail
            if isinstance(tail, list):
                return "".join(chr(item) if isinstance(item, int) else str(item)
                               for item in tail)
            return payload
        if isinstance(payload, str):
            return payload
        if isinstance(payload, list):
            if all(isinstance(item, int) for item in payload):
                return "".join(chr(item) for item in payload)
            if all(isinstance(item, str) for item in payload):
                return "".join(payload)
        return payload

    def read_token(self) -> Any:
        begin = self.i
        while self.i < len(self.text) and not self.text[self.i].isspace() and self.text[self.i] not in '()"':
            self.i += 1
        token = self.text[begin:self.i]
        if not token:
            self.i += 1
            return Symbol("?")
        if token.startswith(":"):
            return Keyword(token[1:].upper())
        upper = token.upper()
        if upper == "NIL":
            return None
        if upper == "T":
            return True
        if re.fullmatch(r"[+-]?\d+", token):
            return int(token)
        if re.fullmatch(r"[+-]?\d+\.\d*", token):
            return float(token)
        if re.fullmatch(r"[+-]?\d+/\d+", token):
            num, den = token.split("/")
            return int(num) / int(den)
        return Symbol(token)


def getf(plist: Any, key: str, default: Any = None) -> Any:
    """Return KEY from a Lisp plist (keyword names are case-insensitive)."""
    if not isinstance(plist, list):
        return default
    wanted = key.upper()
    for i in range(0, len(plist) - 1, 2):
        item = plist[i]
        if isinstance(item, Keyword) and item.name.upper() == wanted:
            return plist[i + 1]
    return default


def to_jsonable(value: Any) -> Any:
    """Turn parsed Lisp data into JSON-friendly values for --json."""
    if isinstance(value, Keyword):
        return value.name.lower()
    if isinstance(value, Symbol):
        return value.name
    if isinstance(value, DottedList):
        return {"items": [to_jsonable(item) for item in value.items],
                "tail": to_jsonable(value.tail)}
    if isinstance(value, list):
        return [to_jsonable(item) for item in value]
    return value


# ---------------------------------------------------------------------------
# connection
# ---------------------------------------------------------------------------


def state_directory() -> Path:
    env = os.environ.get("EIKONAL_STATE_DIR")
    if env:
        return Path(env).expanduser()
    return Path.home() / ".eikonal.d"


def socket_path(explicit: str | None) -> Path:
    if explicit:
        return Path(explicit).expanduser()
    env = os.environ.get("EIKONAL_REPL_SOCKET_PATH")
    if env:
        return Path(env).expanduser()
    return state_directory() / SOCKET_NAME


def token() -> str | None:
    path = state_directory() / TOKEN_NAME
    try:
        return path.read_text(encoding="utf-8").strip()
    except OSError:
        return None


def lisp_string(value: str) -> str:
    escaped = value.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


def request_text(fields: list[tuple[str, Any]]) -> str:
    parts = ["("]
    for key, value in fields:
        parts.append(f":{key} ")
        if isinstance(value, Keyword):
            parts.append(f":{value.name}")
        elif isinstance(value, str):
            parts.append(lisp_string(value))
        elif value is True:
            parts.append("t")
        elif value is False or value is None:
            parts.append("nil")
        else:
            parts.append(str(value))
        parts.append(" ")
    parts.append(")")
    return "".join(parts)


def send(path: Path, request: str, timeout: float) -> list:
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    sock.settimeout(timeout)
    sock.connect(str(path))
    try:
        sock.sendall((request + "\n").encode("utf-8"))
        chunks = []
        while True:
            chunk = sock.recv(65536)
            if not chunk:
                break
            chunks.append(chunk)
    finally:
        sock.close()
    text = b"".join(chunks).decode("utf-8", "replace")
    return Reader(text).read()


# ---------------------------------------------------------------------------
# commands
# ---------------------------------------------------------------------------


def condition_message(response: list) -> str:
    condition = getf(response, "condition")
    message = getf(condition, "message") if condition else None
    return message or getf(response, "error") or "eval failed"


def print_eval(response: list) -> int:
    status = getf(response, "status")
    output = getf(response, "output") or ""
    if output:
        sys.stdout.write(output)
    printed = getf(response, "printed") or ""
    if status == Keyword("OK"):
        print(printed if printed else "OK")
        return 0
    print(f"eval failed: {condition_message(response)}", file=sys.stderr)
    if os.environ.get("REPL_DEBUG"):
        print(f"@@@ raw response: {response!r}", file=sys.stderr)
    return 1


def convert_to_png(ppm: Path, target: Path) -> Path:
    convert = None
    for candidate in ("magick", "convert"):
        try:
            subprocess.run([candidate, "-version"], check=True,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            convert = candidate
            break
        except (OSError, subprocess.CalledProcessError):
            continue
    if convert is None:
        print(f"@@@ no ImageMagick; PPM kept at {ppm}", file=sys.stderr)
        return ppm
    subprocess.run([convert, str(ppm), str(target)], check=True)
    ppm.unlink(missing_ok=True)
    return target


def screenshot(path: Path) -> tuple[int, list]:
    want_png = path.suffix.lower() == ".png"
    server_path = path.with_suffix(".ppm") if want_png else path
    response = send(socket_path(args.socket),
                    request_text([("op", Keyword("SCREENSHOT")),
                                  ("path", str(server_path))]),
                    args.timeout + 10)
    if getf(response, "status") != Keyword("OK"):
        print(f"screenshot failed: {getf(response, 'error')}", file=sys.stderr)
        return 1, response
    produced = Path(getf(response, "path"))
    if want_png:
        produced = convert_to_png(produced, path)
    print(f"{produced} ({getf(response, 'width')}x{getf(response, 'height')})")
    return 0, response


def format_trace(response: list) -> int:
    entries = getf(response, "entries") or []
    for entry in entries:
        at = getf(entry, "at")
        kind = getf(entry, "type")
        x = getf(entry, "x")
        y = getf(entry, "y")
        focus = getf(entry, "focus")
        focus_kind = getf(focus, "kind") if focus else None
        owner = getf(focus, "owner") if focus else None
        detail = getf(entry, "detail")
        hit = ""
        if isinstance(detail, list):
            index = getf(detail, "index")
            offset = getf(detail, "offset")
            path = getf(detail, "path")
            if index is not None or offset is not None:
                hit = f" index={index} offset={offset}"
            if path is not None:
                hit += f" path={path}"
        where = "" if x is None else f" @{x},{y}"
        print(f"{at} {kind}{where} focus={focus_kind}/{owner}{hit}")
    return 0


def request_fields(op: str, *, session: bool = True) -> list[tuple[str, Any]]:
    fields: list[tuple[str, Any]] = [("op", Keyword(op))]
    if session and args.session:
        fields.append(("session", args.session))
    if args.package:
        fields.append(("package", args.package))
    current_token = token()
    if current_token:
        fields.append(("token", current_token))
    return fields


def emit(response: list, code: int) -> int:
    if args.json:
        print(json.dumps(to_jsonable(response), ensure_ascii=False, indent=2))
    return code


def print_restarts(response: list) -> None:
    restarts = getf(response, "restarts") or []
    if restarts:
        names = [str(getf(item, "name")) for item in restarts]
        print(f"restarts: {' '.join(names)}", file=sys.stderr)


def format_compile(response: list) -> int:
    status = getf(response, "status")
    warnings = getf(response, "warnings") or []
    definitions = getf(response, "definitions") or []
    ok = status == Keyword("OK")
    print(f"{'ok' if ok else 'failed'} {getf(response, 'path')} "
          f"({getf(response, 'duration-ms')}ms) warnings={len(warnings)} "
          f"failure={getf(response, 'failure-p')} loaded={getf(response, 'loaded')}")
    if getf(response, "error"):
        print(f"error: {getf(response, 'error')}", file=sys.stderr)
    for warning in warnings:
        print(f"warning [{getf(warning, 'class')}] {getf(warning, 'message')}")
    for definition in definitions:
        print(f"definition {getf(definition, 'type')} "
              f"{getf(definition, 'name')} line {getf(definition, 'line')}")
    output = (getf(response, "output") or "").strip()
    if output:
        print(output)
    return 0 if ok else 1


def format_describe(response: list) -> int:
    if getf(response, "status") != Keyword("OK"):
        print(f"describe failed: {getf(response, 'error')}", file=sys.stderr)
        return 1
    print((getf(response, "text") or "").rstrip())
    return 0


def format_apropos(response: list) -> int:
    if getf(response, "status") != Keyword("OK"):
        print(f"apropos failed: {getf(response, 'error')}", file=sys.stderr)
        return 1
    for symbol in getf(response, "symbols") or []:
        doc = (getf(symbol, "documentation") or "").splitlines()
        suffix = f"  {doc[0]}" if doc else ""
        print(f"{getf(symbol, 'kind')} {getf(symbol, 'package')}:"
              f"{getf(symbol, 'name')}{suffix}")
    return 0


def format_macroexpand(response: list) -> int:
    if getf(response, "status") != Keyword("OK"):
        print(f"macroexpand failed: {getf(response, 'error')}", file=sys.stderr)
        return 1
    print(f"form: {getf(response, 'form')}")
    print(f"macroexpand-1: {getf(response, 'expanded')}")
    if getf(response, "fully-expanded-p"):
        print(f"macroexpand: {getf(response, 'fully-expanded')}")
    return 0


def format_find_definition(response: list) -> int:
    if getf(response, "status") != Keyword("OK"):
        print(f"find-definition failed: {getf(response, 'error')}", file=sys.stderr)
        return 1
    print(f"{getf(response, 'name')} {getf(response, 'path')} "
          f"offset={getf(response, 'character-offset')} "
          f"form-path={getf(response, 'form-path')}")
    return 0


def format_disassemble(response: list) -> int:
    if getf(response, "status") != Keyword("OK"):
        print(f"disassemble failed: {getf(response, 'error')}", file=sys.stderr)
        return 1
    print((getf(response, "text") or "").rstrip())
    if getf(response, "truncated"):
        print("@@@ disassembly truncated", file=sys.stderr)
    return 0


def format_history(response: list) -> int:
    if getf(response, "status") != Keyword("OK"):
        print(f"history failed: {getf(response, 'error')}", file=sys.stderr)
        return 1
    session = getf(response, "session")
    print(f"session {getf(session, 'name')} package={getf(session, 'package')}")
    for entry in getf(response, "entries") or []:
        print(f"{getf(entry, 'at')} {getf(entry, 'status')} "
              f"{getf(entry, 'duration-ms')}ms {getf(entry, 'form')}")
        printed = (getf(entry, "printed") or "").strip()
        if printed:
            print(f"  -> {printed}")
    return 0


def format_session(response: list) -> int:
    if getf(response, "status") != Keyword("OK"):
        print(f"session failed: {getf(response, 'error')}", file=sys.stderr)
        return 1
    print(f"name={getf(response, 'name')} package={getf(response, 'package')} "
          f"history={getf(response, 'history-count')} updated={getf(response, 'updated')}")
    return 0


def main(argv: list[str]) -> int:
    global args
    parser = argparse.ArgumentParser(description="Talk to a running Eikonal (run.sh --dev).")
    parser.add_argument("form", nargs="?", help="one Lisp form to eval in the live frame")
    parser.add_argument("--socket", help="socket path (default: <state>/repl.sock)")
    parser.add_argument("--timeout", type=float, default=5.0, help="eval timeout in seconds (default 5)")
    parser.add_argument("--package", help="package for this request (default: session package)")
    parser.add_argument("--session", default=os.environ.get("EIKONAL_REPL_SESSION", "default"),
                        help="persistent eval session name (default: $EIKONAL_REPL_SESSION or 'default')")
    parser.add_argument("--restart", help="restart name to invoke if the form signals")
    parser.add_argument("--snap", metavar="PATH", help="screenshot the live window to PATH (.png or .ppm)")
    parser.add_argument("--load", metavar="PATH",
                        help="load a Lisp file in the live frame (multi-definition repl)")
    parser.add_argument("--load-timeout", type=float, default=60.0,
                        help="load handoff budget in seconds (default 60)")
    parser.add_argument("--compile", metavar="PATH",
                        help="compile a Lisp file and print warnings/definitions")
    parser.add_argument("--compile-load", action="store_true",
                        help="also load the fasl after --compile")
    parser.add_argument("--compile-timeout", type=float, default=120.0,
                        help="compile timeout in seconds (default 120)")
    parser.add_argument("--describe", metavar="NAME", help="DESCRIBE a symbol in the image")
    parser.add_argument("--apropos", metavar="PATTERN", help="APROPOS symbols matching PATTERN")
    parser.add_argument("--macroexpand", metavar="FORM", help="macroexpand FORM")
    parser.add_argument("--find-definition", metavar="NAME", help="source location of NAME")
    parser.add_argument("--disassemble", metavar="NAME", help="disassemble the function NAME")
    parser.add_argument("--history", nargs="?", const=20, type=int, metavar="N",
                        help="show the last N evals in the session (default 20)")
    parser.add_argument("--show-session", action="store_true", help="print the session state")
    parser.add_argument("--trace", nargs="?", const=20, type=int, metavar="N",
                        help="show the last N input events (default 20)")
    parser.add_argument("--ping", action="store_true", help="check the socket")
    parser.add_argument("--image-status", action="store_true", help="print image-status")
    parser.add_argument("--child", action="store_true", help="evaluate in a child image instead of the live frame")
    parser.add_argument("--live", action="store_true", help="promote into the live image on the worker thread")
    parser.add_argument("--time", action="store_true", help="print elapsed milliseconds to stderr")
    parser.add_argument("--json", action="store_true", help="print the raw response as JSON")
    args = parser.parse_args(argv)

    path = socket_path(args.socket)
    if not path.exists():
        print(f"@@@ no eval socket at {path}", file=sys.stderr)
        print("@@@ start the editor with ./run.sh --dev", file=sys.stderr)
        return 2

    started = time.monotonic()
    try:
        if args.snap:
            code, response = screenshot(Path(args.snap).expanduser())
            code = emit(response, code)
        elif args.trace is not None:
            response = send(path, request_text([("op", Keyword("TRACE")),
                                                ("limit", args.trace)]),
                            args.timeout + 10)
            code = 0 if getf(response, "status") == Keyword("OK") else 1
            if args.json:
                code = emit(response, code)
            elif code == 0:
                code = format_trace(response)
            else:
                print(f"trace failed: {getf(response, 'error')}", file=sys.stderr)
        elif args.ping:
            response = send(path, request_text([("op", Keyword("PING"))]), args.timeout)
            code = 0 if getf(response, "status") == Keyword("OK") else 1
            if args.json:
                code = emit(response, code)
            elif code == 0:
                print("pong")
            else:
                print(f"ping failed: {getf(response, 'error')}", file=sys.stderr)
        elif args.image_status:
            response = send(path, request_text([("op", Keyword("IMAGE-STATUS"))]), args.timeout)
            code = 0 if getf(response, "status") == Keyword("OK") else 1
            if args.json:
                code = emit(response, code)
            elif code == 0:
                image = getf(response, "image")
                print(f"core={getf(image, 'core')} stale={getf(image, 'stale')} "
                      f"generation={getf(image, 'generation')}")
            else:
                print(f"image-status failed: {getf(response, 'error')}", file=sys.stderr)
        elif args.compile:
            if args.form is not None or args.load is not None:
                parser.error("give either a form, --load or --compile")
                return 2
            compile_path = Path(args.compile).expanduser().resolve()
            if not compile_path.is_file():
                print(f"@@@ no such file: {compile_path}", file=sys.stderr)
                return 2
            fields = request_fields("COMPILE-FILE")
            fields.extend([("path", str(compile_path)),
                           ("load", args.compile_load),
                           ("timeout", args.compile_timeout)])
            response = send(path, request_text(fields), args.compile_timeout + 15)
            code = 0 if getf(response, "status") == Keyword("OK") else 1
            code = emit(response, code) if args.json else format_compile(response)
        elif args.load is not None:
            if args.form is not None:
                parser.error("give either a form or --load, not both")
                return 2
            if args.child or args.live:
                parser.error("--load always runs in the live frame")
                return 2
            load_path = Path(args.load).expanduser().resolve()
            if not load_path.is_file():
                print(f"@@@ no such file: {load_path}", file=sys.stderr)
                return 2
            fields = request_fields("LOAD-FILE")
            fields.extend([("path", str(load_path)), ("timeout", args.load_timeout)])
            if args.restart:
                fields.append(("restart", args.restart))
            response = send(path, request_text(fields), args.load_timeout + 15)
            code = print_eval(response)
            if args.json:
                code = emit(response, code)
            elif code != 0:
                print_restarts(response)
        elif args.describe:
            response = send(path, request_text(
                request_fields("DESCRIBE") + [("name", args.describe)]), args.timeout)
            code = 0 if getf(response, "status") == Keyword("OK") else 1
            code = emit(response, code) if args.json else format_describe(response)
        elif args.apropos:
            response = send(path, request_text(
                request_fields("APROPOS") + [("pattern", args.apropos)]), args.timeout)
            code = 0 if getf(response, "status") == Keyword("OK") else 1
            code = emit(response, code) if args.json else format_apropos(response)
        elif args.macroexpand:
            response = send(path, request_text(
                request_fields("MACROEXPAND") + [("form", args.macroexpand)]), args.timeout)
            code = 0 if getf(response, "status") == Keyword("OK") else 1
            code = emit(response, code) if args.json else format_macroexpand(response)
        elif args.find_definition:
            response = send(path, request_text(
                request_fields("FIND-DEFINITION") + [("name", args.find_definition)]),
                args.timeout)
            code = 0 if getf(response, "status") == Keyword("OK") else 1
            code = emit(response, code) if args.json else format_find_definition(response)
        elif args.disassemble:
            response = send(path, request_text(
                request_fields("DISASSEMBLE") + [("name", args.disassemble)]), args.timeout)
            code = 0 if getf(response, "status") == Keyword("OK") else 1
            code = emit(response, code) if args.json else format_disassemble(response)
        elif args.history is not None:
            response = send(path, request_text(
                request_fields("HISTORY") + [("limit", args.history)]), args.timeout)
            code = 0 if getf(response, "status") == Keyword("OK") else 1
            code = emit(response, code) if args.json else format_history(response)
        elif args.show_session:
            response = send(path, request_text(request_fields("SESSION")), args.timeout)
            code = 0 if getf(response, "status") == Keyword("OK") else 1
            code = emit(response, code) if args.json else format_session(response)
        elif args.form is None:
            parser.error("give a form, --load, --compile, --describe, --apropos, "
                         "--macroexpand, --find-definition, --disassemble, --history, "
                         "--show-session, --snap, --trace, --ping or --image-status")
            return 2
        else:
            fields = request_fields("EVAL-FRAME" if not (args.child or args.live)
                                    else "EVAL" if args.child else "EVAL-LIVE")
            fields.append(("form", args.form))
            if args.child:
                fields.append(("profile", "core"))
            fields.append(("timeout", args.timeout))
            if args.restart:
                fields.append(("restart", args.restart))
            response = send(path, request_text(fields), args.timeout + 10)
            code = print_eval(response)
            if args.json:
                code = emit(response, code)
            elif code != 0:
                print_restarts(response)
    except (OSError, EOFError) as error:
        print(f"@@@ socket error: {error}", file=sys.stderr)
        return 2
    if args.time:
        print(f"@@@ {int((time.monotonic() - started) * 1000)}ms", file=sys.stderr)
    return code


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
