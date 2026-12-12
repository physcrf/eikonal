;;; check-selection-single-truth.lisp --- UC1.4：选区 + goal 的单一真相。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-selection-single-truth.lisp
;;;
;;; 合同（tasks/2026-12-12-UC1-document-cursor-projection.md §D4、UC1.4）：
;;;   - cursor 的 ANCHOR + SELECTION-ACTIVE-P 是唯一选区状态；view state / pane /
;;;     site 的 mark/selection 都是投影或可写代理；
;;;   - `text-cursor` 的 GOAL 是唯一纵向移动偏好，pane 只投影读写；
;;;   - set-mark、region delete、copy、undo/redo restore、isearch preview/commit
;;;     都写同一个 cursor，不再有第二份 range/mark；
;;;   - site 的 point 是 live cursor，mark 是可写代理（marking/copying 协议可用）。
;;;
;;; 不是门禁，不进 `make test`。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun class-slot-names (class-name)
  (let ((class (find-class class-name nil)))
    (when class
      (ignore-errors (sb-mop:finalize-inheritance class))
      (ignore-errors
        (mapcar #'sb-mop:slot-definition-name
                (sb-mop:class-slots class))))))

(defun fbound-symbol-p (name package)
  (multiple-value-bind (symbol status) (find-symbol name package)
    (and status (fboundp symbol) symbol)))

(defun wait-pane (frame)
  (loop repeat 100
        for pane = (eikonal.editor.base::document-editor-editor-pane frame)
        when (and pane
                  (eikonal.editor.surface:document-surface-layout pane))
          return pane
        do (sleep 0.02)))

(defun pos= (document first second)
  (and first second
       (eikonal.document:position-same-gap-p document first second)))

(defun doc-pos (index offset)
  (eikonal.document:make-document-position index offset))

(defun selection (session)
  (eikonal.base:view-state-selection
   (eikonal.base:session-view-state session)))

(defun session-cursor (session)
  (eikonal.base:session-focus-cursor session))

;;; ---------------------------------------------------------------------------
;;; 1. 纯层：view state 不再有第二个选区槽；cursor/site 的状态归属
;;; ---------------------------------------------------------------------------

(let ((slots (class-slot-names 'eikonal.base:document-view-state)))
  (check "view state 没有 %selection 槽"
         (and slots (not (member 'eikonal.base::%selection slots))))
  (check "view state 没有 %mark 槽"
         (and slots (not (member 'eikonal.base::%mark slots)))))

(check "focus:selection-active-p 存在"
       (fbound-symbol-p "SELECTION-ACTIVE-P" "EIKONAL.FOCUS"))
(check "focus:cursor-selection-active-p 存在"
       (fbound-symbol-p "CURSOR-SELECTION-ACTIVE-P" "EIKONAL.FOCUS"))
(check "focus:text-cursor-goal 存在"
       (fbound-symbol-p "TEXT-CURSOR-GOAL" "EIKONAL.FOCUS"))

(let* ((buffer (eikonal.base:make-text-buffer-from-string
                (format nil "alpha~%beta gamma~%")))
       (session (eikonal.base:make-buffer-document-session buffer))
       (cursor (session-cursor session))
       (d0 (doc-pos 0 1))
       (d1 (doc-pos 0 3))
       (d2 (doc-pos 1 0)))
  ;; cursor-select 是唯一选区入口。
  (eikonal.base:session-set-caret session d0)
  (eikonal.focus:cursor-select
   cursor (eikonal.focus:make-select-operation :kind :anchor :position d0))
  (check "cursor-select :anchor 打开活动选区"
         (eikonal.focus:cursor-selection-active-p cursor))
  (eikonal.base:session-set-caret session d1)
  (let ((range (selection session)))
    (check "view-state-selection 由 anchor..caret 派生"
           (and range
                (pos= buffer (eikonal.document:document-range-start range) d0)
                (pos= buffer (eikonal.document:document-range-end range) d1))
           (format nil "~s" range))
    (check "mark 是 cursor anchor 的投影"
           (pos= buffer (eikonal.base:view-state-mark (eikonal.base:session-view-state session))
                 d0)))
  ;; setter：光标在端点时保留光标，anchor 落在另一端。
  (eikonal.base:session-set-caret session d2)
  (setf (eikonal.base:view-state-selection (eikonal.base:session-view-state session))
        (eikonal.document:make-document-range d0 d2))
  (check "selection setter：光标在 range 末端时不动"
         (pos= buffer (eikonal.base:view-state-caret (eikonal.base:session-view-state session)) d2))
  (check "selection setter：anchor 落在 range 起点"
         (pos= buffer (eikonal.focus:cursor-anchor cursor) d0))
  ;; nil 清掉 anchor/active。
  (setf (eikonal.base:view-state-selection (eikonal.base:session-view-state session)) nil)
  (check "selection setter nil 清 anchor/active"
         (and (null (eikonal.focus:cursor-anchor cursor))
              (not (eikonal.focus:cursor-selection-active-p cursor)))))

;;; site：point 是 live cursor；mark 是可写代理；active/goal 映射到 cursor。
(let* ((buffer (eikonal.base:make-text-buffer-from-string (format nil "site~%test~%")))
       (session (eikonal.base:make-buffer-document-session buffer))
       (cursor (session-cursor session))
       (site (eikonal.base:session-document-site session))
       (d0 (doc-pos 0 1))
       (d1 (doc-pos 0 3))
       (d2 (doc-pos 1 0)))
  (check "session-document-site 的 point 是 live cursor"
         (eq (eikonal.text.editing:point site) cursor))
  (check "site 懒建且身份稳定"
         (eq site (eikonal.base:session-document-site session)))
  (eikonal.base:session-set-caret session d0)
  (eikonal.text.editing:set-mark site)
  (check "site set-mark 写 cursor anchor"
         (pos= buffer (eikonal.focus:cursor-anchor cursor) d0))
  (eikonal.base:session-set-caret session d1)
  (check "site mark-active-p 映射 cursor active"
         (eikonal.text.editing:mark-active-p site))
  (let ((range (selection session)))
    (check "site 移动后 view-state-selection 派生同一段"
           (and range
                (pos= buffer (eikonal.document:document-range-start range) d0)
                (pos= buffer (eikonal.document:document-range-end range) d1))))
  (check "site mark 代理读同一 anchor"
         (pos= buffer
               (eikonal.buffer:document-cursor-position (eikonal.text.editing:mark site))
               d0))
  (eikonal.text.editing:exchange-point-and-mark site)
  (check "exchange-point-and-mark 写同一 cursor（point 到旧 anchor）"
         (pos= buffer (eikonal.base:view-state-caret (eikonal.base:session-view-state session)) d0))
  (check "exchange-point-and-mark 写同一 cursor（anchor 到旧 point）"
         (pos= buffer (eikonal.focus:cursor-anchor cursor) d1))
  (setf (eikonal.text.editing:preferred-column site) 9)
  (check "site preferred-column 映射 cursor goal"
         (eql 9 (eikonal.focus:cursor-goal cursor)))
  (eikonal.base:session-set-caret session d2)
  (eikonal.text.editing:set-mark site)
  (check "重复 set-mark 只往 mark ring 放快照"
         (and (= 1 (length (eikonal.text.editing:mark-stack site)))
              (typep (first (eikonal.text.editing:mark-stack site))
                     'eikonal.buffer:document-cursor)))
  (eikonal.base:session-set-caret session d1)
  (eikonal.text.editing:pop-mark site)
  (check "pop-mark 把 point 放到 ring 顶"
         (pos= buffer (eikonal.base:view-state-caret (eikonal.base:session-view-state session)) d2))
  (check "pop-mark 关掉选区"
         (not (eikonal.focus:cursor-selection-active-p cursor))))

;;; ---------------------------------------------------------------------------
;;; 2. GUI surface：set-mark / 扩展 / 复制 / goal / 恢复 / 删除 / undo
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-text-buffer-from-string
                (format nil "alpha beta~%gamma delta~%")))
       (session (eikonal.base:make-buffer-document-session buffer))
       (frame (eikonal.editor.surface:open-document-session
               session :title "selection single truth")))
  (unwind-protect
       (let ((pane (wait-pane frame)))
         (check "document surface 就绪" (not (null pane)))
         (let ((cursor (session-cursor session))
               (d0 (doc-pos 0 2))
               (d1 (doc-pos 0 4)))
           ;; set-mark -> 无选区；移动 -> 选区 = anchor..caret。
           (eikonal.base:session-set-caret session d0)
           (eikonal.editor.surface:document-surface-set-mark pane)
           (check "GUI set-mark 把 anchor 放到 caret"
                  (pos= buffer (eikonal.focus:cursor-anchor cursor) d0))
           (check "GUI set-mark 后选区为空"
                  (null (eikonal.editor.surface:document-surface-selection pane)))
           (eikonal.editor.surface:document-surface-set-caret pane d1)
           (let ((range (eikonal.editor.surface:document-surface-selection pane)))
             (check "GUI 移动后选区来自 cursor anchor..caret"
                    (and range
                         (pos= buffer (eikonal.document:document-range-start range) d0)
                         (pos= buffer (eikonal.document:document-range-end range) d1))
                    (format nil "~s" range))
             (check "GUI selection 与 view-state-selection 是同一段"
                    (let ((state-range (selection session)))
                      (and state-range
                           (eikonal.document:position=
                            (eikonal.document:document-range-start state-range)
                            (eikonal.document:document-range-start range))))))
           ;; 复制走同一份选区状态。
           (let ((fragment (eikonal.editor.surface:document-surface-copy pane)))
             (check "GUI 复制选区拿到 anchor..caret 的正文"
                    (and fragment
                         (string= "ph" (eikonal.document:document-fragment-plain-text
                                        fragment)))
                    (and fragment
                         (format nil "~s" (eikonal.document:document-fragment-plain-text
                                           fragment)))))
           (eikonal.editor.surface:document-surface-clear-mark pane)
           (check "clear-mark 清掉唯一选区状态"
                  (and (null (eikonal.editor.surface:document-surface-selection pane))
                       (null (eikonal.focus:cursor-anchor cursor))))
           ;; 选区 setter：任意 range，caret 停在端点；不会把 caret 挪到另一端
           ;; 再被下一次 set-caret 清空。
           (eikonal.base:session-set-caret session d0)
           (eikonal.editor.surface:document-surface-set-selection
            pane (eikonal.document:make-document-range d0 d1))
           (check "GUI set-selection：caret 停在 range 起点"
                  (pos= buffer (eikonal.editor.surface:document-surface-caret pane) d0))
           (check "GUI set-selection：anchor 是 range 末端"
                  (pos= buffer (eikonal.focus:cursor-anchor cursor) d1))
           ;; goal：pane 访问器读写 cursor-goal；caret 移动后失效。
           (eikonal.base:session-set-caret session d0)
           (eikonal.editor.surface:document-surface-apply-caret
            pane d0 :goal-x 42 :goal-p t :refresh :none :ensure nil)
           (check "GUI goal 写进 cursor"
                  (and (consp (eikonal.focus:cursor-goal cursor))
                       (eql 42 (cdr (eikonal.focus:cursor-goal cursor))))
                  (format nil "~s" (eikonal.focus:cursor-goal cursor)))
           (check "GUI goal-x 只在 caret 未移动时有效"
                  (eql 42 (eikonal.editor.surface::document-surface-goal-x pane d0)))
           (eikonal.editor.surface:document-surface-apply-caret
            pane d1 :refresh :none :ensure nil)
           (check "GUI 普通移动清掉 goal"
                  (null (eikonal.focus:cursor-goal cursor)))
           ;; isearch preview/commit 的恢复路径：保存原选区，预览另一段，恢复。
           (eikonal.base:session-set-caret session d0)
           (eikonal.editor.surface:document-surface-set-selection
            pane (eikonal.document:make-document-range d0 d1))
           (let ((original-caret (eikonal.base:view-state-caret
                                  (eikonal.base:session-view-state session)))
                 (original-selection (eikonal.editor.surface:document-surface-selection pane))
                 (preview (doc-pos 1 2)))
             (eikonal.editor.surface:document-surface-set-caret pane preview)
             (eikonal.editor.surface:document-surface-set-selection
              pane (eikonal.document:make-document-range preview
                                                         (doc-pos 1 4)))
             (eikonal.editor.surface:document-surface-set-caret pane original-caret)
             (eikonal.editor.surface:document-surface-set-selection pane original-selection)
             (let ((restored (eikonal.editor.surface:document-surface-selection pane)))
               (check "isearch preview/commit 恢复原选区"
                      (and restored
                           (pos= buffer (eikonal.document:document-range-start restored) d0)
                           (pos= buffer (eikonal.document:document-range-end restored) d1)
                           (pos= buffer (eikonal.editor.surface:document-surface-caret pane) d0)))))
           ;; region delete 只清 cursor 选区，undo 恢复正文与 caret。
           (eikonal.editor.surface:document-surface-set-selection
            pane (eikonal.document:make-document-range d0 d1))
           (eikonal.base:session-edit
            session :delete-text
            :range (eikonal.document:make-document-range d0 d1))
           (check "region delete 清掉唯一选区状态"
                  (and (null (eikonal.editor.surface:document-surface-selection pane))
                       (null (eikonal.focus:cursor-anchor cursor))))
           (check "region delete 改正文"
                  (string= "ala beta" (subseq (eikonal.base:buffer-text buffer) 0 8))
                  (eikonal.base:buffer-text buffer))
           (eikonal.base:session-undo session)
           (check "undo 恢复正文"
                  (string= "alpha beta" (subseq (eikonal.base:buffer-text buffer) 0 10))
                  (eikonal.base:buffer-text buffer))
           (check "undo 后仍没有第二个选区写点"
                  (null (eikonal.editor.surface:document-surface-selection pane)))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ 选区单真探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ SELECTION-SINGLE-TRUTH-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SELECTION-SINGLE-TRUTH-FAILED~%") (uiop:quit 1)))
