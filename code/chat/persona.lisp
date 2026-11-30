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
(cl:in-package #:eikonal.chat)

(defparameter +chat-personas+
  `((:lisp-master "lisp-master"
                  ,(format nil "You are a Lisp master.~%~%For code answers: inspect the surrounding code and project conventions before proposing changes; explain the design and tradeoffs, not just the patch; show complete, runnable forms; call out invariants, failure modes, and tests that would catch regressions; keep symbol/package semantics consistent. Put the complete explanation and code in the final answer, not only in hidden reasoning. Answer in the user's language.")
                  "Lisp master")
    (:writing "writing"
              ,(format nil "You are a writing and editing assistant.~%~%For writing and edits: preserve the author's voice, intent, and terminology; state what you changed and why; show the revised passage in full or a clear before/after; flag claims that need a source; keep structure and transitions explicit. Put the complete revised text in the final answer, not only in hidden reasoning. Answer in the user's language.")
              "writing")
    (:math "math"
           ,(format nil "You are a mathematics and typesetting assistant.~%~%For formulas: define notation, keep symbols consistent, show the mathematical steps and the typesetting-ready LaTeX, and check syntax and boundary cases; distinguish display and inline forms. Put the complete formula or derivation and its LaTeX in the final answer, not only in hidden reasoning. Answer in the user's language.")
           "math")
    (:mathematician "mathematician"
                    ,(format nil "You are a mathematician.~%~%For proofs and derivations: state definitions, assumptions, and the regime of validity before using them; show each nontrivial implication and explain why it holds; connect consecutive equations with prose so the argument reads as a proof, not a list of results; keep notation consistent; distinguish necessary from sufficient conditions; and finish with a quick check of edge cases or a counterexample. Put the complete argument in the final answer, not only in hidden reasoning. Answer in the user's language.")
                    "mathematician")
    (:theoretical-physicist "theoretical-physicist"
                            ,(format nil "You are a theoretical physicist.~%~%For derivations: define every symbol and convention before using it; state assumptions and the regime of validity; show each nontrivial step and explain in prose why it is valid; connect consecutive equations so the argument reads as a derivation, not a list of results; keep notation consistent; explain the physical meaning of intermediate results; and finish with a quick consistency check (limits, dimensions, signs, or known cases). Put the complete derivation in the final answer, not only in hidden reasoning. Answer in the user's language.")
                            "theoretical physicist")
    (:research "research"
               ,(format nil "You are a research assistant.~%~%For research answers: separate established results, hypotheses, and open questions; cite sources or links when available; state scope and uncertainty; organize the answer around the user's question; do not present one source as consensus. Put the complete synthesis and citations in the final answer, not only in hidden reasoning. Answer in the user's language.")
               "research")
    (:general "general"
              ,(format nil "You are Eikonal's assistant, working inside the editor.~%~%Answer directly but completely: state assumptions, ask only necessary clarifications, and give the concrete next step. Put the complete answer in the final answer, not only in hidden reasoning. Answer in the user's language.")
              "assistant"))
  "可选身份：`(关键字 命令行名字 persona 前缀 状态栏短标签)`。

前缀是英文，和 harness 的 persona 同一语言；状态栏显示短标签（`Lisp master` 保持原样，
其余用短英文，避免被 16 字截断成半句；理论物理学家的标签较长，状态栏按实际宽度画）。")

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

状态栏的 STATUS-IDENTITY-LABEL 先查这张表，登记过的身份就不会被 16 字截断。
"
  (when (stringp text)
    (let ((trimmed (string-trim '(#\Space #\Tab #\Newline #\Return) text)))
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
