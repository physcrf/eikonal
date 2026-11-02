;;; 审计：document 写路径（目标 A，见 documentation/document-contract.md）。
;;;
;;;   sbcl --non-interactive --load check-document-write-paths.lisp
;;;
;;; 验三件事：
;;;   1. 只有 document-adapter 能直接写 Cluffer；其余 raw 写只出现在白名单文件，
;;;      且数量不超过上限（只减不增）；
;;;   2. adapter 实现 document-insert / -delete / -replace 三个写方法；
;;;   3. 命令边界确实包了 document 事务（静态检查 execute-frame-command）。
;;;
;;; 白名单不是「允许随便写」：新增一处必须同时改这里并写理由；P1/P4 只会把它减到 0
;;; （standard-buffer 的引导填充是唯一永久例外）。
(cl:in-package #:cl-user)

(load (merge-pathnames "audit-support.lisp" *load-truename*))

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
    ("code/gui/clim-esa/chat/chat-commands.lisp" 4
     "派生 transcript 重建：undo suppressed，不是用户正文；P1 复核"))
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

(unless (report-audit :label "document 写路径检查")
  (sb-ext:exit :code 1))
(format t "~&@@@ DOCUMENT-WRITE-PATHS-OK~%")
(finish-output)
