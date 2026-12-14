;;; 自 HARNESS.LISP 拆出：编辑器工具注册。
;;; 文件头、档位与装树入口见 HARNESS-BACKEND.LISP。
(cl:in-package #:eikonal.chat.harness)

;;; ---------------------------------------------------------------------------
;;; EDITOR-EDIT：JSON ops -> Lisp ops，结果 plist -> 单字符串
;;; ---------------------------------------------------------------------------

(defun %editor-edit-int (value key)
  (unless (and (realp value) (= value (round value)))
    (error "INVALID_RANGE: ~a 必须是整数。" key))
  (round value))
(defun %editor-edit-position (value key)
  (unless (and (vectorp value) (= 2 (length value))
               (every (lambda (number)
                        (and (realp number) (= number (round number))))
                      value))
    (error "INVALID_RANGE: ~a 必须是 [index, offset]。" key))
  (list (round (aref value 0)) (round (aref value 1))))

(defun %editor-edit-op (raw)
  (let* ((kind-value (nth-value 0 (%platform-arg-value raw "op")))
         (kind (and (stringp kind-value)
                    (intern (string-upcase kind-value) :keyword))))
    (cond
      ((eq kind :replace)
       (list :op :replace
             :start (%editor-edit-position
                     (nth-value 0 (%platform-arg-value raw "start")) "start")
             :end (%editor-edit-position
                   (nth-value 0 (%platform-arg-value raw "end")) "end")
             :text (or (nth-value 0 (%platform-arg-value raw "text")) "")))
      ((eq kind :insert)
       (list :op :insert
             :at (%editor-edit-position
                  (nth-value 0 (%platform-arg-value raw "at")) "at")
             :text (or (nth-value 0 (%platform-arg-value raw "text")) "")))
      ((eq kind :delete)
       (list :op :delete
             :start (%editor-edit-position
                     (nth-value 0 (%platform-arg-value raw "start")) "start")
             :end (%editor-edit-position
                   (nth-value 0 (%platform-arg-value raw "end")) "end")))
      ((eq kind :replace_text)
       (let ((occurrence (nth-value 0 (%platform-arg-value raw "occurrence"))))
         (list :op :replace_text
               :old (or (nth-value 0 (%platform-arg-value raw "old")) "")
               :new (or (nth-value 0 (%platform-arg-value raw "new")) "")
               :occurrence (if (null occurrence)
                               1
                               (%editor-edit-int occurrence "occurrence")))))
      (t
       (error "INVALID_RANGE: 未知的 op ~s。" kind-value)))))

(defun %editor-edit-ops (value)
  (unless (and (vectorp value) (plusp (length value)))
    (error "INVALID_RANGE: ops 必须是非空数组。"))
  (loop for raw across value
        collect (%editor-edit-op raw)))

(defun %editor-position-text (position)
  (if (and (listp position) (= 2 (length position)))
      (format nil "~a:~a" (first position) (second position))
      (format nil "~s" position)))

(defun %editor-edit-op-line (op)
  (let ((kind (getf op :kind))
        (start (getf op :start))
        (end (getf op :end))
        (text (getf op :text)))
    (case kind
      (:replace
       (format nil "replace ~a-~a → ~s"
               (%editor-position-text start)
               (%editor-position-text end)
               text))
      (:insert
       (format nil "insert ~a → ~s" (%editor-position-text start) text))
      (:delete
       (format nil "delete ~a-~a"
               (%editor-position-text start)
               (%editor-position-text end)))
      (:replace_text
       (format nil "replace_text ~s → ~s（occurrence ~a）"
               (getf op :old) (getf op :new) (getf op :occurrence)))
      (t (format nil "~a ~s" kind op)))))

(defun %editor-edit-result-text (result)
  (cond
    ((stringp result) result)
    ((null result) "编辑完成。")
    (t
     (let ((ops (getf result :ops)))
       (with-output-to-string (out)
         (format out "~a：~a 条 op 已应用（revision ~a → ~a）~%"
                 (or (getf result :name) "文档")
                 (length ops)
                 (getf result :revision-before)
                 (getf result :revision-after))
         (dolist (op ops)
           (format out "  ~a~%" (%editor-edit-op-line op)))
         (format out "~a 个撤销条目（C-_ 一次撤回）"
                 (or (getf result :undo-count) 1)))))))

(defun %editor-buffers-text-with-revision (&optional filter session)
  "The editor-buffers rendering, with the buffer's revision on each line.

The revision is what the model passes back as EDITOR-EDIT's expect_revision, so
it has to be visible in the listing; keep the old renderer's filtering/empty
cases intact.
"
  (if (not (chat:editor-bridge-active-p))
      "当前窗口没有提供编辑器桥。"
      (let ((buffers (chat:editor-buffers session)))
        (setf buffers
              (if (and filter (plusp (length filter)))
                  (remove-if-not
                   (lambda (buffer)
                     (search filter
                             (format nil "~a ~a"
                                     (getf buffer :name)
                                     (or (getf buffer :path) ""))
                             :test #'char-equal))
                   buffers)
                  buffers))
        (if (null buffers)
            "没有匹配的缓冲区。"
            (with-output-to-string (out)
              (dolist (buffer buffers)
                (format out "~a~@[  (~a)~]~:[~;  [未保存]~]~:[~;  [当前]~]~@[  r~a~]~%"
                        (getf buffer :name)
                        (getf buffer :path)
                        (getf buffer :modified)
                        (getf buffer :current)
                        (getf buffer :revision))))))))

(defun %editor-document-text-with-revision (row)
  (let ((text (%platform-document-text row)))
    (if (and row (getf row :revision))
        (format nil "~a~%revision ~a" text (getf row :revision))
        text)))

(defun register-editor-tools (ctx)
  "Register the editor tools on CTX, answering the definitions.

No bridge (a headless run, or a backend booted before the window exists) registers
nothing: the model then simply has no editor tools, which is honest.  A bridge
added later is not picked up until the tree is torn down and booted again; the
editor installs it before any chat turn starts in practice.
"
  (let ((registry (eikonal.harness.api.values:context-get
                   ctx eikonal.harness.api.values:+tool-runtime-service-name+
                   :strict nil))
        (bridge (chat:editor-bridge-active-p)))
    (when registry
      (append
       ;; Groups 1/2 read or edit buffers: they need the editor bridge.
       ;; The UI-state and synthetic-input tools need a window too, so they are
       ;; added here rather than in a group list.
       (when bridge
         (append (%editor-tool-group-1)
                 (%editor-tool-group-2)
                 (list (%editor-tool-state-definition)
                       (%editor-tool-scene-definition)
                       (%editor-tool-paint-trace-definition)
                       (%editor-tool-paint-report-definition)
                       (%editor-tool-input-definition)
                       (%editor-tool-finish-definition)
                       (%editor-tool-verify-definition)
                       (%editor-tool-verify-run-definition))))
       ;; Groups 3/4 are image/runtime tools.  They work without a window too:
       ;; lisp-eval/load/inspect and the session tools only need the image.
       (%editor-tool-group-3)
       (%editor-tool-group-4)
       ;; Dev probe runner: offscreen, no bridge needed.  REPAIR-VERIFY (EM3 S2)
       ;; wraps it for the HEAD/parent/test acceptance loop in one call.
       (list (%editor-tool-probe-definition)
             (%editor-tool-repair-verify-definition)
             ;; BL1.2：工单工具。open/list/update/note/close 只碰票文件，无窗口也
             ;; 能用；capture 走 frame-local 的 :bug-capture，没窗口时诚实地报
             ;; NO_FRAME。
             (%editor-tool-bug-definition)
             ;; EM4: delta edit + live probe + rollback.  Both are underlying
             ;; LISP-SOURCE definitions, hidden behind the merged LISP-SOURCE tool.
             (%editor-tool-patch-form-definition)
             (%editor-tool-repair-attempt-definition))))))
