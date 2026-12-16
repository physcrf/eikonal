;;; check-formula-surface-move.lisp --- MC3: 公式方向键走真实 GUI surface 路径。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-formula-surface-move.lisp
;;;
;;; 判据：
;;;   - GUI 方向键回到 INLINE-OBJECT-MOVE / FORMULA-EDITOR-MOVE，字符内逐字、
;;;     分式两段退出、矩阵上下、算符左右落点与旧入口一致；
;;;   - 到边退出时真正 deactivate，左右退出落公式前/后，上下交回 document；
;;;   - block 内公式的 exit / document range / node range 走完整路径；
;;;   - Esc 用 structure-state 的 caret 守卫，退出后不再吞键。
;;;
;;; 手动探针，不进 make test。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ignore-errors (ql:quickload "eikonal.math" :silent t)))

(eikonal.base:define-mode probe-formula-move-mode
    (:description "Probe formula surface move" :lighter "PF"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-formula-move-mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun wait-pane (frame)
  (loop repeat 200
        for pane = (eikonal.editor.base::document-editor-editor-pane frame)
        when (and pane
                  (eikonal.editor.surface:document-surface-layout pane))
          return pane
        do (sleep 0.02)))

(defun pos= (document first second)
  (and first second
       (eikonal.document:position-same-gap-p document first second)))

(defun formula-document (expression &key (before "a") (after "b"))
  (let ((formula (eikonal.math:make-math-formula expression :style :inline)))
    (values
     (eikonal.file-io:make-tree-document
      :nodes (list (eikonal.document:make-text-run before)
                   (eikonal.document:make-inline-object formula)
                   (eikonal.document:make-text-run after)))
     formula)))

(defun call-with-document (document formula path offset thunk)
  (let* ((session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-formula-move-mode))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "formula surface move")))
    (unwind-protect
         (let* ((pane (wait-pane frame))
                (view-state (eikonal.base:session-view-state session))
                (state (eikonal.math:ensure-formula-edit-state view-state)))
           (unless pane
             (error "formula surface pane did not appear"))
           (let ((eikonal.clim:*application-frame* frame)
                 (eikonal.math::*formula-edit-document* document))
             (eikonal.math:formula-editor-focus state formula path offset)
             (funcall thunk document session pane state formula)))
      (ignore-errors (eikonal.clim:frame-exit frame))
      (sleep 0.2))))

;;; ---------------------------------------------------------------------------
;;; 1. 字符内左右、算符落点、分式两段退出、矩阵上下
;;; ---------------------------------------------------------------------------

(let ((doc/formula (multiple-value-list
                    (formula-document
                     (eikonal.math:seq (eikonal.math:text "abc")
                                       (eikonal.math:var "x"))))))
  (call-with-document (first doc/formula) (second doc/formula) '(0) 1
    (lambda (document session pane state formula)
      (declare (ignore session))
      (check "GUI 右移：多字符文本叶 offset 1 -> 2"
             (and (eikonal.editor.surface:document-surface-try-inline-object-move
                   pane :right)
                  (= 2 (eikonal.math:formula-edit-state-offset state))))
      (let ((eikonal.math::*formula-edit-document* document))
        (eikonal.math:formula-editor-focus state formula '(0) 1))
      (check "旧入口右移：多字符文本叶 offset 1 -> 2"
             (and (eikonal.math:formula-editor-move state :right)
                  (= 2 (eikonal.math:formula-edit-state-offset state)))))))

(multiple-value-bind (document formula)
    (formula-document
     (eikonal.math:seq (eikonal.math:var "a") #\= (eikonal.math:var "b")))
  (call-with-document document formula '(1) 0
    (lambda (document session pane state formula)
      (declare (ignore document session formula))
      ;; 算符格默认停在右落点；Left 先到左落点，Right 回到右落点，再一次 Right
      ;; 才跨到下一格。
      (check "GUI 算符格 Left 到左落点"
             (and (eikonal.editor.surface:document-surface-try-inline-object-move
                   pane :left)
                  (equal '(1) (eikonal.math:formula-edit-state-path state))
                  (eikonal.math::formula-edit-state-atom-caret-start-p state)))
      (check "GUI 算符格 Right 回到右落点"
             (and (eikonal.editor.surface:document-surface-try-inline-object-move
                   pane :right)
                  (equal '(1) (eikonal.math:formula-edit-state-path state))
                  (not (eikonal.math::formula-edit-state-atom-caret-start-p
                        state))))
      (check "GUI 算符格再 Right 跨到下一格"
             (and (eikonal.editor.surface:document-surface-try-inline-object-move
                   pane :right)
                  (equal '(2) (eikonal.math:formula-edit-state-path state)))))))

(multiple-value-bind (document formula)
    (formula-document
     (eikonal.math:frac (eikonal.math:var "x") 2))
  (call-with-document document formula '(1) 0
    (lambda (document session pane state formula)
      (declare (ignore document session formula))
      (check "GUI 分母 Right 先回到分式本身"
             (and (eikonal.editor.surface:document-surface-try-inline-object-move
                   pane :right)
                  (null (eikonal.math:formula-edit-state-path state))
                  (eikonal.math:formula-editor-active-p state)))
      (check "GUI 分式再 Right 离开并 deactivate"
             (and (null (eikonal.editor.surface:document-surface-try-inline-object-move
                         pane :right))
                  (not (eikonal.math:formula-editor-active-p state)))))))

(multiple-value-bind (document formula)
    (formula-document
     (eikonal.math:matrix
      (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b"))
      (eikonal.math:row (eikonal.math:var "c") (eikonal.math:var "d"))))
  (call-with-document document formula '(0 0) 0
    (lambda (document session pane state formula)
      (declare (ignore document session formula))
      (eikonal.editor.surface:document-surface-try-inline-object-move pane :down)
      (check "GUI 矩阵 Down 到下一行 (1 0)"
             (equal '(1 0) (eikonal.math:formula-edit-state-path state))))))

;;; ---------------------------------------------------------------------------
;;; 2. 边界退出方向与状态
;;; ---------------------------------------------------------------------------

(multiple-value-bind (document formula)
    (formula-document
     (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b")))
  (call-with-document document formula '(0) 0
    (lambda (document session pane state formula)
      (declare (ignore session))
      (eikonal.editor.surface:document-surface-move-caret-with-object pane :left)
      (check "GUI 首格 Left 退出公式并 deactivate"
             (not (eikonal.math:formula-editor-active-p state)))
      (check "GUI 首格 Left 落在公式前（document 接管）"
             (not (eikonal.document:position<
                   (eikonal.document:make-document-position 1 0)
                   (eikonal.editor.surface:document-surface-caret pane)))
             (format nil "caret=~s"
                     (eikonal.editor.surface:document-surface-caret pane)))
      (let ((eikonal.math::*formula-edit-document* document))
        (eikonal.math:formula-editor-focus state formula '(1) 0))
      (eikonal.editor.surface:document-surface-move-caret-with-object pane :right)
      (check "GUI 末格 Right 退出公式并 deactivate"
             (not (eikonal.math:formula-editor-active-p state)))
      (check "GUI 末格 Right 落在公式后"
             (pos= document
                   (eikonal.editor.surface:document-surface-caret pane)
                   (eikonal.document:make-document-position 2 0))
             (format nil "caret=~s"
                     (eikonal.editor.surface:document-surface-caret pane)))
      (let ((eikonal.math::*formula-edit-document* document))
        (eikonal.math:formula-editor-focus state formula '(0) 0))
      (eikonal.editor.surface:document-surface-move-caret-with-object pane :down)
      (check "GUI 单行 seq Down 退出并交回 document"
             (not (eikonal.math:formula-editor-active-p state))))))

;;; ---------------------------------------------------------------------------
;;; 3. block 内公式：exit / document range / node range 走完整路径
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "x")
                                   (eikonal.math:var "y"))
                 :style :inline))
       (block (eikonal.document:make-block
               :quote
               (list (eikonal.document:make-inline-object formula)
                     (eikonal.document:make-text-run "after"))))
       (document (eikonal.file-io:make-tree-document :nodes (list block))))
  (call-with-document document formula nil 0
    (lambda (document session pane state formula)
      (declare (ignore pane))
      (let ((eikonal.math::*formula-edit-document* document))
        (eikonal.math:formula-editor-mark state))
      (let ((eikonal.math::*formula-edit-document* document))
        (eikonal.math:formula-editor-focus state formula '(0)))
      (check "block 内公式 exit 移动到公式后缝隙"
             (progn
               (eikonal.math:formula-editor-exit state :view-state
                                                 (eikonal.base:session-view-state session))
               (let ((caret (eikonal.base:view-state-caret
                             (eikonal.base:session-view-state session))))
                 (and (equalp #(0 1) (eikonal.document:document-position-path caret))
                      (zerop (eikonal.document:document-position-offset caret)))
                 )))
      (let ((range (eikonal.math::formula-node-range-in document formula)))
        (check "block 内公式 node-range 返回完整路径"
               (and range
                    (equalp #(0 0)
                            (eikonal.document:document-position-path
                             (eikonal.document:document-range-start range)))
                    (equalp #(0 1)
                            (eikonal.document:document-position-path
                             (eikonal.document:document-range-end range))))))
      (let* ((eikonal.math::*formula-edit-document* document)
             (state2 (eikonal.math:ensure-formula-edit-state
                      (eikonal.base:session-view-state session))))
        (eikonal.math:formula-editor-focus state2 formula '(0))
        (eikonal.math:formula-editor-mark state2)
        (eikonal.math:formula-editor-focus state2 formula '(1))
        (multiple-value-bind (start end)
            (eikonal.math::formula-document-range state2 document)
          (check "block 内公式 document-range 走公式路径"
                 (and start end
                      (equalp #(0 0)
                              (eikonal.document:document-position-path start))
                      (equalp #(0 0)
                              (eikonal.document:document-position-path end)))))
        (let ((node-range (eikonal.math::formula-edit-state-node-range
                           state2 document formula)))
          (check "block 内公式 edit-state-node-range 走完整路径"
                 (and node-range
                      (equalp #(0 0)
                              (eikonal.document:document-position-path
                               (eikonal.document:document-range-start node-range)))
                      (equalp #(0 1)
                              (eikonal.document:document-position-path
                               (eikonal.document:document-range-end node-range))))))))))

;;; ---------------------------------------------------------------------------
;;; 4. Esc：caret 守卫与退出后不再吞键
;;; ---------------------------------------------------------------------------

(multiple-value-bind (document formula)
    (formula-document
     (eikonal.math:seq (eikonal.math:var "x") (eikonal.math:var "y")))
  (call-with-document document formula '(0) 0
    (lambda (document session pane state formula)
      (declare (ignore document session pane formula))
      (let ((result (eikonal.math::formula-focus-escape-handler)))
        (check "Esc 在公式上退出"
               (and (eq 'eikonal.math::formula-editor-exit result)
                    (not (eikonal.math:formula-editor-active-p state)))
               (format nil "result=~s active=~s"
                       result (eikonal.math:formula-editor-active-p state))))
      (check "Esc 退出后不再吞键"
             (null (eikonal.math::formula-focus-escape-handler))))))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ FORMULA-SURFACE-MOVE：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-SURFACE-MOVE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-SURFACE-MOVE-FAILED~%") (uiop:quit 1)))
