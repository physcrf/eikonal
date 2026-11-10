;;; 审计：性能/内存预算（Q1-A6）。
;;;
;;;   sbcl --non-interactive --load check-perf-budget.lisp
;;;
;;; 回答什么问题
;;; ------------
;;; 「最近一次改了排版/聊天投影，是不是悄悄变慢或变胖了？」六个场景都是有数字、
;;; 有上限的：10MB 文本建模、5000 条消息的聊天投影、首次排版、追加一条消息后的增量
;;; 排版、1MB 单行、20k 行文档上的单次 C-右（C2）。基线在上面的 budgets.sexp 里；超过上限红，比基线慢 20% 但没破上限就只报警。
;;;
;;; 30 分钟编辑 soak 不在这个审计里（太慢），见 dev/bench/soak.sh。
;;;
;;; 哪条断言曾在哪个 bug 上红过
;;; ----------------------------
;;;   * 「5000 条消息首次排版」对应 2026-10-15 用户报的「回车之后卡顿」：当时折叠切项
;;;     把整段历史拆开，一次重画从 0.3s 涨到 2s 以上（见 check-chat-document 文件头）；
;;;   * 「增量排版」是同一类回归的日常版本：追加一条消息不该重新排全篇。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defparameter *budgets-file*
  (merge-pathnames "../bench/budgets.sexp" *load-truename*))

(defun read-budgets ()
  (with-open-file (in *budgets-file* :external-format :utf-8)
    (let ((*read-eval* nil) (*package* (find-package :cl-user)))
      (read in))))

(defun scenario (budgets id)
  (find id (getf budgets :scenarios) :key (lambda (item) (getf item :id))))

(defun now-ms ()
  (/ (* 1000 (get-internal-real-time)) internal-time-units-per-second))

(defun rss-mb ()
  "本进程的 VmRSS（MB）；读不到给 NIL（非 Linux 就只报时间）。"
  (handler-case
      (with-open-file (in #p"/proc/self/status")
        (loop for line = (read-line in nil nil)
              while line
              when (and (> (length line) 6)
                        (string= line "VmRSS:" :end1 6))
                do (return
                     (/ (parse-integer line :start 6 :junk-allowed t) 1024.0))))
    (error () nil)))

(defun big-text (megabytes)
  "近似 MEGABYTES 的纯文本：每行 99 个字符 + 换行。"
  (let* ((line (make-string 99 :initial-element #\a))
         (count (* megabytes 10240)))
    (with-output-to-string (out)
      (dotimes (index count)
        (declare (ignore index))
        (write-string line out)
        (terpri out)))))

(defun single-line-text (characters)
  "没有换行的 CHARACTERS 个字母（病理输入：一行一个节点）。"
  (with-output-to-string (out)
    (dotimes (index characters out)
      (write-char (code-char (+ (char-code #\a) (mod index 26))) out))))

(defun build-chat (message-count)
  (let ((session (eikonal.chat:make-chat-session)))
    (dotimes (index message-count)
      (eikonal.chat:chat-append-message
       session
       (if (evenp index) :user :assistant)
       (format nil "message ~d with some body text so the projection has real work to do"
               index)
       :kind :text :final-p (oddp index)))
    session))

(defun measure (id thunk)
  "跑 THUNK，返回 (:id :ms :mb)；THUNK 的返回值忽略。"
  (let* ((start (now-ms))
         (before (rss-mb))
         (result (funcall thunk))
         (ms (- (now-ms) start))
         (after (rss-mb)))
    (declare (ignore result))
    (list :id id :ms ms :mb (and before after (max 0 (- after before))))))

(defun report-measurement (budgets measurement)
  (let* ((id (getf measurement :id))
         (item (scenario budgets id))
         (ms (getf measurement :ms))
         (mb (getf measurement :mb))
         (baseline-ms (getf item :baseline-ms))
         (limit-ms (getf item :limit-ms))
         (limit-mb (getf item :limit-mb))
         (slow (> ms (* 1.2 baseline-ms))))
    (format t "~&@@@ PERF ~a: ~,0fms~@[（+~,0fMB）~] 上限 ~dms~@[/~dMB~]~a~%"
            id ms mb limit-ms limit-mb
            (if slow "  !! 回归 > 20%" ""))
    (check (format nil "~a 在上限内（<~dms）" id limit-ms)
           (< ms limit-ms)
           (format nil "实测 ~,0fms（基线 ~dms）" ms baseline-ms))
    (when (and limit-mb (plusp limit-mb) mb)
      (check (format nil "~a 的内存增量在上限内（<~dMB）" id limit-mb)
             (< mb limit-mb)
             (format nil "实测 ~,0fMB（基线 ~dMB）" mb (getf item :baseline-mb))))))

(defun main ()
  (let* ((budgets (read-budgets))
         (measurements '()))
    (check "预算基线采样日期可读" (stringp (getf budgets :recorded)))
    ;; 1. 10MB 文本
    (push (measure :large-text
                   (lambda ()
                     (let ((document (eikonal.document:make-text-document
                                      (big-text 10))))
                       (eikonal.document:document-plain-text document)
                       (eikonal.document:document-node-count document))))
          measurements)
    ;; 2 + 3. 5000 条消息的投影与首次排版
    (let ((document nil)
          (session (build-chat 5000)))
      (push (measure :chat-5k
                     (lambda ()
                       (setf document (eikonal.chat:chat-session-document session))))
            measurements)
      (push (measure :typeset-viewport
                     (lambda ()
                       (eikonal.typesetting:typeset-document
                        document (eikonal.typesetting:make-fixed-metrics) :width 800)))
            measurements)
      ;; 4. 追加一条后重新取排版（document 原地同步 + typeset）
      (push (measure :incremental
                     (lambda ()
                       (eikonal.chat:chat-append-message session :assistant "one more message"
                                                         :kind :text :final-p t)
                       (eikonal.chat:chat-session-document session :document document)
                       (eikonal.typesetting:typeset-document
                        document (eikonal.typesetting:make-fixed-metrics) :width 800)))
            measurements))
    ;; 5. C2：1MB 单行（minified JSON/日志是这套设计的病理输入）
    (let ((text (single-line-text 1000000)))
      (push (measure :long-line-1mb
                     (lambda ()
                       (let ((document (eikonal.document:make-text-document text)))
                         (eikonal.document:document-plain-text document)
                         (eikonal.document:document-node-count document)
                         (eikonal.typesetting:typeset-document
                          document (eikonal.typesetting:make-fixed-metrics)
                          :width 800))))
            measurements))
    ;; 6. C2：20k 行文档上的单次 C-右（document-word-range 每次都取整篇纯文本）
    (let* ((text (with-output-to-string (out)
                   (dotimes (index 20000)
                     (format out "line ~d with some words~%" index))))
           (document (eikonal.document:make-text-document text)))
      (push (measure :word-motion-20k
                     (lambda ()
                       (eikonal.editor.base::document-word-range
                        document
                        (eikonal.document:make-document-position 0 0)
                        :forward)))
            measurements))
    (dolist (measurement (nreverse measurements))
      (report-measurement budgets measurement))))

(main)

(unless (report-audit :label "性能预算检查")
  (uiop:quit 1))
(format t "~&@@@ PERF-BUDGET-OK~%")
(finish-output)
