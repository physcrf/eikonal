;;; check-me3-math-input.lisp --- ME3 headless checks for math caret/edit address.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-me3-math-input.lisp
;;;
;;; Manual probe, not a gate.  It drives the headless formula editor state; UI
;;; caret geometry/real-window evidence is recorded in the task page.
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun fresh-state ()
  (eikonal.math:ensure-formula-edit-state
   (eikonal.editor.api:make-view-state)))

(defun expression-of (state)
  (eikonal.math:formula-expression
   (eikonal.math:formula-edit-state-formula state)))

;;; Bug 20261228-205618: typing inside a leaf must edit at the leaf's character
;;; offset, not replace the whole atom.
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:upright "bath")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil 1)
  (eikonal.math:formula-editor-type-character state #\x)
  (check "叶内 offset 1 键入插入而不是覆盖"
         (search "bxath" (format nil "~s" (expression-of state)))
         (format nil "~s" (expression-of state))))

;;; Bug 20261228-205931: deleting the nucleus of an accent removes the shell.
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:accent :hat #\H)))
       (state (fresh-state)))
  (dolist (path (eikonal.math::formula-content-leaf-paths
                 (eikonal.math:formula-node formula)))
    (format t "~&leaf path ~s value ~s~%" path
            (eikonal.math:formula-path-value
             (eikonal.math:formula-node formula) path)))
  (eikonal.math:formula-editor-focus state formula '(1) 1)
  (eikonal.math:formula-editor-backspace state)
  (check "BS 删除 accent 核后壳随之塌掉"
         (not (search "ACCENT" (format nil "~s" (expression-of state))))
         (format nil "~s" (expression-of state))))

;;; Bug 20261228-210623: M-f at a binary operator must not use it as the
;;; numerator; an empty numerator slot is the safe placeholder.
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a")
                                   #\+
                                   (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1) 0)
  (eikonal.math:formula-editor-wrap state :frac nil :numerator)
  (check "M-f 不把二元 + 收成分母/分子"
         (let ((text (format nil "~s" (expression-of state))))
           (and (search "(FRAC (EMPTY) (EMPTY))" text)
                (not (search "(FRAC +" text))))
         (format nil "~s" (expression-of state))))

;;; Bug 20261228-210104: DEL has an explicit formula-mode binding.
(check "公式模式键表有 DEL 绑定"
       (some (lambda (entry)
               (and (eq (first entry) 'eikonal.math:formula-forward-delete)
                    (some (lambda (gesture)
                            (equal gesture '(:delete)))
                          (second entry))))
             eikonal.math::+formula-key-bindings+)
       (format nil "~s" eikonal.math::+formula-key-bindings+))

(format t "~&@@@ ME3 ~d/~d 通过~%" (- *checks* *failures*) *checks*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
