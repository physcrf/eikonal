;;; check-caret-display-formula-up.lisp --- 上键跨过行间公式：不能跳过去。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-caret-display-formula-up.lisp
;;;
;;; 用户 2026-12-16：「有时候行间公式上面按下会跳过行间公式，检查一下。」
;;;
;;; 契约：光标在行间公式下面一行、x 在公式盒右缘之外时按上键，落点必须是行间公式本身
;;; （index=1 offset=0 internal=NIL，光标在公式外面）；像素命中不能因为 x 在公式盒外
;;; 就算成这一行的行尾缝隙（那个缝隙和下一行共享），把整条行间公式跳过去。
;;; x 在公式盒内/行首时同样落在公式上；从公式左缘再按上键落到上面那行文字。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(eikonal.base:define-mode probe-display-up-mode
    (:description "Probe display formula up motion" :lighter "PDU"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-display-up-mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun brief (caret)
  (if (listp caret)
      (format nil "i=~a o=~a int=~a side=~a x=~,2f"
              (getf caret :index) (getf caret :offset) (getf caret :internal)
              (getf caret :side) (or (getf caret :x) -1))
      (format nil "~s" caret)))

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
                  (and pane (eikonal.editor.surface:document-surface-session pane)
                       (eikonal.editor.surface:document-surface-layout pane))))))

(defun display-formula-document ()
  "上、下各一短行（探针版面窄，太长会软换行），中间一条行间公式。

下面一行的光标 x 落在公式盒右缘之外、但仍在上面那行文字范围内：老代码从这里按上键
会把命中算到行尾缝隙，跳过整条公式落到上面那行文字上。"
  (let ((formula (eikonal.math:make-math-formula
                  (eikonal.math:seq #\x) :style :display)))
    (eikonal.file-io:make-tree-document
     :nodes (list (eikonal.document:make-text-run "abcdefghij")
                  (eikonal.document:make-inline-object formula)
                  (eikonal.document:make-text-run "abcdefghij")))))

(defvar *probe-frame* nil)
(defvar *probe-document* nil)

(defun probe-caret (pane)
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (multiple-value-bind (x y)
        (eikonal.editor.surface::document-surface-caret-metrics pane)
      (list :index (and caret (eikonal.document:document-position-index caret))
            :offset (and caret (eikonal.document:document-position-offset caret))
            :internal (and caret (eikonal.document:document-position-internal caret))
            :side (eikonal.editor.surface:document-surface-caret-affinity pane)
            :x x :y y))))

(defun seed-caret (session pane index offset)
  (setf (eikonal.base:view-state-caret (eikonal.base:session-view-state session))
        (eikonal.document:make-document-position index offset)
        (eikonal.editor.surface:document-surface-caret-affinity pane) nil)
  (ignore-errors (eikonal.editor.surface::document-surface-refresh pane))
  (probe-caret pane))

(defun press (pane direction)
  (let ((eikonal.clim:*application-frame* *probe-frame*)
        (eikonal.math::*formula-edit-document* *probe-document*))
    (eikonal.editor.surface:document-surface-move-caret-with-object pane direction))
  (ignore-errors (eikonal.editor.surface::document-surface-refresh pane))
  (probe-caret pane))

(defun on-formula-p (caret)
  (and caret
       (= 1 (getf caret :index))
       (zerop (getf caret :offset))
       (null (getf caret :internal))))

(let* ((document (display-formula-document))
       (session (eikonal.base:make-document-session
                 document :backend :tree :mode probe-display-up-mode))
       (frame (eikonal.editor.surface:open-document-session
               session :title "display formula up motion")))
  (unwind-protect
       (progn
         (setf *probe-frame* frame
               *probe-document* document)
         (check "frame/session 就绪" (wait-session frame))
         (let* ((pane (frame-pane frame))
                (below (seed-caret session pane 2 9))
                (up (press pane :up))
                (up2 (press pane :up)))
           (check "下面一行 x 在公式盒右缘之外按上键：落在行间公式上，不跳过"
                  (and (on-formula-p up)
                       (< (or (getf up :y) 0) (getf below :y)))
                  (format nil "below ~a -> up ~a" (brief below) (brief up)))
           (check "从行间公式左缘再按上键：落到上面那行文字"
                  (and up2 (= 0 (getf up2 :index))
                       (null (getf up2 :internal))
                       (< (or (getf up2 :y) 0) (or (getf up :y) 0)))
                  (brief up2))
           (let* ((below0 (seed-caret session pane 2 0))
                  (up0 (press pane :up)))
             (check "下面一行行首按上键：落在行间公式上"
                    (and (on-formula-p up0)
                         (< (or (getf up0 :y) 0) (getf below0 :y)))
                    (format nil "below ~a -> up ~a" (brief below0) (brief up0))))
           (let* ((belowm (seed-caret session pane 2 4))
                  (upm (press pane :up)))
             (check "下面一行中间（x 落在公式盒范围内）按上键：落在行间公式上"
                    (and (on-formula-p upm)
                         (< (or (getf upm :y) 0) (getf belowm :y)))
                    (format nil "below ~a -> up ~a" (brief belowm) (brief upm)))))
         (ignore-errors (eikonal.clim:frame-exit frame)))
    (sleep 0.2)))

(format t "~&@@@ CARET-DISPLAY-FORMULA-UP：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CARET-DISPLAY-FORMULA-UP-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CARET-DISPLAY-FORMULA-UP-FAILED~%") (uiop:quit 1)))
