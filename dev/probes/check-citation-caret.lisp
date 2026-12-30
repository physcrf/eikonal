;;; check-citation-caret.lisp --- 引用显示文字里逐字走动 + minibuffer 条目信息。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-citation-caret.lisp
;;;
;;; 用户 2026-12-16：「eikon 文档的文献引用，比如 [15,16,17]，光标应该可以进入，就像
;;; 进入普通字符串。另外光标覆盖住 15 的时候，minibuffer 应该显示该文献信息」。
;;;
;;; 契约：
;;;   * 文档位置 INTERNAL 存引用显示文字的字符下标，进入后左右键逐字走；
;;;   * 光标盖住某个数字时，minibuffer 报出对应的 citation key 和条目信息；
;;;   * 从对象两侧按方向键能进入/退出，不把引用整块删掉。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.package" :silent t))

(load (merge-pathnames "../package-workspace.lisp" *load-truename*))
(defparameter *ebib-checkout* (workspace-package-checkout "ebib")
  "eikonal.ebib checkout（位置来自 dev/package-locations.tsv）。")
(unless *ebib-checkout*
  (error "缺少 eikonal.ebib checkout：~a" (workspace-root)))

(handler-bind ((warning #'muffle-warning))
  (asdf:load-asd (merge-pathnames "eikonal.ebib.page.asd" *ebib-checkout*))
  (asdf:load-system "eikonal.ebib.page")
  (ql:quickload "eikonal.eikon" :silent t)
  (asdf:load-system "eikonal.eikon.generic"))

(setf ebib:*default-database*
      (ebib:load-database
       (list (merge-pathnames "tests/fixtures/simple.bib" *ebib-checkout*))))

(eikonal.base:define-mode probe-citation-caret-mode
    (:description "Probe citation caret" :lighter "PCC"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-citation-caret-mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *probe-frame* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun frame-pane (frame)
  (eikonal.editor.base::document-editor-editor-pane frame))

(defun wait-session (frame)
  (wait-until (lambda ()
                (let ((pane (frame-pane frame)))
                  (and pane
                       (eikonal.editor.surface:document-surface-session pane)
                       (eikonal.editor.surface:document-surface-layout pane))))))

(defun probe-caret (pane)
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (list :index (and caret (eikonal.document:document-position-index caret))
          :offset (and caret (eikonal.document:document-position-offset caret))
          :internal (and caret (eikonal.document:document-position-internal caret))
          :x (nth-value 0 (eikonal.editor.surface::document-surface-caret-metrics pane))
          :width (nth-value 4 (eikonal.editor.surface::document-surface-caret-metrics pane)))))

(defun brief (caret)
  (format nil "i=~a o=~a internal=~s x=~s w=~s"
          (getf caret :index) (getf caret :offset) (getf caret :internal)
          (getf caret :x) (getf caret :width)))

(defvar *messages* nil)
(defvar *original-display-message*
  (fdefinition 'eikonal.clim.esa.minibuffer:display-message))

(defun last-message ()
  (first *messages*))

(defun capture-messages ()
  "离屏 document-editor 没有 mini 缓冲；捕获 DISPLAY-MESSAGE 的文本即可验证接线。"
  (setf *messages* nil
        (fdefinition 'eikonal.clim.esa.minibuffer:display-message)
        (lambda (format-string &rest args)
          (push (apply #'format nil format-string args) *messages*)
          nil)))

(defun seed-caret (session pane index offset)
  (setf (eikonal.base:view-state-caret (eikonal.base:session-view-state session))
        (eikonal.document:make-document-position index offset)
        (eikonal.editor.surface:document-surface-caret-affinity pane) nil)
  (ignore-errors (eikonal.editor.surface::document-surface-refresh pane))
  (probe-caret pane))

(defun press (pane direction)
  (let ((eikonal.clim:*application-frame* *probe-frame*))
    (eikonal.editor.surface:document-surface-move-caret-with-object pane direction))
  (ignore-errors (eikonal.editor.surface::document-surface-refresh pane))
  (probe-caret pane))

(defun citation-document ()
  (let ((object (eikonal.ebib.page:make-citation
                 :keys '("knuth1984" "lamport1994" "notes"))))
    (values (eikonal.eikon:make-eikon-document
             :nodes (list (eikonal.document:make-text-run "See ")
                          (eikonal.document:make-inline-object object)
                          (eikonal.document:make-text-run " for details."))
             :style (eikonal.eikon:find-eikon-style "numeric")
             :style-name "numeric")
            object)))

(let* ((document-object (multiple-value-list (citation-document))))
  (destructuring-bind (document object) document-object
    (declare (ignore object))
    (let* ((session (eikonal.base:make-document-session
                     document :backend :tree :mode probe-citation-caret-mode))
           (frame (eikonal.editor.surface:open-document-session
                   session :title "citation caret")))
      (unwind-protect
           (progn
             (setf *probe-frame* frame)
             (capture-messages)
             (check "frame/session 就绪" (wait-session frame))
             (let* ((pane (frame-pane frame))
                    (citations (eikonal.ebib.page:citations-in-document document))
                    (object (getf (first citations) :object)))
               (check "数字样式引用显示为 [1, 2, 3]"
                      (string= (eikonal.ebib.page:citation-display-text object)
                               "[1, 2, 3]")
                      (eikonal.ebib.page:citation-display-text object))
               ;; ---- 从左侧文本按右：直接进入字符 0（没有对象边界停靠位） ----
               (seed-caret session pane 0 3)
               (let ((inside (press pane :right)))
                 (check "从左侧文本按右：直接进入引用第一个字符"
                        (and inside (= 1 (getf inside :index))
                             (equalp (getf inside :internal) #(0)))
                        (brief inside))
                 (check "进入后对象自己画光标（surface 让位）"
                        (eikonal.editor.api:inline-object-caret-p object pane)
                        (brief inside))
                 ;; ---- 逐字：'[' → '1' → ',' → ' ' → '2' ----
                 (let ((on-1 (press pane :right)))
                   (check "再按右：盖住数字 1"
                          (and on-1
                               (equalp (getf on-1 :internal) #(1)))
                          (brief on-1))
                   (check "盖住 1 时 minibuffer 显示 knuth1984 的条目信息"
                          (let ((text (last-message)))
                            (and text
                                 (search "knuth1984" text)
                                 (search "Literate Programming" text)))
                          (last-message))
                   (let ((on-2 (press pane :right)))
                     (declare (ignore on-2)))
                   (press pane :right)      ; space
                   (let ((on-2 (press pane :right)))
                     (check "继续右走到数字 2（不跳过标点）"
                            (and on-2
                                 (equalp (getf on-2 :internal) #(4)))
                            (brief on-2))
                     (check "盖住 2 时 minibuffer 显示 lamport1994"
                            (let ((text (last-message)))
                              (and text (search "lamport1994" text)))
                            (last-message))))
                 ;; ---- 从第一个字符按左：直接回到前面的普通文字 ----
                 (seed-caret session pane 1 0)
                 (press pane :right)        ; enter at 0
                 (let ((left (press pane :left)))
                   (check "第一个字符按左：直接回到前面的普通文字（没有边界停靠位）"
                          (and left (= 0 (getf left :index))
                               (= 3 (getf left :offset))
                               (null (getf left :internal)))
                          (brief left)))
                 ;; ---- 从右侧文本按左直接进入最后一个字符 ----
                 (seed-caret session pane 2 0)
                 (let ((inside (press pane :left)))
                   (check "从右侧文本按左：进入最后一个字符"
                          (and inside
                               (equalp (getf inside :internal) #(8)))
                          (brief inside))
                   (let ((on-3 (press pane :left)))
                     (check "向左走到数字 3：显示 notes 的信息"
                            (and on-3
                                 (equalp (getf on-3 :internal) #(7))
                                 (let ((text (last-message)))
                                   (and text (search "notes" text))))
                            (last-message))))
                 ;; ---- 退出：右边界到下一段文字 ----
                 (seed-caret session pane 1 0)
                 (press pane :right)        ; enter at 0
                 (dotimes (i 8) (press pane :right)) ; to index 8
                 (let ((after (press pane :right)))
                   (check "在最后一个字符按右：退出到后面的普通文字"
                          (and after (= 2 (getf after :index))
                               (null (getf after :internal)))
                          (brief after))))))
        (ignore-errors (eikonal.clim:frame-exit frame))
        (sleep 0.2)))))
  (setf (fdefinition 'eikonal.clim.esa.minibuffer:display-message)
        *original-display-message*)

(format t "~&@@@ 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CITATION-CARET-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CITATION-CARET-FAILED~%") (uiop:quit 1)))
