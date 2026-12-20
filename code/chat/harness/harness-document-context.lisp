;;; HARNESS-DOCUMENT-CONTEXT --- EM2 P0: 当前文档页的上下文段。
;;;
;;; 产品用户打开 `.md` / `.eikon` 时，模型每回合需要知道「当前是哪一页、source 还是
;;; document 模式、有没有未保存改动、选区在哪、光标在哪个块」。`app:eikonal-surface`
;;; 已经给页面名/路径/未保存和 UI 摘要，但没有模式（source vs document）、revision、
;;; 选区和块；这一段只补这些，不进 dev/仓库状态。
;;;
;;; 只有当前页是 `.md` / `.markdown` / `.eikon`（或 tree document）时才出现，其它
;;; 缓冲区（`.lisp` 等）保持原样，不增加 token。按 (agent, turn) 缓存，同回合后续
;;; 步骤复用；selection / node-at-point 是 frame-local 查询，各 1s 超时。
(cl:in-package #:eikonal.chat.harness)

(defparameter +document-context-section+ "eikonal:document-context")
(defparameter +document-context-max-chars+ 600
  "上下文段上限；超长按整行截断。")
(defparameter +document-context-node-text-limit+ 80
  "光标所在块正文的截断长度。")

(defvar *document-context-cache* (make-hash-table :test #'eq :weakness :key)
  "agent -> (:turn TURN :text TEXT)。")

(defvar *document-context-lock* (bt:make-lock "eikonal document context"))

(defparameter +document-page-types+
  '("md" "markdown" "eikon")
  "按扩展名认作文档页的类型。")

(defun %document-page-type (row)
  (let ((path (getf row :path)))
    (and path
         (string-downcase (or (pathname-type (pathname path)) "")))))

(defun %document-row-p (row)
  (and row
       (or (eq (getf row :kind) :document)
           (member (%document-page-type row) +document-page-types+ :test #'string=))))

(defun %document-row-mode (row)
  (if (eq (getf row :kind) :document) "document" "source"))

(defun %document-query (session op)
  "在 SESSION 上查一个 frame-local op；没有 bridge/超时/出错都回 NIL。"
  (when session
    (handler-case
        (sb-ext:with-timeout 1.0
          (chat:editor-query op '() session))
      (condition () nil))))

(defun %document-context-text (value limit)
  "VALUE 的单行截断（压掉换行），空值 NIL。"
  (let* ((raw (and value (princ-to-string value)))
         (value (and raw
                     (string-trim '(#\Space #\Tab #\Newline #\Return)
                                  (substitute #\Space #\Newline
                                              (substitute #\Space #\Return raw))))))
    (when (and value (plusp (length value)))
      (if (> (length value) limit)
          (concatenate 'string (subseq value 0 limit) "…")
          value))))

(defun %document-context-format (doc selection node)
  "把当前文档行、选区与光标节点拼成一段；DOC 的 :KIND 决定 source/document。"
  (let* ((name (or (getf doc :name) "?"))
         (mode (%document-row-mode doc))
         (revision (getf doc :revision))
         (modified (getf doc :modified))
         (selection (getf selection :selection))
         (block (getf node :kind))
         (text (%document-context-text (getf node :text)
                                       +document-context-node-text-limit+)))
    (with-output-to-string (out)
      (format out "Document: ~a [~a]~@[ rev ~a~]~:[~; (unsaved)~]~%"
              name mode revision modified)
      (when (and selection (= 2 (length selection)))
        (let ((start (first selection))
              (end (second selection)))
          (when (and (listp start) (listp end))
            (format out "Selection: (~a:~a)-(~a:~a)~%"
                    (or (first start) "?") (or (second start) "?")
                    (or (first end) "?") (or (second end) "?")))))
      (when (and block (plusp (length (princ-to-string block))))
        (format out "Caret block: ~a~@[ — ~s~]~%"
                block text)))))

(defun %document-context-bounded (text)
  (if (or (null text) (<= (length text) +document-context-max-chars+))
      text
      (let* ((cut (subseq text 0 +document-context-max-chars+))
             (newline (position #\Newline cut :from-end t)))
        (concatenate 'string
                     (if newline (subseq cut 0 newline) cut)
                     (string #\Newline) "[truncated]"))))

(defun document-context-text (context)
  "当前文档页的上下文；不是文档页/NIL 时返回 \"\"，绝不抛错。

只有当前页是 `.md`/`.eikon` 或 tree document 时才装配；按 (agent, turn) 缓存。
"
  (handler-case
      (let* ((agent (getf context :agent))
             (turn (getf context :turn))
             (key (and agent turn)))
        (when key
          (bt:with-lock-held (*document-context-lock*)
            (let ((cached (gethash agent *document-context-cache*)))
              (when (and cached (equal (getf cached :turn) turn))
                (return-from document-context-text (getf cached :text))))))
        ; swallow-ok: 文档上下文 provider 是可选上下文；失败回落为空
        (let* ((session (and agent (ignore-errors (chat-session-of-agent agent))))
               ; swallow-ok: 文档上下文 provider 是可选上下文；失败回落为空
               (page (and session (ignore-errors (chat:editor-current-page session))))
               ; swallow-ok: 文档上下文 provider 是可选上下文；失败回落为空
               (buffer (and session (ignore-errors (chat:editor-current-buffer session))))
               (doc (cond
                      ((and page (eq (getf page :kind) :document)) page)
                      ((and buffer (%document-row-p buffer)) buffer)
                      ((and page (%document-row-p page)) page))))
          (let ((text
                  (if doc
                      (%document-context-bounded
                       (%document-context-format
                        doc
                        (%document-query session :selection)
                        (%document-query session :node-at-point)))
                      "")))
            (when key
              (bt:with-lock-held (*document-context-lock*)
                (setf (gethash agent *document-context-cache*)
                      (list :turn turn :text text))))
            text)))
    (condition () "")))
