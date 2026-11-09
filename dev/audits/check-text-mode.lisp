;;; 审计：text-mode —— `.txt` 真的是纯文本 document。
;;;
;;;   * `.txt` / `.text` / 无后缀文件自动进 text-mode；
;;;   * 能力只有 :TEXT.EDIT / :SELECTION / :COPY，对象/块/结构操作被拒绝；
;;;   * codec 是纯文本 ↔ text-run + line-break；
;;;   * 打开 → 编辑 → 保存 → 重开 round-trip；
;;;   * 含对象的缓冲区进 text-mode 时只读 + 显式诊断，存盘被拒绝；
;;;   * 只读缓冲区不能写。
;;;
;;;   sbcl --non-interactive --load check-text-mode.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defparameter *dir*
  (merge-pathnames (format nil "eikonal-text-mode-~d/" (get-universal-time))
                   (uiop:temporary-directory)))

(ensure-directories-exist *dir*)

(defun make-buffer (&optional (text ""))
  (eikonal.base:make-text-buffer-from-string text))

(defun make-object-buffer (object)
  (let ((buffer (eikonal.base:make-text-buffer-from-string "a")))
    (eikonal.document:document-insert
     buffer (eikonal.document:document-end-position buffer)
     (list (eikonal.document:make-inline-object object)))
    (eikonal.document:document-insert
     buffer (eikonal.document:document-end-position buffer)
     (list (eikonal.document:make-text-run "b")))
    buffer))

(defun p (index &optional (offset 0))
  (eikonal.document:make-document-position index offset))

(defun r (start end)
  (eikonal.document:make-document-range start end))

(defun plain (document)
  (eikonal.document:document-plain-text document))

(defun text-of (buffer)
  (eikonal.base:buffer-text buffer))

(defun text-condition (thunk)
  (handler-case (progn (funcall thunk) nil)
    (eikonal.base:document-operation-not-allowed (condition) condition)))

;;; ---------------------------------------------------------------------------
;;; 1. 模式与文件类型
;;; ---------------------------------------------------------------------------

(check "text-mode 已登记" (not (null (eikonal.base:find-mode "text-mode"))))
(check ".txt 自动选 text-mode"
       (eq (eikonal.base:find-mode-for-pathname "/tmp/eikonal-audit-note.txt")
           eikonal.base:text-mode))
(check ".text 自动选 text-mode"
       (eq (eikonal.base:find-mode-for-pathname "/tmp/eikonal-audit-note.text")
           eikonal.base:text-mode))
(check "无后缀文件回落到 text-mode"
       (eq (eikonal.base:find-mode-for-pathname "/tmp/eikonal-audit-notes")
           eikonal.base:text-mode))
(check "开头点的文件也按无后缀处理"
       (eq (eikonal.base:find-mode-for-pathname "/tmp/.eikonal-audit-rc")
           eikonal.base:text-mode))
(check "未知后缀不回落（不把未知格式当纯文本）"
       (null (eikonal.base:find-mode-for-pathname
              "/tmp/eikonal-audit-note.unknownext")))

;;; ---------------------------------------------------------------------------
;;; 2. 能力：只有纯文本
;;; ---------------------------------------------------------------------------

(check "text-mode 能力是 :TEXT.EDIT / :SELECTION / :COPY"
       (equal (eikonal.base:mode-document-capabilities eikonal.base:text-mode)
              '(:text.edit :selection :copy)))
(check "text-mode 允许 :INSERT-TEXT"
       (eikonal.base:mode-allows-operation-p
        eikonal.base:text-mode :insert-text))
(check "text-mode 允许 :COPY / :SELECT"
       (and (eikonal.base:mode-allows-operation-p
             eikonal.base:text-mode :copy)
            (eikonal.base:mode-allows-operation-p
             eikonal.base:text-mode :select)))
(dolist (operation '(:insert-object :insert-link :insert-image :edit-object
                     :wrap-inline :unwrap-inline :set-heading :insert-list
                     :wrap-quote :insert-code-block :insert-table :edit-block))
  (check (format nil "text-mode 拒绝 ~a" operation)
         (not (eikonal.base:mode-allows-operation-p
               eikonal.base:text-mode operation))))
(check "text-mode 生成 text-mode 状态类"
       (eq (cl:class-name
            (class-of (eikonal.base:make-mode-state
                       eikonal.base:text-mode (make-buffer))))
           'eikonal.base:text-mode-state))

;;; ---------------------------------------------------------------------------
;;; 3. codec：纯文本 ↔ text-run + line-break
;;; ---------------------------------------------------------------------------

(let* ((source (format nil "ab~%cd"))
       (document (eikonal.base:mode-parse-document
                  eikonal.base:text-mode source))
       (kinds (mapcar #'eikonal.document:node-kind
                      (eikonal.document:document-nodes document))))
  (check "text-mode codec 解析成 text/line-break/text"
         (equal kinds '(:text :line-break :text)))
  (check "text-mode codec 序列化 round-trip"
         (string= source
                  (eikonal.base:mode-serialize-document
                   eikonal.base:text-mode document)))
  (let ((empty (eikonal.base:mode-parse-document eikonal.base:text-mode "")))
    (check "空文本解析成空 document"
           (zerop (eikonal.document:document-node-count empty)))
    (check "空 document 序列化成空串"
           (string= "" (eikonal.base:mode-serialize-document
                        eikonal.base:text-mode empty)))))

(let ((document (eikonal.document:make-simple-document
                 :nodes (list (eikonal.document:make-text-run "a")
                              (eikonal.document:make-inline-object 42)))))
  (check "text-mode 序列化含对象 document 时显式报错"
         (handler-case
             (progn
               (eikonal.base:mode-serialize-document
                eikonal.base:text-mode document)
               nil)
           (eikonal.base:text-document-has-objects () t))))

;;; ---------------------------------------------------------------------------
;;; 4. buffer session：编辑、撤销、backend
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode eikonal.base:text-mode)))
  (check "text-mode 的 buffer session 用 :BUFFER backend"
         (eq (eikonal.base:session-backend session) :buffer))
  (check "text-mode 的 session mode 是 text-mode"
         (eq (eikonal.base:session-mode session) eikonal.base:text-mode))
  (eikonal.base:session-edit session :insert-text
                             :range (r (p 0 1) (p 0 1))
                             :nodes "X")
  (check "session-edit 插入写回缓冲区" (string= (text-of buffer) "aXbc"))
  (eikonal.base:session-edit session :delete-text
                             :range (r (p 0 1) (p 0 2)))
  (check "session-edit 删除写回缓冲区" (string= (text-of buffer) "abc"))
  (check "session-undo 还原删除"
         (and (eikonal.base:session-undo session)
              (string= (text-of buffer) "aXbc")))
  (check "session-redo 重放删除"
         (and (eikonal.base:session-redo session)
              (string= (text-of buffer) "abc"))))

;;; ---------------------------------------------------------------------------
;;; 5. 对象 / 块 / 结构操作被拒绝且不改正文
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode eikonal.base:text-mode))
       (object (eikonal.document:make-inline-object 42))
       (condition
         (text-condition
          (lambda ()
            (eikonal.base:session-edit session :insert-text
                                       :range (r (p 0 1) (p 0 1))
                                       :nodes (list object))))))
  (check "text-mode 拒绝插入行内对象"
         (not (null condition)))
  (check "拒绝对象时能力是 :INLINE.OBJECT"
         (eq (eikonal.base:document-operation-not-allowed-capability condition)
             :inline.object))
  (check "拒绝对象后正文不变" (string= (text-of buffer) "abc"))
  (check "拒绝对象后没有撤销条目"
         (not (eikonal.document:document-undoable-p buffer))))

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode eikonal.base:text-mode))
       (block (eikonal.document:make-block
               :quote (list (eikonal.document:make-text-run "q"))))
       (condition
         (text-condition
          (lambda ()
            (eikonal.base:session-edit session :insert-text
                                       :range (r (p 0 0) (p 0 0))
                                       :nodes (list block))))))
  (check "text-mode 拒绝插入块"
         (not (null condition)))
  (check "拒绝块时能力是 :BLOCK.QUOTE"
         (eq (eikonal.base:document-operation-not-allowed-capability condition)
             :block.quote))
  (check "拒绝块后正文不变" (string= (text-of buffer) "abc")))

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode eikonal.base:text-mode))
       (condition
         (text-condition
          (lambda ()
            (eikonal.base:session-edit session :set-heading
                                       :range (r (p 0 0) (p 0 1)))))))
  (check "text-mode 拒绝结构操作 :SET-HEADING"
         (not (null condition)))
  (check "拒绝结构操作时能力是 :BLOCK.HEADING"
         (eq (eikonal.base:document-operation-not-allowed-capability condition)
             :block.heading)))

;;; ---------------------------------------------------------------------------
;;; 6. 打开 → 编辑 → 保存 → 重开 round-trip
;;; ---------------------------------------------------------------------------

(let* ((path (merge-pathnames "note.txt" *dir*)))
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create)
    (write-string (format nil "hello~%world~%") out))
  (let* ((object (eikonal.base:make-object path :kind :file))
         (buffer (eikonal.editor.base::make-file-buffer object nil)))
    (check ".txt 打开后自动设 text-mode"
           (eq (eikonal.base:buffer-mode buffer) eikonal.base:text-mode))
    (check "打开 .txt 后正文正确"
           (string= (text-of buffer) (format nil "hello~%world~%")))
    (let ((session (eikonal.base:make-buffer-document-session
                    buffer :mode eikonal.base:text-mode)))
      (eikonal.base:session-edit session :replace-text
                                 :range (r (p 0 0) (p 0 5))
                                 :nodes "HELLO")
      (check "编辑 .txt 正文" (string= (text-of buffer) (format nil "HELLO~%world~%")))
      (eikonal.editor.base::write-buffer-to-path buffer path)
      (check "保存 .txt 后不算有改动"
             (not (eikonal.base:buffer-modified-p buffer)))
      (let ((again (eikonal.base:make-text-buffer-from-string "")))
        (eikonal.editor.base::read-path-into-buffer again path)
        (check "保存后重读的正文一致"
               (string= (text-of buffer) (text-of again)))
        (check "重读的 .txt 仍是 text-mode"
               (let ((object (eikonal.base:make-object path :kind :file)))
                 (eq (eikonal.base:buffer-mode
                      (eikonal.editor.base::make-file-buffer object nil))
                     eikonal.base:text-mode)))))))

;;; 无后缀文件也按 text-mode 打开。
(let* ((path (merge-pathnames "notes" *dir*)))
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create)
    (write-string (format nil "plain~%") out))
  (let* ((object (eikonal.base:make-object path :kind :file))
         (buffer (eikonal.editor.base::make-file-buffer object nil)))
    (check "无后缀文件打开后设 text-mode"
           (eq (eikonal.base:buffer-mode buffer) eikonal.base:text-mode))))

;;; ---------------------------------------------------------------------------
;;; 7. 含对象的缓冲区：显式诊断、只读、存盘拒绝
;;; ---------------------------------------------------------------------------

(let* ((object (eikonal.document:make-inline-object 42))
       (buffer (make-object-buffer object)))
  (let ((messages '()))
    (let ((eikonal.base:*mode-error-reporter*
            (lambda (control &rest arguments)
              (push (apply #'format nil control arguments) messages))))
      (eikonal.editor.base:set-buffer-mode buffer eikonal.base:text-mode nil))
    (check "含对象的缓冲区进 text-mode 后被设为只读"
           (eikonal.base:buffer-read-only-p buffer))
    (check "含对象的缓冲区进 text-mode 时有显式诊断"
           (plusp (length messages))
           (format nil "~s" messages)))
  (let ((path (merge-pathnames "bad.txt" *dir*)))
    (check "含对象的 text-mode 存盘被拒绝"
           (handler-case
               (progn
                 (eikonal.editor.base::write-buffer-to-path buffer path)
                 nil)
             (eikonal.base:text-document-has-objects () t)))
    (check "存盘被拒绝后没有写出文件" (not (probe-file path))))
  (eikonal.editor.base:set-buffer-mode buffer nil nil)
  (check "离开 text-mode 撤掉它设的只读"
         (not (eikonal.base:buffer-read-only-p buffer))))

;;; ---------------------------------------------------------------------------
;;; 8. 只读缓冲区不能写
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode eikonal.base:text-mode)))
  (setf (eikonal.base:buffer-read-only-p buffer) t)
  (check "只读缓冲区上的 session-edit 报错"
         (handler-case
             (progn
               (eikonal.base:session-edit session :insert-text
                                          :range (r (p 0 0) (p 0 0))
                                          :nodes "X")
               nil)
           (error () t)))
  (check "只读拒绝后正文不变" (string= (text-of buffer) "abc"))
  (check "只读拒绝后没有撤销条目"
         (not (eikonal.document:document-undoable-p buffer))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(report-audit :label "text-mode 检查")
(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(if (zerop *failures*)
    (progn (format t "~&@@@ TEXT-MODE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TEXT-MODE-FAILED~%") (uiop:quit 1)))
