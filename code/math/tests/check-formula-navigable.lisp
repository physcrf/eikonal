;;; check-formula-navigable.lisp --- FM2 S4c CE3：公式 scope 的纯层断言。
;;;
;;;   sbcl --non-interactive --load check-formula-navigable.lisp
;;;
;;; 不打开 frame：document + view-state + `*FORMULA-EDIT-DOCUMENT*` 就能激活公式
;;; 结构编辑，位置派生 scope 只看 view-state 与 document position。
;;; 覆盖：scope 身份/能力、focus-state/restore、:token 前后与边界、:subexpression
;;; down/up 与根上 exit、exit 后的父位置、退出后 scope 消失。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.math"))

(defvar *failures* 0)
(defvar *checks* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun same-position (a b)
  (and a b (eikonal.document:position= a b)))

(defun fixture ()
  (let ((formula (eikonal.math:make-math-formula
                  (eikonal.math:seq #\x #\= 1) :style :inline)))
    (values (eikonal.document:make-simple-document
             :nodes (list (eikonal.document:make-text-run "x")
                          (eikonal.document:make-inline-object formula)
                          (eikonal.document:make-text-run "y")))
            formula
            (eikonal.editor.api:make-view-state))))

(multiple-value-bind (document formula view-state) (fixture)
  (let ((state (eikonal.math:ensure-formula-edit-state view-state)))
    (let ((eikonal.math::*formula-edit-document* document))
      (eikonal.math:formula-editor-focus state formula nil)
      (eikonal.math:formula-editor-focus-child state 0))
    (let* ((caret (eikonal.editor.api:view-state-caret view-state))
           (navigable (eikonal.base:document-navigable-at
                       document caret :view-state view-state)))
      (check "公式内部位置派生 formula-navigable"
             (typep navigable 'eikonal.math::formula-navigable)
             (format nil "~s" (type-of navigable)))
      (check "capabilities (:token :subexpression)"
             (equal '(:token :subexpression)
                    (eikonal.focus:navigable-capabilities navigable)))
      (check "navigable-document 是根 document"
             (eq document (eikonal.focus:navigable-document navigable)))
      (let ((snapshot (eikonal.focus:navigable-focus-state navigable caret)))
        (check "focus-state 带 identity/node-path/path"
               (and (getf snapshot :formula)
                    (equalp (vector 1) (getf snapshot :node-path))
                    (getf snapshot :path)))
        (check "focus-state/restore 往返"
               (same-position
                (eikonal.focus:navigable-restore-focus-state navigable snapshot)
                caret)))
      (let* ((move (eikonal.focus:navigable-focus-move
                    navigable caret :forward :token))
             (position (eikonal.focus:location-position
                        (eikonal.focus:focus-move-location move))))
        (check ":token forward 换格、无边界"
               (and (null (eikonal.focus:focus-move-boundary move))
                    (not (same-position position caret)))
               (format nil "pos=~a" position)))
      (let ((navigable (eikonal.base:document-navigable-at
                        document (eikonal.editor.api:view-state-caret view-state)
                        :view-state view-state)))
        (let ((move (eikonal.focus:navigable-focus-move
                     navigable (eikonal.editor.api:view-state-caret view-state)
                     :backward :token)))
          (check ":token backward 换格"
                 (null (eikonal.focus:focus-move-boundary move)))))
      ;; 回到首格再 backward → :exit
      (let ((eikonal.math::*formula-edit-document* document))
        (eikonal.math:formula-editor-focus state formula nil)
        (eikonal.math:formula-editor-focus-child state 0))
      (let ((navigable (eikonal.base:document-navigable-at
                        document (eikonal.editor.api:view-state-caret view-state)
                        :view-state view-state)))
        (let ((move (eikonal.focus:navigable-focus-move
                     navigable (eikonal.editor.api:view-state-caret view-state)
                     :backward :token)))
          (check "首格 :token backward 边界 :exit"
                 (eq :exit (eikonal.focus:focus-move-boundary move)))))
      ;; 根上 up → :exit；根上 down 进子式
      (let ((eikonal.math::*formula-edit-document* document))
        (eikonal.math:formula-editor-focus state formula nil))
      (let* ((caret (eikonal.editor.api:view-state-caret view-state))
             (navigable (eikonal.base:document-navigable-at
                         document caret :view-state view-state))
             (move (eikonal.focus:navigable-focus-move
                    navigable caret :up :subexpression)))
        (check "根上 :subexpression up 边界 :exit"
               (eq :exit (eikonal.focus:focus-move-boundary move))))
      (let* ((caret (eikonal.editor.api:view-state-caret view-state))
             (navigable (eikonal.base:document-navigable-at
                         document caret :view-state view-state))
             (move (eikonal.focus:navigable-focus-move
                    navigable caret :down :subexpression))
             (position (eikonal.focus:location-position
                        (eikonal.focus:focus-move-location move))))
        (check "根上 :subexpression down 进子式"
               (and (null (eikonal.focus:focus-move-boundary move))
                    (not (same-position position caret)))))
      ;; exit：父 document + 公式后位置
      (let ((navigable (eikonal.base:document-navigable-at
                        document (eikonal.editor.api:view-state-caret view-state)
                        :view-state view-state)))
        (multiple-value-bind (parent exit-position)
            (eikonal.focus:navigable-exit navigable
                                          (eikonal.editor.api:view-state-caret view-state))
          (check "exit 返回 document + 公式后位置"
                 (and (eq parent document)
                      (same-position exit-position
                                     (eikonal.document:make-document-position 2 0))))))
      ;; 退出后 scope 消失
      (eikonal.math:formula-editor-exit state)
      (let ((navigable (eikonal.base:document-navigable-at
                        document (eikonal.editor.api:view-state-caret view-state)
                        :view-state view-state)))
        (check "退出结构编辑后不再是 formula scope"
               (not (typep navigable 'eikonal.math::formula-navigable)))))))

(format t "~&@@@ FORMULA-NAVIGABLE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-NAVIGABLE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-NAVIGABLE-FAILED~%") (uiop:quit 1)))
