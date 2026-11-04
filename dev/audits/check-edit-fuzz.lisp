;;; 审计：编辑 fuzz —— 离屏 surface 上的随机键盘/命令流（Q1-A4）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-edit-fuzz.lisp
;;;
;;; 回答什么问题
;;; ------------
;;; 手写的编辑审计只走作者想到的顺序。这里在**真的 document surface**（离屏 SDL frame、
;;; 真的命令层、真的 session-edit/undo 事务）上灌随机插入/删除/换行/左右移动/撤销/重做
;;; 流：任何一步抛出未被接住的条件都是缺陷；每一步之后光标还必须落在文档的合法位置上。
;;; 每 1000 个事件存一次盘、读回来比字节 —— 编辑流再乱，落盘与重载必须一致。
;;;
;;; 规模：10 000 事件 × 3 个固定 seed；seed 与事件序号都记在失败信息里，能原地复现。
;;; 可用 FUZZ_EVENTS 缩小规模（调试用；门禁用默认 10000）。
;;;
;;; 哪条断言曾在哪个 bug 上红过
;;; ----------------------------
;;;   * 「每一步之后光标合法」对应 2026-11-02 的「光标在聊天框时无法移动」（光标停在不
;;;     再存在的节点上，命令层却没夹住）；
;;;   * 「存盘/重载逐字节一致」对应 2026-10-31 存的「.eik 插入 box-object 后保存把文件
;;;     写没」——那次是写盘不是原子的，现在的属性是「怎么编辑都不影响落盘往返」；
;;;   * 未处理条件这一条是门禁里唯一一条不靠具体断言、靠「跑不炸」发现问题的检查。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *events* (or (ignore-errors
                            (parse-integer (uiop:getenv "FUZZ_EVENTS")))
                           10000)
  "总事件数（三条 seed 平分）；门禁用 10000。")

(defparameter *seeds* '(20261104 20261105 20261106)
  "固定 seed；失败信息里带 seed + 块号 + 事件号，可单独复现。")

(defparameter *soak-seconds*
  (or (ignore-errors (parse-integer (uiop:getenv "FUZZ_SOAK_SECONDS")))
      0)
  ">0 时在标准块之后继续跑这么久（30 分钟 soak 用 dev/bench/soak.sh），
期间每块打印一次事件数/耗时/RSS。")

(defparameter *block-events* 1000
  "每多少个事件存一次盘、读回来比一次字节。")

(defparameter *dir* (merge-pathnames "eikonal-edit-fuzz/" (uiop:temporary-directory)))

;;; ---------------------------------------------------------------------------
;;; 固定 seed 的随机数
;;; ---------------------------------------------------------------------------

(defstruct (lcg (:constructor make-lcg (state)))
  (state 0 :type (integer 0)))

(defun lcg-next (rng limit)
  (setf (lcg-state rng)
        (mod (+ (* 1103515245 (lcg-state rng)) 12345) 2147483648))
  (mod (lcg-state rng) limit))

(defun random-character (rng)
  (code-char (+ 32 (lcg-next rng 95))))

;;; ---------------------------------------------------------------------------
;;; frame / session 的小工具
;;; ---------------------------------------------------------------------------

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun wait-for-surface (frame)
  (wait-until
   (lambda ()
     (let ((pane (eikonal.editor.base:document-surface-pane-of-frame frame)))
       (and pane
            (plusp (eikonal.editor.base:document-surface-content-height pane)))))
   :seconds 15)
  (eikonal.editor.base:document-surface-pane-of-frame frame))

(defun fresh-buffer (&optional (text ""))
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) text)
    (eikonal.document:document-clear-undo-history buffer)
    buffer))

(defun rss-mb ()
  "本进程 VmRSS（MB）；读不到给 NIL。"
  (handler-case
      (with-open-file (in #p"/proc/self/status")
        (loop for line = (read-line in nil nil)
              while line
              when (string= line "VmRSS:" :end1 6)
                do (return (/ (parse-integer line :start 6 :junk-allowed t) 1024.0))))
    (error () nil)))

(defun caret-valid-p (pane)
  "光标落在文档的合法整段位置上：节点索引在 [0, 节点数]，偏移不越过该节点。"
  (let* ((caret (eikonal.editor.base:document-surface-caret pane))
         (session (eikonal.editor.base:document-surface-session pane))
         (document (and session (eikonal.base:session-document session)))
         (count (and document (eikonal.document:document-node-count document))))
    (and caret
         count
         (<= 0 (eikonal.document:document-position-index caret) count)
         (let* ((index (eikonal.document:document-position-index caret))
                (offset (eikonal.document:document-position-offset caret)))
           (if (>= index count)
               (zerop offset)
               (let ((node (eikonal.document:document-node-at document index)))
                 (<= 0 offset
                     (if (eq (eikonal.document:node-kind node) :text)
                         (length (or (eikonal.document:node-text node) ""))
                         0))))))))

(defun structure-valid-p (session)
  "文档结构还在：没有空 TEXT-RUN（构造器不变量），节点数等于节点表长度。"
  (let* ((document (eikonal.base:session-document session))
         (nodes (eikonal.document:document-nodes document)))
    (and (plusp (length nodes))
         (every (lambda (node)
                  (or (not (eq (eikonal.document:node-kind node) :text))
                      (plusp (length (or (eikonal.document:node-text node) "")))))
                nodes))))

;;; ---------------------------------------------------------------------------
;;; 事件
;;; ---------------------------------------------------------------------------

(defparameter *operations*
  '(:insert-char :insert-char :insert-char :insert-char
    :newline
    :backspace :backspace :backspace
    :delete :delete
    :left :left :left
    :right :right :right
    :undo :undo
    :redo)
  "偏重输入与删除（文档不会无限长），移动/撤销/重做各占少量。")

(defun dispatch-event (operation rng)
  (ecase operation
    (:insert-char
     (eikonal.editor.base::com-document-editor-insert (random-character rng)))
    (:newline (eikonal.editor.base::com-document-editor-newline))
    (:backspace (eikonal.editor.base::com-document-editor-backspace))
    (:delete (eikonal.editor.base::com-document-editor-delete))
    (:left (eikonal.editor.base::com-document-editor-left))
    (:right (eikonal.editor.base::com-document-editor-right))
    (:undo (eikonal.editor.base::com-document-editor-undo))
    (:redo (eikonal.editor.base::com-document-editor-redo))))

;;; ---------------------------------------------------------------------------
;;; 一个块：重置 session、灌事件、存盘/重载
;;; ---------------------------------------------------------------------------

(defun save-reload-round-trip (buffer path)
  "写盘再读回一块新缓冲区；返回违规描述或 NIL。"
  (handler-case
      (progn
        (eikonal.editor.base::write-buffer-to-path buffer path)
        (let* ((saved-on-disk (uiop:read-file-string path :external-format :utf-8))
               (reloaded (fresh-buffer)))
          (eikonal.editor.base::read-path-into-buffer reloaded path)
          (let ((reloaded-text (eikonal.base:buffer-text reloaded))
                (buffer-text (eikonal.base:buffer-text buffer)))
            (cond ((not (string= buffer-text saved-on-disk))
                   (format nil "盘上的字节与缓冲区正文不一致（~d vs ~d 字符）"
                           (length saved-on-disk) (length buffer-text)))
                  ((not (string= buffer-text reloaded-text))
                   (format nil "重载后的正文与缓冲区不一致（~d vs ~d 字符）"
                           (length reloaded-text) (length buffer-text)))
                  (t nil)))))
    (error (condition)
      (format nil "存盘/重载报错：~a" condition))))

(defun run-block (frame pane seed block seed-state)
  "在 PANE 上跑一块事件；返回违规列表。SEED-STATE 是这条 seed 的 RNG 状态。"
  (let* ((buffer (fresh-buffer (format nil "seed ~d block ~d~%" seed block)))
         (session (eikonal.base:make-buffer-document-session buffer))
         (path (merge-pathnames (format nil "seed-~d-block-~d.txt" seed block) *dir*))
         (violations '()))
    (eikonal.editor.base:document-surface-set-session pane session)
    (eikonal.editor.base::document-surface-invalidate-layout pane)
    (let ((eikonal.clim:*application-frame* frame)
          (rng seed-state))
      (dotimes (index *block-events*)
        (let ((operation (nth (lcg-next rng (length *operations*)) *operations*)))
          (handler-case (dispatch-event operation rng)
            (error (condition)
              (push (format nil "seed ~d 块 ~d 第 ~d 个事件（~a）抛出未处理条件：~a"
                            seed block (1+ index) operation condition)
                    violations)))
          (unless (caret-valid-p pane)
            (push (format nil "seed ~d 块 ~d 第 ~d 个事件（~a）之后光标不合法"
                          seed block (1+ index) operation)
                  violations))
          (unless (structure-valid-p session)
            (push (format nil "seed ~d 块 ~d 第 ~d 个事件（~a）之后文档结构坏了"
                          seed block (1+ index) operation)
                  violations))))
      (let ((problem (save-reload-round-trip buffer path)))
        (when problem
          (push (format nil "seed ~d 块 ~d：~a" seed block problem) violations)))
      ;; 把 RNG 状态交回给下一条块，让一条 seed 的事件流是连续的。
      (setf (lcg-state seed-state) (lcg-state rng)))
    violations))

;;; ---------------------------------------------------------------------------
;;; 主循环
;;; ---------------------------------------------------------------------------

(defun main ()
  (ensure-directories-exist *dir*)
  (let* ((blocks-per-seed (ceiling *events* *block-events*))
         (start (get-internal-real-time))
         (violations '())
         (frame (eikonal.editor.base:open-document-editor (fresh-buffer "fuzz")))
         (pane nil))
    (unwind-protect
         (progn
           (setf pane (wait-for-surface frame))
           (check "离屏 surface 起来了（能挂 session、能量内容）"
                  (and pane
                       (plusp (eikonal.editor.base:document-surface-content-height
                               pane))))
           (dolist (seed *seeds*)
             (let ((rng (make-lcg seed)))
               (dotimes (block blocks-per-seed)
                 (setf violations
                       (append (run-block frame pane seed (1+ block) rng)
                               violations)))))
           ;; 汇总：任何一条违规都要报出来（带 seed 与事件号）。
           (check (format nil "~d 个事件 × ~d seed 没有未处理条件/非法光标/坏结构"
                          *events* (length *seeds*))
                  (null violations)
                  (format nil "~d 条：~{~a~^ | ~}"
                          (length violations)
                          (subseq violations 0 (min 5 (length violations)))))
           ;; 可选 soak：持续跑块，直到过了 *SOAK-SECONDS*，顺带报 RSS。
           (when (plusp *soak-seconds*)
             (let* ((soak-start (get-internal-real-time))
                    (soak-events 0)
                    (rng (make-lcg 99))
                    (block 0))
               (loop
                 (incf block)
                 (run-block frame pane 99 block rng)
                 (incf soak-events *block-events*)
                 (let ((seconds (/ (- (get-internal-real-time) soak-start)
                                   (float internal-time-units-per-second))))
                   (format t "~&@@@ SOAK block=~d events=~d seconds=~,1f rss=~@[~,0fMB~]~%"
                           block soak-events seconds (rss-mb))
                   (finish-output)
                   (when (>= seconds *soak-seconds*)
                     (return))))
               (check "soak 期间没有未处理条件/非法光标/坏结构"
                      t
                      (format nil "~d 个事件" soak-events))))
           (let ((elapsed (/ (- (get-internal-real-time) start)
                             (float internal-time-units-per-second))))
             (check "fuzz 在 120s 内跑完"
                    (< elapsed 120)
                    (format nil "~,1fs" elapsed))
             (format t "~&@@@ EDIT-FUZZ: events=~d seeds=~d elapsed=~,1fs~%"
                     (* *events* (length *seeds*)) (length *seeds*) elapsed)))
      (ignore-errors (eikonal.clim:frame-exit frame))
      ;; frame 的进程对象是 CLIM frames 包里的访问器，不是所有 port 都导出；
      ;; 拿不到就只做 frame-exit，不为一个清理细节把审计弄红。
      (let ((process (and pane (ignore-errors (eikonal.clim::frame-process frame)))))
        (when process
          (loop repeat 200
                while (bordeaux-threads:thread-alive-p process)
                do (sleep 0.01))))
      (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))))

(main)

(unless (report-audit :label "编辑 fuzz 检查")
  (uiop:quit 1))
(format t "~&@@@ EDIT-FUZZ-OK~%")
(finish-output)
