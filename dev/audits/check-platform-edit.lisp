;;; ED1 平台编辑审计：EDITOR-EDIT 的十条验收判据（真实离屏 frame）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-platform-edit.lisp
;;;
;;; 判据见 documentation/tasks/ED1-editor-edit.md §4：
;;;   1 正常 replace/insert/delete；2 revision 不符；3 批次中途失败整批回滚；
;;;   4 一个撤销条目；5 对象/tree 节点边界；6 只读；7 PLATFORM_BUSY；
;;;   8 非当前缓冲区也有撤销条目；9 编辑范围外的光标/选区不动；10 变脏并能存盘。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

;; A failed check must exit, not leave the background frame thread keeping SBCL
;; alive: --non-interactive only ends the main thread.
(setf sb-ext:*invoke-debugger-hook*
      (lambda (condition hook)
        (declare (ignore hook))
        (format *error-output* "~&@@@ UNHANDLED: ~a~%" condition)
        (finish-output)
        (sb-ext:exit :code 1 :abort t)))

;;; ---------------------------------------------------------------------------
;;; 真实离屏 frame
;;; ---------------------------------------------------------------------------

(defparameter *frame* nil)

(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "platform-edit-audit")

(wait-until (lambda () (and *frame*
                            (eq (ignore-errors (eikonal.clim:frame-state *frame*))
                                :enabled))))

(defun on-frame (thunk)
  "Run THUNK on the frame thread (Cluffer/document reads and writes live there)."
  (eikonal.editor.base::editor-call-on-frame *frame* thunk))

(defun frame-revision (document)
  (on-frame (lambda () (eikonal.document:document-revision document))))

(defun frame-text (document)
  (on-frame (lambda () (eikonal.base:buffer-text document))))

(defun frame-undo-count (buffer)
  "撤销条目数；所有存储都是 document（DS1 P4 起没有第二套后端）。"
  (on-frame (lambda ()
              (length (eikonal.document::%simple-undo-stack buffer)))))

(defun frame-position (buffer line column)
  (on-frame (lambda () (eikonal.base:document-line-column-position buffer line column))))

(defun make-buffer (name text)
  "Make a named text-mode buffer and show it once (frame:buffers resolves it by name)."
  (on-frame
   (lambda ()
     (let ((buffer (eikonal.base:make-empty-standard-buffer)))
       (eikonal.editor.base:insert-document buffer (list text))
       (setf (eikonal.esclados.utils:name buffer) name
             (eikonal.base:buffer-mode buffer)
             (eikonal.base:find-mode "text-mode"))
       (eikonal.editor.base::show-buffer buffer *frame*)
       buffer))))

(defun show-on-frame (buffer)
  (on-frame (lambda () (eikonal.editor.base::show-buffer buffer *frame*))))

(defun edit (designator revision ops)
  (eikonal.editor.base::editor-edit-in-frame designator revision ops *frame*))

(defun refused-code (thunk code)
  (handler-case
      (progn (funcall thunk) nil)
    (error (condition)
      (and (search code (princ-to-string condition)) t))))

;;; ---------------------------------------------------------------------------
;;; 1. 正常 replace / insert / delete，revision 单调变化
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "edit-normal" (format nil "alpha~%beta~%gamma~%")))
       (before (frame-revision buffer))
       (ops (list (list :op :replace
                        :start (frame-position buffer 0 0)
                        :end (frame-position buffer 0 5)
                        :text "ALPHA")
                  (list :op :insert
                        :at (frame-position buffer 1 0)
                        :text "// ")
                  (list :op :delete
                        :start (frame-position buffer 2 0)
                        :end (frame-position buffer 2 5))))
       (result (edit "edit-normal" before ops))
       (after (frame-revision buffer)))
  (check "replace/insert/delete 文本正确"
         (string= (format nil "ALPHA~%// beta~%~%") (frame-text buffer))
         (format nil "~s" (frame-text buffer)))
  (check "revision 单调变化"
         (> after before)
         (format nil "~d → ~d" before after))
  (check "结果里报告全部 3 条 op"
         (= 3 (length (getf result :ops)))
         (format nil "~s" (getf result :ops))))

;;; replace_text 便捷路径：occurrence 选第二处，仍走同一事务。
(let* ((buffer (make-buffer "edit-occurrence" "foo foo"))
       (before (frame-revision buffer)))
  (edit "edit-occurrence" before
        (list (list :op :replace_text :old "foo" :new "bar" :occurrence 2)))
  (check "replace_text 的 occurrence 选第二处"
         (string= "foo bar" (frame-text buffer))
         (format nil "~s" (frame-text buffer))))

;;; ---------------------------------------------------------------------------
;;; 2. revision 不符 → DOCUMENT_CHANGED，一字不改
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "edit-stale" "hello"))
       (before (frame-revision buffer))
       (text-before (frame-text buffer))
       (undo-before (frame-undo-count buffer)))
  (check "旧 revision 报 DOCUMENT_CHANGED"
         (refused-code
          (lambda ()
            (edit "edit-stale" (1+ before)
                  (list (list :op :insert
                              :at (frame-position buffer 0 0)
                              :text "X"))))
          "DOCUMENT_CHANGED"))
  (check "revision 不符时逐字符未变"
         (string= text-before (frame-text buffer))
         (format nil "~s" (frame-text buffer)))
  (check "revision 不符时没有撤销条目"
         (= undo-before (frame-undo-count buffer))))

;;; ---------------------------------------------------------------------------
;;; 3. 五条 op 中第三条非法 → 整批回滚
;;; ---------------------------------------------------------------------------
;;; 用对象缓冲区：非法 op 覆盖对象 item。排序后它位于中间，倒序应用时最后才
;;; 失败 —— 前面已经应用的那条必须被事务回滚。

(let* ((buffer (make-buffer "edit-rollback" ""))
       (object (list :object)))
  (on-frame (lambda ()
              (eikonal.text.editing:insert-items
               (eikonal.text.editing:point buffer)
               (list #\a #\b #\c object #\d #\e #\f))))
  (let ((before (frame-revision buffer))
        (text-before (frame-text buffer))
        (undo-before (frame-undo-count buffer))
        (ops (list (list :op :replace
                         :start (frame-position buffer 0 2)
                         :end (frame-position buffer 0 5)
                         :text "ZZZ")          ; 覆盖对象 item：非法
                   (list :op :insert
                         :at (frame-position buffer 0 6)
                         :text "!")            ; 合法，先应用
                   (list :op :replace
                         :start (frame-position buffer 0 0)
                         :end (frame-position buffer 0 1)
                         :text "A"))))         ; 合法
    (check "批次里跨对象的 op 报 OBJECT_IN_RANGE"
           (refused-code (lambda () (edit "edit-rollback" before ops))
                         "OBJECT_IN_RANGE"))
    (check "整批回滚：文本逐字符未变"
           (string= text-before (frame-text buffer))
           (format nil "~s" (frame-text buffer)))
    (check "整批回滚：没有多出撤销条目"
           (= undo-before (frame-undo-count buffer)))
    (check "整批回滚：对象 item 身份未变"
           (on-frame
            (lambda ()
              (eq object
                  (eikonal.text.editing:buffer-line-item-at buffer 0 3)))))))

;;; ---------------------------------------------------------------------------
;;; 4. 一次调用恰好一个撤销条目；撤销后等于调用前
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "edit-undo" (format nil "one~%two~%")))
       (before (frame-revision buffer))
       (text-before (frame-text buffer))
       (undo-before (frame-undo-count buffer)))
  (edit "edit-undo" before
        (list (list :op :replace
                    :start (frame-position buffer 0 0)
                    :end (frame-position buffer 0 3)
                    :text "ONE")
              (list :op :insert
                    :at (frame-position buffer 1 0)
                    :text "> ")))
  (check "一次调用恰好一个撤销条目"
         (= (1+ undo-before) (frame-undo-count buffer))
         (format nil "~d → ~d" undo-before (frame-undo-count buffer)))
  (on-frame (lambda () (eikonal.document:document-undo buffer)))
  (check "撤销后文本等于调用前"
         (string= text-before (frame-text buffer))
         (format nil "~s" (frame-text buffer))))

;;; ---------------------------------------------------------------------------
;;; 5. 对象 / tree 节点边界
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "edit-object-range" ""))
       (object (list :object)))
  (on-frame (lambda ()
              (eikonal.text.editing:insert-items
               (eikonal.text.editing:point buffer)
               (list #\a #\b object #\c #\d))))
  (let ((before (frame-revision buffer))
        (text-before (frame-text buffer)))
    (check "对象缓冲区里范围跨对象报 OBJECT_IN_RANGE"
           (refused-code
            (lambda ()
              (edit "edit-object-range" before
                    (list (list :op :replace
                                :start (frame-position buffer 0 0)
                                :end (frame-position buffer 0 4)
                                :text "zzz"))))
            "OBJECT_IN_RANGE"))
    (check "对象范围被拒后无副作用"
           (and (string= text-before (frame-text buffer))
                (eq object
                    (on-frame
                     (lambda ()
                       (eikonal.text.editing:buffer-line-item-at buffer 0 2))))))))

(let* ((document (eikonal.document:make-text-document (format nil "one~%two")))
       (before (eikonal.document:document-revision document)))
  (check "tree 文档同节点替换成功"
         (let ((result
                 (eikonal.editor.base::editor-apply-edit
                  document before
                  (list (list :op :replace
                              :start (eikonal.document:make-document-position 0 1)
                              :end (eikonal.document:make-document-position 0 3)
                              :text "NE")))))
           (and (string= (format nil "oNE~%two")
                         (eikonal.document:document-plain-text document))
                (> (getf result :revision-after) before)))
         (format nil "~s" (eikonal.document:document-plain-text document)))
  (check "tree 跨节点报 OBJECT_IN_RANGE"
         (let ((fresh (eikonal.document:make-text-document (format nil "one~%two"))))
           (refused-code
            (lambda ()
              (eikonal.editor.base::editor-apply-edit
               fresh (eikonal.document:document-revision fresh)
               (list (list :op :delete
                           :start (eikonal.document:make-document-position 0 0)
                           :end (eikonal.document:make-document-position 2 0)))))
            "OBJECT_IN_RANGE"))))

;;; 文档写的是 `(INDEX . OFFSET)`，点对必须和 `(INDEX OFFSET)` / 向量一样能读；
;;; 2026-11-21 之前 `%EDITOR-EDIT-POSITION` 用 SECOND 取点对的 CDR，直接 type error。
(let ((document (eikonal.document:make-text-document "abc")))
  (check "点对 (index . offset) 是合法位置"
         (handler-case
             (progn
               (eikonal.editor.base::editor-apply-edit
                document (eikonal.document:document-revision document)
                (list (list :op :insert :at (cons 0 0) :text "X")))
               (string= "Xabc" (eikonal.document:document-plain-text document)))
           (error () nil))
         (eikonal.document:document-plain-text document)))

;;; ---------------------------------------------------------------------------
;;; 6. 只读缓冲区 → READ_ONLY_BUFFER，无副作用
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "edit-read-only" "locked"))
       (before (frame-revision buffer))
       (text-before (frame-text buffer)))
  (on-frame (lambda () (setf (eikonal.base:buffer-read-only-p buffer) t)))
  (check "只读缓冲区报 READ_ONLY_BUFFER"
         (refused-code
          (lambda ()
            (edit "edit-read-only" before
                  (list (list :op :insert
                              :at (frame-position buffer 0 0)
                              :text "X"))))
          "READ_ONLY_BUFFER"))
  (check "只读缓冲区无副作用"
         (and (string= text-before (frame-text buffer))
              (= before (frame-revision buffer)))))

;;; ---------------------------------------------------------------------------
;;; 6b. 其余错误码：EDIT_TOO_LARGE / BUFFER_NOT_FOUND / NO_FRAME
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "edit-large" "small"))
       (before (frame-revision buffer))
       (text-before (frame-text buffer)))
  (check "超大编辑报 EDIT_TOO_LARGE"
         (refused-code
          (lambda ()
            (edit "edit-large" before
                  (list (list :op :insert
                              :at (frame-position buffer 0 0)
                              :text (make-string (1+ (* 200 1024))
                                                 :initial-element #\x)))))
          "EDIT_TOO_LARGE"))
  (check "超大编辑无副作用"
         (and (string= text-before (frame-text buffer))
              (= before (frame-revision buffer)))))

(check "不存在的缓冲区报 BUFFER_NOT_FOUND"
       (refused-code
        (lambda ()
          (edit "no-such-buffer-ed1" 0
                (list (list :op :insert
                            :at (list 0 0)
                            :text "x"))))
        "BUFFER_NOT_FOUND"))

(check "没有窗口报 NO_FRAME"
       (refused-code
        (lambda ()
          (eikonal.editor.base::editor-edit-in-frame
           "edit-large" 0
           (list (list :op :insert :at (list 0 0) :text "x"))
           nil))
        "NO_FRAME"))

;;; ---------------------------------------------------------------------------
;;; 7. 并发第二次编辑 → PLATFORM_BUSY
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "edit-busy" "busy")))
  (on-frame (lambda ()
              (setf (eikonal.editor.base::frame-editor-edit *frame*) :occupied)))
  (check "第二条编辑报 PLATFORM_BUSY"
         (refused-code
          (lambda ()
            (edit "edit-busy" (frame-revision buffer)
                  (list (list :op :insert
                              :at (frame-position buffer 0 0)
                              :text "X"))))
          "PLATFORM_BUSY"))
  (on-frame (lambda ()
              (setf (eikonal.editor.base::frame-editor-edit *frame*) nil))))

;;; ---------------------------------------------------------------------------
;;; 8. 非当前缓冲区也有撤销条目
;;; ---------------------------------------------------------------------------

(let* ((current (make-buffer "edit-current" "current"))
       (other (make-buffer "edit-other" "other")))
  (show-on-frame other)
  (show-on-frame current)
  (let ((before (frame-revision other))
        (undo-before (frame-undo-count other))
        (current-text (frame-text current)))
    (edit other before
          (list (list :op :replace
                      :start (frame-position other 0 0)
                      :end (frame-position other 0 5)
                      :text "OTHER")))
    (check "非当前缓冲区文本已改"
           (string= "OTHER" (frame-text other))
           (format nil "~s" (frame-text other)))
    (check "非当前缓冲区多了一个撤销条目"
           (= (1+ undo-before) (frame-undo-count other))
           (format nil "~d → ~d" undo-before (frame-undo-count other)))
    (check "编辑非当前缓冲区不动当前缓冲区"
           (string= current-text (frame-text current)))))

;;; ---------------------------------------------------------------------------
;;; 9. 编辑范围外的光标/选区不动
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "edit-caret" (format nil "aaa~%bbb~%ccc~%")))
       (before (frame-revision buffer)))
  (show-on-frame buffer)
  (on-frame
   (lambda ()
     (let* ((session (eikonal.editor.base::platform-current-session *frame*))
            (state (eikonal.base:session-view-state session)))
       (setf (eikonal.base:view-state-caret state)
             (eikonal.base:document-line-column-position buffer 0 1)
             (eikonal.base:view-state-selection state)
             (eikonal.document:make-document-range
              (eikonal.base:document-line-column-position buffer 0 0)
              (eikonal.base:document-line-column-position buffer 0 2))
             (eikonal.base:view-state-mark state)
             (eikonal.base:document-line-column-position buffer 0 0)))))
  (edit "edit-caret" before
        (list (list :op :replace
                    :start (frame-position buffer 2 0)
                    :end (frame-position buffer 2 3)
                    :text "CCC")))
  (let ((caret-selection-mark
          (on-frame
           (lambda ()
             (let* ((session (eikonal.editor.base::platform-current-session *frame*))
                    (state (eikonal.base:session-view-state session)))
               (list (eikonal.base:view-state-caret state)
                     (eikonal.base:view-state-selection state)
                     (eikonal.base:view-state-mark state)))))))
    (destructuring-bind (caret selection mark) caret-selection-mark
    (check "编辑范围外的光标不动"
           (equal (list 0 1)
                  (list (eikonal.document:document-position-index caret)
                        (eikonal.document:document-position-offset caret)))
           (format nil "~s" caret))
    (check "编辑范围外的选区不动"
           (and selection
                (equal (list 0 0 0 2)
                       (list (eikonal.document:document-position-index
                              (eikonal.document:document-range-start selection))
                             (eikonal.document:document-position-offset
                              (eikonal.document:document-range-start selection))
                             (eikonal.document:document-position-index
                              (eikonal.document:document-range-end selection))
                             (eikonal.document:document-position-offset
                              (eikonal.document:document-range-end selection)))))
           (format nil "~s" selection))
    (check "编辑范围外的 mark 不动"
           (and mark
                (equal (list 0 0)
                       (list (eikonal.document:document-position-index mark)
                             (eikonal.document:document-position-offset mark))))
           (format nil "~s" mark)))))

;;; ---------------------------------------------------------------------------
;;; 10. 变脏，save-buffer 能落盘
;;; ---------------------------------------------------------------------------

(let* ((path (merge-pathnames "eikonal-ed1-save-probe.txt"
                              (uiop:temporary-directory)))
       (buffer (make-buffer "edit-save" "save me")))
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create)
    (write-string "save me" out))
  (on-frame
   (lambda ()
     (setf (eikonal.esclados.buffer:filepath buffer) path
           (eikonal.esclados.buffer:file-write-time buffer) (file-write-date path))
     (eikonal.base:note-buffer-saved buffer)))
  (show-on-frame buffer)
  (let ((before (frame-revision buffer)))
    (edit "edit-save" before
          (list (list :op :insert
                      :at (frame-position buffer 0 7)
                      :text "!")))
    (check "编辑后缓冲区变脏"
           (on-frame (lambda () (not (null (eikonal.base:buffer-modified-p buffer)))))
           (format nil "modified=~s"
                   (on-frame (lambda () (eikonal.base:buffer-modified-p buffer)))))
    ;; COM-SAVE-BUFFER 的实现（编辑器命令层）；直接走它，避开与本判据无关的
    ;; 命令表交接。
    (on-frame (lambda () (eikonal.editor.base::save-buffer-file buffer *frame*)))
    (check "save-buffer 落盘"
           (with-open-file (in path :direction :input)
             (string= "save me!" (read-line in nil "")))
           (format nil "~s"
                   (with-open-file (in path :direction :input)
                     (read-line in nil ""))))
    (check "存盘后不再脏"
           (on-frame (lambda () (null (eikonal.base:buffer-modified-p buffer))))))
  (ignore-errors (delete-file path)))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(unless (report-audit :label "平台编辑")
  (uiop:quit 1))
(format t "~&@@@ PLATFORM-EDIT-OK~%")
(finish-output)
(uiop:quit 0)
