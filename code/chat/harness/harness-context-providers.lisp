;;;; harness-context-providers.lisp --- editor context for prompt sections (RH1.3)
;;;;
;;;; Registers the first editor-side context providers. Collection is read-only
;;;; and failure-tolerant: a chat turn without an editor window simply answers
;;;; NIL for the buffer provider.

(in-package #:eikonal.chat.harness)

;;; ---------------------------------------------------------------------------
;;; BL1.3 症状入口：未收口的票 + 最近一条 crash log
;;; ---------------------------------------------------------------------------
;;;
;;; 一句「输入框卡顿」既没有 probe 名也没有文件路径，以前的回合什么都不带。票是
;;; **机器状态**（`<状态目录>/bugs/<id>.sexp`，一个目录就是清单，见
;;; BUG-TICKET.LISP），crash log 是 `<缓存>/eikonal/logs/crash-<universal-time>.log`
;;;（DEV/CRASH-LOG.LISP 在未处理条件时写的；旧版在状态目录里的也继续读）。这里只读：不开票、不写文件、
;;; 不跑探针；也**不读** `documentation/tasks/bugs/` —— 那是叙事，不是状态。
;;;
;;; 两个调用方共用这几个 helper：`:bug-tickets` provider（进上下文段）与
;;; `CASE-BRIEF-TEXT`（进用户回合的 brief，见 HARNESS-CASE-BRIEF.LISP）。

(defparameter +symptom-max-tickets+ 3
  "brief/provider 里最多列几张未收口的票。")

(defparameter +symptom-crash-lines+ 12
  "crash 头部最多几行：时间/线程/条件就够，栈不要。")

(defparameter +symptom-crash-chars+ 8192
  "crash log 最多读多少个字符（前 8 KiB 的头部足够）。")

(defun %symptom-crash-directories ()
  "crash log 可能所在的目录：临时诊断目录 + 旧版状态目录。"
  (let (directories)
    (let ((package (find-package "EIKONAL.CRASH-LOG")))
      (when package
        (let ((function (find-symbol "CRASH-LOG-DIRECTORY" package)))
          (when (fboundp function)
            ; swallow-ok: 症状/上下文诊断；缺数据时回落为不可用
            (let ((directory (ignore-errors (funcall function))))
              (when directory
                (push (uiop:ensure-directory-pathname directory) directories)))))))
    ; swallow-ok: 症状/上下文诊断；缺数据时回落为不可用
    (let ((state (ignore-errors (chat:chat-state-directory))))
      (when state
        (push (uiop:ensure-directory-pathname state) directories)))
    (remove-duplicates directories :test #'equal)))

(defun %symptom-open-tickets (&optional (limit +symptom-max-tickets+))
  "未收口的票（`:closed` 之外），新的在前，最多 LIMIT 张；读不到给 NIL。

  目录即清单：走 BUG-TICKET-LIST，不另建索引，也不去扫 ledger。"
  ; swallow-ok: 症状/上下文诊断；缺数据时回落为不可用
  (ignore-errors
    (let ((tickets (remove-if (lambda (ticket)
                                (eq (chat:bug-ticket-status ticket) :closed))
                              (chat:bug-ticket-list))))
      (when tickets
        (if (and limit (< limit (length tickets)))
            (subseq tickets 0 limit)
            tickets)))))

(defun %symptom-crash-head (&key (lines +symptom-crash-lines+))
  "最近一条 `crash-*.log` 的头部：`(values path 行表)`；没有/读不了给 NIL。

  按写时间取最新，最多读 +SYMPTOM-CRASH-CHARS+ 个字符，砍在 `--- backtrace ---`
  之前，最多 LINES 行。"
  ; swallow-ok: 症状/上下文诊断；缺数据时回落为不可用
  (ignore-errors
    (let* ((directories (%symptom-crash-directories))
           (files (loop for directory in directories
                        when (uiop:directory-exists-p directory)
                          append (directory (merge-pathnames "crash-*.log"
                                                             directory))))
           (latest (first (sort (copy-list files) #'>
                                :key (lambda (file)
                                       (or (file-write-date file) 0))))))
      (when latest
        (with-open-file (in latest :external-format :utf-8)
          (let ((collected '())
                (chars 0))
            (loop for line = (read-line in nil nil)
                  while (and line
                             (< chars +symptom-crash-chars+)
                             (< (length collected) lines))
                  do (when (and (>= (length line) 3)
                                (string= line "---" :end1 3 :end2 3))
                       (return))
                     (push line collected)
                     (incf chars (length line)))
            (values latest (nreverse collected))))))))

(defun %symptom-crash-field (lines name)
  "crash 头部里 `NAME: 值` 那一行的值；没有给 NIL。"
  (let ((prefix (concatenate 'string name ": ")))
    (loop for line in lines
          when (and (>= (length line) (length prefix))
                    (string= prefix line :end2 (length prefix)))
            return (string-trim " " (subseq line (length prefix))))))

(eikonal.harness.api:define-context-provider :current-buffer
  :priority 100
  :max-tokens 800
  :collect
  (lambda (ctx)
    (declare (ignore ctx))
    ; swallow-ok: 症状/上下文诊断；缺数据时回落为不可用
    (ignore-errors
      (let ((buffer (eikonal.editor.base:current-buffer)))
        (when buffer
          (eikonal.file-io:buffer-text buffer))))))

(eikonal.harness.api:define-context-provider :buffer-file
  :priority 90
  :max-tokens 32
  :collect
  (lambda (ctx)
    (declare (ignore ctx))
    ; swallow-ok: 症状/上下文诊断；缺数据时回落为不可用
    (ignore-errors
      (let ((buffer (eikonal.editor.base:current-buffer)))
        (when buffer
          (let ((path (eikonal.buffer:buffer-filepath buffer)))
            (and path (namestring path))))))))

(eikonal.harness.api:define-context-provider :diagnostics
  :priority 80
  :max-tokens 200
  :collect
  (lambda (ctx)
    (declare (ignore ctx))
    ; swallow-ok: 症状/上下文诊断；缺数据时回落为不可用
    (ignore-errors
      (let ((entries (eikonal.conditions:error-inbox)))
        (when entries
          (with-output-to-string (out)
            (dolist (entry (subseq entries 0 (min 5 (length entries))))
              (format out "~a: ~a~%"
                      (getf entry :context)
                      (getf entry :message)))))))))

(eikonal.harness.api:define-context-provider :project-root
  :priority 70
  :max-tokens 64
  :collect
  (lambda (ctx)
    (declare (ignore ctx))
    ; swallow-ok: 症状/上下文诊断；缺数据时回落为不可用
    (ignore-errors
      (let ((root (eikonal.project:project-root)))
        (and root (namestring root))))))

(eikonal.harness.api:define-context-provider :repl-history
  :priority 60
  :max-tokens 300
  :collect
  (lambda (ctx)
    (declare (ignore ctx))
    ; swallow-ok: 症状/上下文诊断；缺数据时回落为不可用
    (ignore-errors
      (let ((history eikonal.editor.base::*lisp-repl-history*))
        (when history
          (with-output-to-string (out)
            (dolist (entry (subseq history 0 (min 10 (length history))))
              (format out "~a~%" entry))))))))

(eikonal.harness.api:define-context-provider :major-mode
  :priority 75
  :max-tokens 32
  :collect
  (lambda (ctx)
    (declare (ignore ctx))
    ; swallow-ok: 症状/上下文诊断；缺数据时回落为不可用
    (ignore-errors
      (let* ((buffer (eikonal.editor.base:current-buffer))
             (mode (and buffer (eikonal.mode:buffer-mode buffer))))
        (and mode (eikonal.mode:mode-name mode))))))

(defun install-editor-context-section (agent)
  "Register the editor context as one scoped system-prompt section for AGENT.

The section is scoped to the agent's context, so its effect disposes with the
agent.  Returns the disposer, or NIL when the tree has no system-prompt service."
  (let* ((ctx (eikonal.harness.api.values:agent-ctx agent))
         (registry (eikonal.harness.api.values:context-service
                    ctx
                    eikonal.harness.api.values:+system-prompt-service-name+
                    :errorp nil)))
    (when registry
      (eikonal.harness.api.values:system-prompt-section
       registry ctx
       (list :name "editor-context"
             :order 450
             :text (lambda (assemble-context)
                     (declare (ignore assemble-context))
                     (eikonal.harness.api:context-prompt
                      (eikonal.harness.api:context-sections ctx))))))))

(eikonal.harness.api:define-context-provider :buffer-name
  :priority 95
  :max-tokens 32
  :collect
  (lambda (ctx)
    (declare (ignore ctx))
    ; swallow-ok: 症状/上下文诊断；缺数据时回落为不可用
    (ignore-errors
      (let ((buffer (eikonal.editor.base:current-buffer)))
        (and buffer (eikonal.buffer:buffer-name buffer))))))

;;; BL1.3：症状入口。未收口的票一行一张 + 最近一条 crash 一行。整段 IGNORE-ERRORS：
;;; 没有票、没有 crash、状态目录读不了，都只是「这一段不给」。它不改文档、不开票、
;;; 不跑探针，也不去扫 `documentation/tasks/bugs/`（那份是叙事）。
(eikonal.harness.api:define-context-provider :bug-tickets
  :priority 85
  :max-tokens 200
  :collect
  (lambda (ctx)
    (declare (ignore ctx))
    ; swallow-ok: 症状/上下文诊断；缺数据时回落为不可用
    (ignore-errors
      (multiple-value-bind (crash lines) (%symptom-crash-head)
        (let ((tickets (%symptom-open-tickets)))
          (when (or tickets crash)
            (with-output-to-string (out)
              (dolist (ticket tickets)
                (format out "~a~%" (chat:bug-ticket-one-line ticket)))
              (when crash
                (format out "crash ~a ~a: ~a~%"
                        (file-namestring crash)
                        (or (%symptom-crash-field lines "time") "?")
                        (or (%symptom-crash-field lines "condition")
                            (first lines) "?"))))))))))
