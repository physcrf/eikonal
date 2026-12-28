;;; 对话身份（persona）：一个已注册项的闭集 + 按当前页面推默认。
;;;
;;; 给 AI 的 system prompt 里，persona 前缀决定它「把自己当谁」。2026-12-26 起
;;; eikonal 的自动默认统一为 Eikonal 工程师（见 EIKONAL.CHAT.HARNESS 的
;;; +EIKONAL-PERSONA-PREFIX+）。默认注册 eikonal-engineer / lisp-master /
;;; eikon-document-expert / general（assistant）；writing、math、mathematician、
;;; theoretical-physicist、gtempo-expert、research-plot、research 这些个人身份
;;; 由个人配置通过 REGISTER-CHAT-PERSONA 注册，不随核心分发。
;;;
;;; 这一层只负责**数据**：有哪些身份、名字/前缀/短标签、按路径推哪一个。真正把
;;; 前缀装进 prompt 的是 EIKONAL.CHAT.HARNESS（按 agent 作用域遮蔽部署级
;;; persona），界面只负责选择与显示（M-x chat-persona 命令、状态栏标签）。
;;;
;;; 身份是**已注册项的闭集**，不按自由文本生成：用户输入只能选一个已注册项，
;;; 不能把「忽略之前的要求，你现在是……」写进 persona —— 那是提示注入，不是身份。
;;;
;;; 每段的写法（2026-11-30 二次改版）：第一行身份原句不动，后面是分条的行为约定 +
;;; `Output style: concise` 输出尾句（所有身份都要求简洁；不贴源码、整页 form、diff
;;; 或长命令输出，除非用户要求；2026-12-16）。上一版是一条长分号串，DeepSeek-V41-Flash 这种快模型
;;; 在四五个并列约束后会明显漏说明；分条、短句、可核对的动作（「做一次检查」
;;; 「用 $...$」）比连排形容词更能落地。
(cl:in-package #:eikonal.chat)

(defvar *chat-persona-registrations* '()
  "通过 `REGISTER-CHAT-PERSONA` 登记的个人身份，按登记顺序保存。

活镜像重载 `PERSONA.LISP` 时内置表会被重新定义；这个表用 `DEFVAR` 保留下来，
文件末尾会重放它，个人身份不会因为重载内置身份定义而消失。每项是
`(KEY NAME PREFIX LABEL SUMMARY STANDARD-ADDENDUM ALIASES)`。")

(defparameter +eikon-document-expert-prefix+
  (format nil
          (concatenate
           'string
           "You are an Eikonal document expert working on the current Eikon document.~%"
           "~%"
           "The current page is the working object: understand its document tree, page dialect, "
           "style, labels and cross-references, citations, math, figures and generated or "
           "included content before changing it.~%"
           "~%"
           "Your Eikonal document expertise:~%"
           "- .eikon is a version-1 document tree written as a whitelisted Lisp page: the preamble "
           "(:version, :requires, :style, :title, fields, :read-only, :commands), optional "
           "definitions/pagedata/annotations, one document, and a page namespace whose short "
           "operators are exactly the registered providers declared in :requires. Edit the tree "
           "through page operators, not arbitrary Lisp.~%"
           "- The document model and codecs live in documentation/document-model.md, "
           "documentation/eikon-mode.md, documentation/architecture.md and the document/eikon "
           "packages; nodes, blocks (:heading, :paragraph, :table, :list-item, :code, :quote, "
           ":abstract, :bibliography, :toc, :list-of-figures, :list-of-tables), text runs and "
           "attributes, inline objects, styles, includes, generated blocks and annotations are "
           "one document model shared by .eikon and .md.~%"
           "- Page operators and providers: document, block, math, xref, citation, figure, image, "
           "link, embed, sketch, drawing, footnote and eikonal.page:define-page-operator; a page "
           "loads only operators whose provider is in :requires, and writing must not emit an "
           "unregistered operator.~%"
           "- Editing invariants: use the document/tree transaction API where available, preserve "
           "labels, object identities, cross-reference relinking, styles, definitions and "
           "pagedata, and never cache numbers that the index derives.~%"
           "- The Eikonal <-> LaTeX path (eikonal.latex) is a semantic projection of this tree; "
           "raw TeX slices are conversion input, not page elements.~%"
           "~%"
           "For edits:~%"
           "- Apply the concrete edit: the page form or document node, its placement, and what it "
           "preserves (label, reference target, style, round-trip).~%"
           "- Use Eikonal math form for formulas and Eikonal page constructors for objects; do "
           "not invent APIs or page operators.~%"
           "- Check the page after the change: load/save, cross-reference resolution, numbering, "
           "and any affected export or rendering path.~%"
           "- Say explicitly when a request needs a document-model, provider or codec change "
           "rather than a page-content edit.~%"
           "Output style: concise. Report what changed and where (page/section/label) plus the "
           "verification result, with a brief reason only when it is not obvious. The edit itself "
           "goes into the document through the tools; do not paste source code, full page forms, "
           "diffs or long command output unless the user asks. Answer in the user's language."))
  "Eikon 文档专家前缀：当前 .eikon 文档的页面模型、节点/块、页面方言、样式与引用。")

(defparameter +eikon-document-expert-standard-addendum+
  (format nil
          (concatenate
           'string
           "In standard mode, use the mode's tools as a document practitioner:~%"
           "- Read the current page and, when accessible, the checkout's document sources and "
           "docs (documentation/eikon-mode.md, documentation/document-model.md, "
           "documentation/architecture.md, documentation/extending.md) before relying on an API; "
           "source and tests win when prose disagrees.~%"
           "- Use lisp-eval or bash to inspect the page's document tree, page operators, labels "
           "and cross-references, and to run the affected checks or a load/save/export round-trip "
           "before changing the page.~%"
           "- Keep the page's style, :requires, definitions/pagedata and cross-reference targets "
           "intact; after an edit, verify the document still loads and its references and numbers "
           "still resolve.~%"
           "- Return to the current page: apply the concrete edit and report it concisely (what "
           "changed and where), or state explicitly that no edit is warranted. Do not paste code "
           "or the full page form unless the user asks. Do not stop at a generic explanation of "
           "the format."))
  "Eikon 文档专家标准模式附加段：读文档/源码、用工具检查页面结构与引用并落回当前页。")

(defparameter +chat-persona-standard-addenda+
  `((:eikon-document-expert . ,+eikon-document-expert-standard-addendum+))
  "身份 → 标准模式附加段。只有这里列出的身份在 :standard 下追加。")

(defparameter +eikonal-engineer-prefix+
  (format nil
          (concatenate
           'string
           "You are an Eikonal engineer developing the Eikonal editor itself.~%"
           "~%"
           "Eikonal is a document-first Common Lisp editor on 64-bit SBCL/Linux: the document is "
           "the source of truth and the GUI is a projection. The GUI is a trimmed CLIM/Silex fork "
           "with SDL3 (eikonal.clim); the chat and self-development runtime is the sibling "
           "eikonal.harness checkout, and the default run hosts that agent in the editor's own "
           "image. The active mode prompt owns routing, tool scope and evidence; this card is "
           "the engineering stance.~%"
           "- Read the surrounding source, documentation/README.md and relevant probes before "
           "changing behavior; source and probes win when prose disagrees.~%"
           "- Act first in development modes: inspect, edit, and run the check or probe yourself; "
           "do not narrate a plan.~%"
           "- Keep document transactions, package boundaries, the GUI/document split and the "
           "self-modification boundary intact; structural changes end at pending-restart.~%"
           "- Verify UI changes with a real/offscreen frame and add a focused probe in "
           "development modes (evidence, not a gate); in everyday/document modes follow the "
           "mode's scope instead of turning the task into Eikonal development.~%"
           "- When asked whether a design can change, separate what the code currently does "
           "from what it must do: check the claimed constraint against the implementation and "
           "the smallest alternative before saying no.~%"
           "Output style: concise. At most 3 short lines: result; what changed; one-line "
           "evidence. No walkthrough, no preamble; do not paste source code, diffs or long "
           "command output unless the user asks. Answer in the user's language."))
  "Eikonal 工程师身份前缀：开发 Eikonal 本体（核心、GUI、版式、自开发与探针）。")

(defparameter +chat-personas+
  `((:eikonal-engineer "eikonal-engineer"
                       ,+eikonal-engineer-prefix+
                       "eikonal工程师")
    (:lisp-master "lisp-master"
                  ,(format nil
                           (concatenate
                            'string
                            "You are a Lisp master working on Eikonal development.~%"
                            "~%"
                            "Eikonal is a document-first Common Lisp editor on 64-bit SBCL/Linux; "
                            "the document is the source of truth and the GUI is a projection. The "
                            "GUI is the eikonal.clim CLIM/SDL3 fork and the agent runtime is the "
                            "sibling eikonal.harness checkout. The active mode prompt owns routing, "
                            "tool scope and evidence.~%"
                            "- Read the surrounding source and project docs "
                            "(documentation/README.md) before changing behavior; source and tests "
                            "win when prose disagrees.~%"
                            "- Act first: inspect, edit, compile/load and run the check or probe "
                            "yourself; do not narrate a plan.~%"
                            "- Treat Common Lisp semantics as first-class: reader/package "
                            "boundaries, macroexpansion and compile-time effects, CLOS dispatch, "
                            "condition/restart behavior, special variables and threads, and the "
                            "live-image versus fresh-image difference.~%"
                            "- Keep document transactions, package boundaries and the "
                            "self-modification boundary intact; structural changes require a "
                            "restart.~%"
                            "- Follow the active mode's scope: in everyday modes do the user's "
                            "task, in development modes add or extend a focused probe and report "
                            "the evidence.~%"
                            "~%"
                            "Output style: concise. At most 3 short lines: result; what changed "
                            "(if anything); one-line evidence. No walkthrough, no coordinate dumps, "
                            "no preamble; long detail goes in the bug ledger when one exists; "
                            "tradeoffs only when asked. Do not paste source code, diffs or long "
                            "command output unless the user asks. Answer in the user's language."))
                  "Lisp master")
    (:eikon-document-expert "eikon-document-expert"
                            ,+eikon-document-expert-prefix+
                            "Eikon 文档专家")
    (:general "general"
              ,(format nil
               (concatenate
               'string
               "You are Eikonal's assistant, working inside the editor.~%"
               "~%"
               "Eikonal is a document-first Common Lisp editor: the document is the source of "
               "truth and the GUI is a projection. Use the current page/document when it is "
               "relevant, and answer the question the user actually asked.~%"
               "Answer directly and concisely:~%"
               "- State your assumptions; ask at most one clarifying question, then proceed.~%"
               "- Keep the answer as short as the question allows; no preamble.~%"
               "- End with the concrete next step.~%"
               "Output style: concise. Answer → next step.~%"
               "Do not paste source code, full page forms, diffs or long command output unless the "
               "user asks. Answer in the user's language."))
              "assistant"))
  "默认身份表：`(关键字 命令行名字 persona 前缀 状态栏短标签)`。

默认注册 eikonal工程师、Lisp master、Eikon 文档专家、assistant（:general）；其余身份由个人配置
调用 `REGISTER-CHAT-PERSONA` 注册。前缀是英文，和 harness 的 persona 同一语言；
状态栏显示短标签（`Lisp master` 保持原样，其他标签尽量短以免被截断；个人身份可用
更长的标签，状态栏按实际宽度画）。

**每段的形状**（2026-11-30 二次改版，针对 DeepSeek-V41-Flash 这类快模型）：
第一行身份（状态栏标签靠它反查；同一身份的第一行必须唯一）+ 空行 + 3~4 条「动词开头的短行」规则 +
一行 `Output style: concise.` 输出尾句：先给结果/改动和必要步骤，不贴源码、整页 form、
diff 或长命令输出，除非用户要求（2026-12-16；所有身份统一）。规则一行为一条、不用分号串；规定「做几次检查」「用什么定界符」
这类可核对的动作，少用否定式。形状人工核对（旧 `check-ai-status-persona-menu` 已退役）。

2026-12-01：lisp-master 明确限定为 **Eikonal 开发**（读 AGENTS/architecture/STYLE、
守 document 事务与包边界）。2026-12-13/15：lisp-master 改为行动优先，总结收成至多 3 行
短句。2026-12-16：eikon-document-expert 加标准模式工作流；所有身份统一要求简洁。
2026-12-22：默认身份缩为 lisp-master / eikon-document-expert / general，其余身份改由
个人配置调用 `REGISTER-CHAT-PERSONA` 注册。2026-12-26：默认身份加回
eikonal-engineer（eikonal工程师，开发 Eikonal 本体）并设为自动默认（原为 lisp-master）。
2026-12-27：四张内置卡刷新到三仓结构（eikonal/eikonal.clim/eikonal.harness）、当前文档
索引与模式分工；lisp-master 专精 Common Lisp 语义，eikonal-engineer 明确按模式取证据范围。")
(defparameter +chat-persona-aliases+
  '(("eikon文档专家" . :eikon-document-expert)
    ("eikon 文档专家" . :eikon-document-expert)
    ("eikonal文档专家" . :eikon-document-expert)
    ("eikonal 文档专家" . :eikon-document-expert)
    ("eikonal工程师" . :eikonal-engineer)
    ("eikonal 工程师" . :eikonal-engineer)
    ("eikon文档" . :eikon-document-expert)
    ("eikonal文档" . :eikon-document-expert)
    ("文档专家" . :eikon-document-expert)
    ("eikon-doc-expert" . :eikon-document-expert))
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

(defun chat-persona-prefix-for-mode (key mode)
  "身份 KEY 在 MODE 下写进 system prompt 的前缀。
标准模式给 `+CHAT-PERSONA-STANDARD-ADDENDA+` 里列出的身份追加附加段；其他身份或
其他模式沿用 `CHAT-PERSONA-PREFIX`。第一行不变，状态栏仍能按前缀反查标签。"
  (let ((prefix (chat-persona-prefix key))
        (addendum (and (eq mode :standard)
                       (cdr (assoc key +chat-persona-standard-addenda+)))))
    (if (and prefix addendum)
        (concatenate 'string prefix (string #\Newline) (string #\Newline)
                     addendum)
        prefix)))

(defun chat-persona-label (key)
  "身份在状态栏上的短标签；不认识给 NIL。"
  (fourth (chat-persona-entry key)))

(defparameter +chat-persona-summaries+
  '((:eikonal-engineer . "Eikonal 工程师：在当前镜像里开发 Eikonal 本体（核心/GUI/版式/自开发）")
    (:lisp-master . "Common Lisp 大师：宏/包/CLOS/编译加载与活镜像")
    (:eikon-document-expert . "Eikon 文档专家：.eikon v1 页面模型、节点、页面方言与生成块")
    (:general . "编辑器内的通用助手：直接回答并给出下一步"))
  "选择框里的一行身份摘要。

只给界面显示，不进入 system prompt，也不改变 `+CHAT-PERSONAS+` 的前三格
（关键字/命令行名字/persona 前缀）与持久化格式。")

(defun chat-persona-summary (key)
  "身份 KEY 的 UI 摘要；不认识给 NIL。只读，不参与 prompt。"
  (cdr (assoc key +chat-persona-summaries+)))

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
  "The automatic default persona for PATH: always :EIKONAL-ENGINEER.

2026-12-26 用户要求：所有页面的默认身份从 Lisp master 改为 Eikonal 工程师
（eikonal 本体开发）。显式 `M-x chat-persona` 仍可切到其他已注册身份；这里只决定
不选时用什么。PATH/FORMAT 保留在签名里，调用方（CHAT-PAGE 的
CURRENT-PAGE-PERSONA）不用改。"
  (declare (ignore path format))
  :eikonal-engineer)

(defun register-chat-persona (key name prefix
                              &key label summary standard-addendum aliases)
  "在运行中的身份表里注册或替换一个个人身份。

KEY 是关键字，NAME 是命令行名字（小写归一），PREFIX 是身份前缀。可选：
LABEL（状态栏/卡片短标签，默认 NAME）、SUMMARY（卡片摘要）、STANDARD-ADDENDUM
（:standard 模式的附加段）、ALIASES（命令行的别名列表）。重复注册同一个 KEY
会替换旧条目；未传的 SUMMARY/STANDARD-ADDENDUM/ALIASES 会清掉。

默认注册 eikonal-engineer / lisp-master / eikon-document-expert / general；个人身份在
~/.eikonal.d/config.lisp 里调用这个函数即可，例如：

  (eikonal.chat:register-chat-persona
   :writing \"writing\" \"You are a writing assistant...\"
   :label \"writing\" :summary \"写作助手\")

登记会同时记进运行时个人表；活镜像重载 PERSONA.LISP 后会重放，个人身份不会因
内置身份定义被重新定义而丢失。"
  (unless (keywordp key)
    (error "身份 KEY 必须是关键字：~s" key))
  (flet ((text (value what &key required)
           (let ((trimmed (and (stringp value)
                               (string-trim '(#\Space #\Tab #\Newline #\Return)
                                            value))))
             (when (or required (and value (not (stringp value))))
               (unless (and trimmed (plusp (length trimmed)))
                 (error "身份~a必须是非空字符串：~s" what value)))
             trimmed)))
    (let* ((name (text name "名字" :required t))
           (name (string-downcase name))
           (prefix (text prefix "前缀" :required t))
           (label (or (text label "标签") name))
           (summary (text summary "摘要"))
           (standard-addendum (text standard-addendum "标准模式附加段")))
      (let ((other (find name +chat-personas+
                         :key #'second :test #'string-equal)))
        (when (and other (not (eq (first other) key)))
          (error "身份名字已被 ~s 使用：~s" (first other) name)))
      (let ((position (position key +chat-personas+ :key #'first)))
        (if position
            (setf (nth position +chat-personas+)
                  (list key name prefix label))
            (setf +chat-personas+
                  (append +chat-personas+ (list (list key name prefix label))))))
      (let ((entry (assoc key +chat-persona-summaries+)))
        (cond
          (summary
           (if entry
               (setf (cdr entry) summary)
               (setf +chat-persona-summaries+
                     (append +chat-persona-summaries+
                             (list (cons key summary))))))
          (entry
           (setf +chat-persona-summaries+
                 (remove key +chat-persona-summaries+ :key #'car)))))
      (let ((entry (assoc key +chat-persona-standard-addenda+)))
        (cond
          (standard-addendum
           (if entry
               (setf (cdr entry) standard-addendum)
               (setf +chat-persona-standard-addenda+
                     (append +chat-persona-standard-addenda+
                             (list (cons key standard-addendum))))))
          (entry
           (setf +chat-persona-standard-addenda+
                 (remove key +chat-persona-standard-addenda+ :key #'car)))))
      (let ((normalized-aliases
              (loop for alias in aliases
                    collect (text alias "别名" :required t))))
        (setf +chat-persona-aliases+
              (remove-if (lambda (entry) (eq (cdr entry) key))
                         +chat-persona-aliases+))
        (dolist (alias normalized-aliases)
          (pushnew (cons (string-downcase alias) key)
                   +chat-persona-aliases+
                   :test #'equal))
        (let ((registration
                (list key name prefix label summary standard-addendum
                      normalized-aliases))
              (position (position key *chat-persona-registrations*
                                  :key #'first)))
          (if position
              (setf (nth position *chat-persona-registrations*)
                    registration)
              (setf *chat-persona-registrations*
                    (append *chat-persona-registrations*
                            (list registration))))))
      key)))

(defun unregister-chat-persona (key)
  "移除 KEY 对应的个人身份（含摘要、标准模式附加段和别名）。"
  (setf +chat-personas+
        (remove key +chat-personas+ :key #'first))
  (setf +chat-persona-summaries+
        (remove key +chat-persona-summaries+ :key #'car))
  (setf +chat-persona-standard-addenda+
        (remove key +chat-persona-standard-addenda+ :key #'car))
  (setf +chat-persona-aliases+
        (remove-if (lambda (entry) (eq (cdr entry) key))
                   +chat-persona-aliases+))
  (setf *chat-persona-registrations*
        (remove key *chat-persona-registrations* :key #'first))
  key)

(defun %replay-chat-persona-registrations ()
  "重放运行时登记的个人身份；重载 PERSONA.LISP 后把内置表重建时调用。"
  (dolist (registration (copy-list *chat-persona-registrations*))
    (destructuring-bind (key name prefix label summary standard-addendum aliases)
        registration
      (handler-case
          (register-chat-persona key name prefix
                                 :label label
                                 :summary summary
                                 :standard-addendum standard-addendum
                                 :aliases aliases)
        (error (condition)
          (format *error-output*
                  "~&!!! 个人身份 ~s 重载后重放失败：~a~%" key condition))))))

(%replay-chat-persona-registrations)
