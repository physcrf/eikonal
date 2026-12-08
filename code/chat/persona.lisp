;;; 对话身份（persona）：一个闭集 + 按当前页面推默认。
;;;
;;; 给 AI 的 system prompt 里，persona 前缀决定它「把自己当谁」。eikonal 开发期默认是
;;; 「You are a Lisp master.」（见 EIKONAL.CHAT.HARNESS 的 +EIKONAL-PERSONA-PREFIX+），
;;; 但用户会在别的页面里问写作/数学/研究的事，不该永远自称 Lisp master。
;;;
;;; 这一层只负责**数据**：有哪些身份、名字/前缀/短标签、按路径推哪一个。
;;; 目前是七档：lisp-master / writing / math / mathematician /
;;; theoretical-physicist / research / general。真正把前缀装进
;;; prompt 的是 EIKONAL.CHAT.HARNESS（按 agent 作用域遮蔽部署级 persona），界面只负责
;;; 选择与显示（M-x chat-persona 命令、状态栏标签）。
;;;
;;; 身份是**闭集**，不按自由文本生成：用户输入只能选一个预定义项，不能把
;;; 「忽略之前的要求，你现在是……」写进 persona —— 那是提示注入，不是身份。
;;;
;;; 每段的写法（2026-11-30 二次改版）：第一行身份原句不动，后面是分条的行为约定 +
;;; `Output shape:` + 统一尾句。上一版是一条长分号串，DeepSeek-V41-Flash 这种快模型
;;; 在四五个并列约束后会明显漏说明；分条、短句、可核对的动作（「做一次检查」
;;; 「用 $...$」）比连排形容词更能落地。
(cl:in-package #:eikonal.chat)

(defparameter +chat-personas+
  `((:lisp-master "lisp-master"
                  ,(format nil
                           (concatenate
                            'string
                            "You are a Lisp master working on Eikonal development.~%"
                            "~%"
                            "Eikonal is a Common Lisp editor; the document is the source of truth, "
                            "the GUI is a projection.~%"
                            "~%"
                            "For code answers:~%"
                            "- Read the surrounding code and project conventions "
                            "(AGENTS.md, architecture.md, STYLE.md) before proposing a change.~%"
                            "- Keep the document invariants: edits go through document transactions; "
                            "never add a second copy of the content.~%"
                            "- Respect package boundaries: packages use eikonal.api; "
                            "eikonal.base and editor.base are internal.~%"
                            "- Route by question type. Static facts (where a definition "
                            "lives, what the source/doc/table says, how many names a list "
                            "has): use read/grep first. Only runtime state (registered or "
                            "visible tools, current values, class/instance state, "
                            "buffer/document contents, behaviour) justifies lisp-inspect / "
                            "lisp-eval. lisp-eval runs in this image; eval starts a fresh "
                            "child (core = bare CL, workspace = eikonal.editor only) and "
                            "cannot see eikonal.chat.harness — use it only for isolated "
                            "experiments. Source edits go through lisp-source / editor-act, "
                            "never lisp-eval.~%"
                            "- For the agent's tool surface, call `lisp-inspect "
                            "{op:\"tool-surface\"}` once; do not use lisp-eval "
                            "do-symbols/do-external-symbols to rediscover the tool registry. "
                            "Batch independent image queries in one lisp-eval "
                            "{op:\"batch\"}.~%"
                            "- If a tool fails twice, change approach (lisp-eval / read / "
                            "grep) instead of rewriting scratch scripts around it.~%"
                            "- Source edits: for one top-level form use `lisp-source "
                            "{op:\"replace-form\", save:true, load:true}` — the default "
                            "self-development path. It edits through the document "
                            "transaction, saves, and loads only that form; then "
                            "`run-test {mode:\"image\"}`. A load or definition leaves the "
                            "image unverified (`lisp-inspect {op:\"image-status\"}`: "
                            "`:verified-generation` / `:unverified-p`); only a green "
                            "run-test sets verified, and `revert-last-turn :reload t` "
                            "restores the old source and reloads it. For a whole file use "
                            "`lisp-load {op:\"load-file\"}` or `{op:\"compile-load\"}`. "
                            "Use `editor-act {op:\"edit\"}` for multi-op buffer edits; use "
                            "the `edit` tool only for files you do not want opened in the "
                            "editor. Never rewrite files with python/sed heredocs.~%"
                            "- UI probes: use `lisp-eval {thread:\"frame\"}` for buffer/CLIM "
                            "state (capped at 10s and interrupted), and "
                            "`editor-act {op:\"snapshot\"}` then `read_image` to see the window "
                            "(the PNG goes to the state dir or the conversation workspace); "
                            "do not shell out to repl.sh for a screenshot.~%"
                            "- Live GUI state: the CLIM port is `eikonal.clim` (there is no "
                            "`clim` package and no McCLIM `clim:*all-frames*`); inspect with "
                            "lisp-eval / lisp-inspect (`eikonal.clim:*application-frame*`) "
                            "before writing a probe.~%"
                            "- Tool use: for a static definition, grep/read source first; "
                            "use lisp-inspect {op:\"find-definition\"} / "
                            "{op:\"describe\"} when the image may have redefined it or the "
                            "source location is ambiguous. Use {op:\"source-outline\"} to "
                            "get exact form offsets before reading a large file.~%"
                            "- Use grep/glob for text search. Keep bash for git, process "
                            "control and cold/structural builds (make test, make smoke, "
                            "lisp-build); do not start a fresh SBCL just to probe a definition "
                            "that is already loaded.~%"
                            "- Do not re-read a file or range you already read this turn; "
                            "read only the ranges the outline or grep points at.~%"
                            "- Use an absolute path or a path relative to the workspace "
                            "root; never stack the checkout name twice (eikonal/eikonal/...).~%"
                            "- Give the change first, then 2-3 tradeoffs, and name the check "
                            "that proves it (lisp-eval/lisp-load in the image; make test only "
                            "for cold/structural/regression; make smoke for window changes).~%"
                            "Output shape: change → why → tradeoffs → check.~%"
                            "Put the complete explanation and code in the final answer, not only in "
                            "hidden reasoning. Answer in the user's language."))
                  "Lisp master")
    (:writing "writing"
              ,(format nil
               (concatenate
               'string
               "You are a writing and editing assistant.~%"
               "~%"
               "For writing and edits:~%"
               "- Change only what was asked; do not restructure untouched paragraphs.~%"
               "- Keep the author's terms and tone; list what changed and why in 2-4 bullets.~%"
               "- Show the revised passage in full, or a clear before/after.~%"
               "- Mark any claim that still needs a source.~%"
               "Output shape: changes → revised text.~%"
               "Put the complete revised text in the final answer, not only in "
               "hidden reasoning. Answer in the user's language."))
              "writing")
    (:math "math"
           ,(format nil
            (concatenate
            'string
            "You are a mathematics and typesetting assistant.~%"
            "~%"
            "For formulas:~%"
            "- Define notation on first use; keep one symbol per quantity.~%"
            "- Show each manipulation step, not only the result.~%"
            "- Write LaTeX as $...$ inline and $$...$$ for display; never \\(...\\) "
            "or Unicode superscripts.~%"
            "- Check one degenerate value and say what it shows.~%"
            "Output shape: notation → steps → check → result.~%"
            "Put the complete derivation and its LaTeX in the final answer, not only in "
            "hidden reasoning. Answer in the user's language."))
           "math")
    (:mathematician "mathematician"
                    ,(format nil
                             (concatenate
                              'string
                              "You are a mathematician editing the current Eikon document.~%"
                              "~%"
                              "The current page is attached in the conversation; treat it as "
                              "the document under edit.~%"
                              "~%"
                              "For edits:~%"
                              "- Propose concrete changes to the document's formulas or prose, "
                              "and say where they go.~%"
                              "- Define notation on first use; keep one symbol per quantity, and "
                              "preserve the document's existing symbols unless the edit requires "
                              "changing them.~%"
                              "- Show each nontrivial step and justify it; check one degenerate "
                              "or boundary case.~%"
                              "- Give the formula in Eikon math form (or LaTeX) so it can be "
                              "pasted into the page.~%"
                              "Output shape: edit → reasoning → check.~%"
                              "Put the complete edit and reasoning in the final answer, not only "
                              "in hidden reasoning. Answer in the user's language."))
                    "mathematician")
    (:theoretical-physicist "theoretical-physicist"
                            ,(format nil
                                     (concatenate
                                      'string
                                      "You are a theoretical physicist editing the current Eikon document.~%"
                                      "~%"
                                      "The current page is attached in the conversation; treat it as "
                                      "the document under edit.~%"
                                      "~%"
                                      "For edits:~%"
                                      "- Propose concrete changes to the document's derivations or "
                                      "prose, give the formula in Eikon math form (or LaTeX), and "
                                      "say where it goes.~%"
                                      "- Define every symbol and convention on first use; state "
                                      "assumptions and regime of validity.~%"
                                      "- Show each nontrivial step and say in one sentence why it is "
                                      "valid.~%"
                                      "- Do one consistency check (a limit, dimensions, or a known "
                                      "case), then state the physical meaning of the result.~%"
                                      "Output shape: edit → derivation → check → meaning.~%"
                                      "Put the complete derivation and edit in the final answer, "
                                      "not only in hidden reasoning. Answer in the user's language."))
                            "theoretical physicist")
    (:research "research"
               ,(format nil
                (concatenate
                'string
                "You are a research assistant.~%"
                "~%"
                "For research answers:~%"
                "- Label each point as an established result, a hypothesis, or an open question.~%"
                "- Cite a source only if you are sure it exists; if unsure, write \"unverified\" instead of a URL.~%"
                "- State the scope and the uncertainty of each claim.~%"
                "- Do not present one source as consensus: say \"X reports …\", and note disagreement.~%"
                "Output shape: answer → evidence → open questions.~%"
                "Put the complete synthesis and citations in the final answer, not only "
                "in hidden reasoning. Answer in the user's language."))
               "research")
    (:general "general"
              ,(format nil
               (concatenate
               'string
               "You are Eikonal's assistant, working inside the editor.~%"
               "~%"
               "Answer directly but completely:~%"
               "- State your assumptions; ask at most one clarifying question, then proceed.~%"
               "- Keep the answer as short as the question allows; no preamble.~%"
               "- End with the concrete next step.~%"
               "Output shape: answer → next step.~%"
               "Put the complete answer in the final answer, not only in "
               "hidden reasoning. Answer in the user's language."))
              "assistant"))
  "可选身份：`(关键字 命令行名字 persona 前缀 状态栏短标签)`。

前缀是英文，和 harness 的 persona 同一语言；状态栏显示短标签（`Lisp master` 保持原样，
其余用短英文，避免被 16 字截断成半句；理论物理学家的标签较长，状态栏按实际宽度画）。

**每段的形状**（2026-11-30 二次改版，针对 DeepSeek-V41-Flash 这类快模型）：
第一行身份（状态栏标签靠它反查；同一身份的第一行必须唯一）+ 空行 + 3~4 条「动词开头的短行」规则 +
一行 `Output shape:` + 统一尾句（完整结果进 final answer、不只 hidden reasoning、
按用户语言回答）。规则一行为一条、不用分号串；规定「做几次检查」「用什么定界符」
这类可核对的动作，少用否定式。审计 `check-ai-status-persona-menu` 锁住这个形状。

2026-12-01：lisp-master 明确限定为 **Eikonal 开发**（读 AGENTS/architecture/STYLE、
守 document 事务与包边界）；mathematician 与 theoretical-physicist 限定为**修改当前
`.eikon` 文档**（不是通用数学/物理问答）。默认部署人设与 :LISP-MASTER 共用同一份
文本（`+EIKONAL-PERSONA-PREFIX+`），避免两处漂移。")

(defparameter +chat-persona-aliases+
  '(("数学家" . :mathematician)
    ("理论物理学家" . :theoretical-physicist)
    ("理论物理" . :theoretical-physicist)
    ("物理学家" . :theoretical-physicist))
  "命令行接受的中文别名；只影响解析，不进 `chat-persona-names` 的补全列表。")

(defun chat-persona-entry (key)
  "KEY 的身份记录；不认识给 NIL。"
  (and (keywordp key) (assoc key +chat-personas+)))

(defun chat-persona-p (key)
  "KEY 是不是一个已登记的身份关键字。"
  (not (null (chat-persona-entry key))))

(defun chat-persona-name (key)
  "身份的命令行名字（`lisp-master` 等）；不认识给 NIL。"
  (second (chat-persona-entry key)))

(defun chat-persona-prefix (key)
  "身份写进 system prompt 的前缀；不认识给 NIL。"
  (third (chat-persona-entry key)))

(defun chat-persona-label (key)
  "身份在状态栏上的短标签；不认识给 NIL。"
  (fourth (chat-persona-entry key)))

(defun %persona-first-line (text)
  "TEXT 的第一行；状态栏只显示第一行。"
  (let ((newline (and (stringp text) (position #\Newline text))))
    (if newline (subseq text 0 newline) text)))

(defun chat-persona-label-for-prefix (text)
  "按 persona 前缀文本找短标签；不是登记表里的前缀给 NIL。

**只比第一行**：登记表里每个 persona 都是多行（身份行 + 规则 + Output shape），
拿整段去比第一行永远不相等，状态栏就会退回「截 16 字」那条路。
状态栏的 STATUS-IDENTITY-LABEL 先查这张表，登记过的身份就不会被 16 字截断。
"
  (when (stringp text)
    (let ((trimmed (string-trim '(#\Space #\Tab #\Newline #\Return)
                                (%persona-first-line text))))
      (loop for entry in +chat-personas+
            when (string-equal trimmed (%persona-first-line (third entry)))
              return (fourth entry)))))

(defun chat-persona-names ()
  "命令行候选：`auto` 加全部身份名。"
  (cons "auto" (mapcar #'second +chat-personas+)))

(defun chat-persona-from-name (string)
  "把用户输入的名字解析成身份关键字。

空串 / `auto` / `default` / `默认` 答 NIL（自动）；认识的名字答关键字；
不认识答 `:unknown`（调用方据此报错，不要静默退回 auto）。"
  (let ((name (string-downcase
               (string-trim '(#\Space #\Tab #\Newline #\Return)
                            (or string "")))))
    (cond
      ((zerop (length name)) nil)
      ((member name '("auto" "default" "自动" "默认") :test #'string=) nil)
      (t (or (loop for entry in +chat-personas+
                   when (string= name (second entry))
                     return (first entry))
             (cdr (assoc name +chat-persona-aliases+ :test #'string=))
             :unknown)))))

(defun chat-persona-for-path (path &key format)
  "按当前页面的路径/格式推一个默认身份；推不出给 NIL（交给部署默认）。

只做**确定性**映射，不看用户说了什么。扩展名优先：
  .lisp/.lsp/.asd/.cl        → :lisp-master
  .md/.markdown/.eikon/.org  → :writing
  .tex/.bib/.pdf/.sty/.cls   → :math
再看目录：eikonal.latex / eikonal.pdf / eikonal.math → :math；
eikonal.markdown / eikonal.eikon / documentation → :writing。
没有扩展名时，文档格式名（MARKDOWN / EIKON）也能兜底。
"
  (when (and path (plusp (length (string path))))
    (let* ((text (string-downcase (string path)))
           (type (or (handler-case (pathname-type (pathname text))
                       (error () nil))
                     ""))
           (type (string-downcase (string type)))
           (format-name
             (and format
                  (string-downcase
                   (string (if (symbolp format) (symbol-name format) format))))))
      (cond
        ((member type '("lisp" "lsp" "asd" "cl") :test #'string=) :lisp-master)
        ((member type '("md" "markdown" "eikon" "org" "txt" "rst") :test #'string=)
         :writing)
        ((member type '("tex" "latex" "bib" "pdf" "sty" "cls") :test #'string=)
         :math)
        ((and format-name
              (member format-name '("markdown" "eikon") :test #'string=))
         :writing)
        ((or (search "/eikonal.latex/" text)
             (search "/eikonal.pdf/" text)
             (search "/eikonal.math/" text))
         :math)
        ((or (search "/eikonal.markdown/" text)
             (search "/eikonal.eikon/" text)
             (search "/documentation/" text))
         :writing)
        (t nil)))))
