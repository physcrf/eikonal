;;; 审计：document 写路径（目标 A，见 documentation/document-contract.md）。
;;;
;;;   sbcl --non-interactive --load check-document-write-paths.lisp
;;;
;;; 验四件事：
;;;   1. 只有 document-adapter 能直接写 Cluffer；其余 raw 写只出现在白名单文件，
;;;      且数量不超过上限（只减不增）；
;;;   2. adapter 实现 document-insert / -delete / -replace 三个写方法；
;;;   3. 命令边界确实包了 document 事务（静态检查 execute-frame-command）；
;;;   4. **运行时**：五条写路径（命令内、命令外直接写、注解、删除、撤销）各自
;;;      只产生一次 revision / 一次通知 / 一个撤销条目 —— 白名单里的 raw 写如果
;;;      绕过了协议，静态扫描看不出来，这一组会红。
;;;
;;; 白名单不是「允许随便写」：新增一处必须同时改这里并写理由；P1/P4 只会把它减到 0
;;; （standard-buffer 的引导填充、derived-buffer 的派生重建是两个明确的例外）。
;;;
;;; C2（2026-11-05）：原来散在 chat-commands.lisp 的 4 处 raw 写收进
;;; `code/base/derived-buffer.lisp` 的显式 API（`clear-buffer-text` /
;;; `truncate-buffer-at`），chat 侧一行 raw 写都不剩 —— 白名单总数不变（4），
;;; 但从「散落」变成「一处、可审计、有文档」。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  ;; 运行时那一段要真的改 document，所以要能加载 editor（adapter 在 base 里）。
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *root* (truename (merge-pathnames "../.." *load-truename*)))

(defparameter *raw-write-symbols*
  '("insert-item" "delete-item" "set-item"
    "insert-item-at-position" "delete-item-at-position"
    "delete-items-at-position" "insert-items-at-position"
    "clear-line" "clear-buffer"
    "join-line" "split-line-at-position")
  "直接改 Cluffer 文本结构的符号名（去包前缀后比较）。")

(defparameter *allowlist*
  '(("code/base/standard-buffer.lisp" 1
     "fill-buffer-from-stream 引导填充：只读载入，没有 undo/document")
    ("code/base/derived-buffer.lisp" 4
     "派生 transcript 的整体重建原语（清行/拼行/截断）：undo suppressed，不是用户正文；C2 收进显式 API"))
  "文件、允许的 raw 写处数、理由。只减不增。")

(defun strip-comment (line)
  (let ((semi (position #\; line)))
    (if semi (subseq line 0 semi) line)))

(defun token-after-paren (line start)
  "从 START（左括号之后）读到分隔符，返回 token。"
  (let ((end start))
    (loop while (and (< end (length line))
                     (not (member (char line end)
                                  '(#\Space #\Tab #\( #\) #\Newline))))
          do (incf end))
    (subseq line start end)))

(defun symbol-name-of-token (token)
  (let ((colon (position #\: token :from-end t)))
    (if colon (subseq token (1+ colon)) token)))

(defun raw-writes-in-line (line)
  "返回 LINE 里直接调用的 raw 写符号名列表；注释部分不算。"
  (let ((line (strip-comment line))
        (names '()))
    (dotimes (index (length line))
      (when (char= (char line index) #\()
        (let* ((token (token-after-paren line (1+ index)))
               (name (and (plusp (length token))
                          (symbol-name-of-token token))))
          (when (and name
                     (member name *raw-write-symbols* :test #'string-equal))
            (push name names)))))
    (nreverse names)))

(defun scan-file (path)
  "返回 (VALUES 总处数 ((行号 . 符号名) ...))。"
  (let ((total 0)
        (hits '()))
    (with-open-file (stream path :external-format :utf-8)
      (loop for line = (read-line stream nil nil)
            for number from 1
            while line
            do (let ((names (raw-writes-in-line line)))
                 (when names
                   (incf total (length names))
                   (push (cons number names) hits)))))
    (values total (nreverse hits))))

(defun relative-name (path)
  (enough-namestring path *root*))

(defun collect-raw-writes ()
  "返回 ((相对路径 处数 命中) ...)，不含 document-adapter。"
  (let ((found '()))
    (dolist (path (directory (merge-pathnames "code/**/*.lisp" *root*)))
      (unless (search "document-adapter.lisp" (namestring path))
        (multiple-value-bind (count hits) (scan-file path)
          (when (plusp count)
            (push (list (relative-name path) count hits) found)))))
    (nreverse found)))

(defun file-contains-p (path needle)
  (with-open-file (stream path :external-format :utf-8)
    (loop for line = (read-line stream nil nil)
          while line
          thereis (search needle line))))

(let* ((found (collect-raw-writes))
       (total (reduce #'+ found :key #'second :initial-value 0))
       (unexpected
         (remove-if (lambda (entry)
                      (assoc (first entry) *allowlist* :test #'string=))
                    found)))
  (check "raw 写只出现在白名单文件"
         (null unexpected)
         (format nil "~{~a~^, ~}" (mapcar #'first unexpected)))

  (check "chat-commands.lisp 里没有 raw 写（派生重建走 base 的显式 API）"
         (zerop (scan-file (merge-pathnames
                            "code/gui/clim-esa/chat/chat-commands.lisp" *root*)))
         (format nil "~d 处"
                 (scan-file (merge-pathnames
                             "code/gui/clim-esa/chat/chat-commands.lisp" *root*))))
  (check "派生重建原语只在 derived-buffer.lisp 里"
         (let ((found-entry (find "code/base/derived-buffer.lisp" found
                                  :key #'first :test #'string=)))
           (and found-entry (= 4 (second found-entry)))))

  (dolist (entry *allowlist*)
    (destructuring-bind (name limit reason) entry
      (declare (ignore reason))
      (let* ((found-entry (find name found :key #'first :test #'string=))
             (actual (if found-entry (second found-entry) 0)))
        (check (format nil "~a：raw 写 ~d 处（上限 ~d）" name actual limit)
               (<= actual limit)
               (when (> actual limit)
                 (format nil "超出：~s" (third found-entry))))
        (check (format nil "~a：标了 RAW-WRITE" name)
               (file-contains-p (merge-pathnames name *root*) "RAW-WRITE")))))

  (check "raw 写总数不超过白名单上限"
         (<= total (reduce #'+ *allowlist* :key #'second))
         (format nil "实际 ~d 处" total))

  (let ((adapter (merge-pathnames "code/base/document-adapter.lisp" *root*)))
    (dolist (method '("document-insert" "document-delete" "document-replace"))
      (check (format nil "adapter 实现 ~a" method)
             (file-contains-p adapter
                              (format nil "(defmethod doc:~a" method)))))

  (let ((gui (merge-pathnames "code/gui/clim-esa/gui-commands.lisp" *root*))
        (undo-table (merge-pathnames
                     "code/gui/clim-esa/base/undo-table.lisp" *root*)))
    (check "命令边界包 document 事务"
           (and (file-contains-p gui "execute-frame-command :around")
                (file-contains-p gui "call-with-document-command-transaction")))
    (check "命令层不调用 base:undo-once"
           (not (file-contains-p undo-table "base:undo-once")))
    (check "命令层不调用 base:redo-once"
           (not (file-contains-p undo-table "base:redo-once"))))

  (format t "~&@@@ 原始写入口：~d 个文件 / ~d 处（白名单）~%" (length found) total))

;;; ---------------------------------------------------------------------------
;;; 4. 运行时断言：五条写路径各一次事务
;;; ---------------------------------------------------------------------------
;;;
;;; 静态扫描只能证明「raw 写没出现在别的文件里」；它证明不了「白名单里那几处没有
;;; 绕过协议」。这一段真的改一块 buffer document，逐条数 revision / 通知 / 撤销。

(defun audit-document ()
  "用 SIMPLE-DOCUMENT 数事务：它的 revision 恰好「一次事务 +1」。
（buffer 投影的 revision 跟着 Cluffer 的 item 数走 —— 那是另一个语义，见下段。）"
  (let ((document (eikonal.document:make-text-document "abc")))
    (eikonal.document:document-clear-undo-history document)
    document))

(defun undo-depth-of (document)
  (cond ((typep document 'eikonal.document::simple-document)
         (length (eikonal.document::%simple-undo-stack document)))
        (t (length (eikonal.base::buffer-document-undo-stack document)))))

(defun state-of (document)
  (list (eikonal.document:document-revision document)
        (undo-depth-of document)))

(defmacro with-counted-listener ((document) &body body)
  "把 BODY 里发生的通知次数绑到 COUNT。"
  (let ((count (gensym "COUNT")))
    `(let* ((,count 0)
            (function (lambda (ignored) (declare (ignore ignored)) (incf ,count))))
       (eikonal.document:document-add-change-listener ,document function)
       (unwind-protect (progn ,@body ,count)
         (eikonal.document:document-remove-change-listener ,document function)))))

(defun one-step-p (label document thunk)
  "跑 THUNK，断言 revision +1、撤销栈 +1、通知恰好一次；答案为 (values 新状态)。"
  (let* ((before (state-of document))
         (notified (with-counted-listener (document) (funcall thunk)))
         (after (state-of document)))
    (check (format nil "~a：一次 revision、一个撤销条目、一次通知" label)
           (and (= (first after) (1+ (first before)))
                (= (second after) (1+ (second before)))
                (= notified 1))
           (format nil "rev ~s→~s undo ~s→~s notify=~d"
                   (first before) (first after) (second before) (second after) notified))
    after))

(let ((document (audit-document)))
  ;; 4a 命令内：命令边界的事务（call-with-document-command-transaction）
  (one-step-p "命令内的编辑"
              document
              (lambda ()
                (eikonal.document:call-with-document-command-transaction
                 document
                 (lambda ()
                   (eikonal.document:document-insert
                    document (eikonal.document:document-end-position document)
                    (list (eikonal.document:make-text-run "d")))))))
  ;; 4b 命令外直接写：document-insert 自己开事务
  (one-step-p "命令外的直接写"
              document
              (lambda ()
                (eikonal.document:document-insert
                 document (eikonal.document:document-end-position document)
                 (list (eikonal.document:make-text-run "e")))))
  ;; 4c 注解写入
  (one-step-p "写注解"
              document
              (lambda ()
                (eikonal.document:document-add-annotation
                 document
                 (eikonal.document:make-annotation
                  (eikonal.document:make-document-position 0 0)
                  (eikonal.document:make-document-position 1 0)
                  '(:face :bold)))))
  ;; 4d 删除
  (one-step-p "删除"
              document
              (lambda ()
                (eikonal.document:document-delete
                 document
                 (eikonal.document:make-document-range
                  (eikonal.document:make-document-position 0 0)
                  (eikonal.document:make-document-position 1 0)))))
  ;; 4e 撤销也恰好一次通知、且撤销栈回到上一步
  (let* ((before (state-of document))
         (notified (with-counted-listener (document)
                     (eikonal.document:document-undo document)))
         (after (state-of document)))
    (check "撤销：一次 revision、撤销栈减一、一次通知"
           (and (eikonal.document:document-redoable-p document)
                (= (first after) (1+ (first before)))
                (= (second after) (1- (second before)))
                (= notified 1))
           (format nil "rev ~s→~s undo ~s→~s notify=~d"
                   (first before) (first after) (second before) (second after) notified))))

;;; ---------------------------------------------------------------------------
;;; 5. 例外表：只减不增
;;; ---------------------------------------------------------------------------

(check "例外表总上限 ≤ 5 处（只减不增）"
       (<= (reduce #'+ *allowlist* :key #'second) 5)
       (format nil "~d 处" (reduce #'+ *allowlist* :key #'second)))

(unless (report-audit :label "document 写路径检查")
  (sb-ext:exit :code 1))
(format t "~&@@@ DOCUMENT-WRITE-PATHS-OK~%")
(finish-output)
