;;; check-math-cell-prepend.lisp --- 删格后输入字母另起一格，不吞掉下一格。
;;;
;;; 用户 2026-12-27：`(seq (upright "d") #\t #\= #\δ #\t)` 里 Backspace 删掉直立 d，
;;; 再输入 `d` 按 Tab 得 δ，后面的 `t` 不见了。修复后 `t = δt` -> `dt = δt` -> `δt = δt`。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-math-cell-prepend.lisp

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t)
      (ql:quickload "eikonal.math" :silent t))
  (error (e)
    (format t "~&@@@ ERROR-LOAD: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1)))

(in-package :eikonal.math)

(defvar *failures* 0)

(defun expect (name ok detail)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[FAIL~;ok~] ~a ~a~%" ok name detail)
  (finish-output))

(handler-case
    (let* ((state (ensure-formula-edit-state (eikonal.editor.api:make-view-state)))
           (formula (make-math-formula (seq (upright "d") #\t #\= #\δ #\t)))
           (root (lambda ()
                   (ensure-formula-node
                    (formula-node (formula-edit-state-formula state)))))
           after-delete after-type after-variant)
      (formula-editor-focus state formula (list 0) 1)
      (formula-editor-delete-key state :backward)
      (setf after-delete (funcall root))
      (formula-editor-type-character state #\d)
      (setf after-type (funcall root))
      (formula-editor-complete-variant state)
      (setf after-variant (funcall root))
      (expect "delete leaves t=δt"
              (equal (node->form after-delete)
                     (node->form (ensure-formula-node (seq #\t #\= #\δ #\t))))
              (prin1-to-string (node->form after-delete)))
      (expect "typing d keeps t: dt=δt"
              (equal (node->form after-type)
                     (node->form (ensure-formula-node (seq #\d #\t #\= #\δ #\t))))
              (prin1-to-string (node->form after-type)))
      (expect "Tab delta keeps t: δt=δt"
              (equal (node->form after-variant)
                     (node->form (ensure-formula-node (seq #\δ #\t #\= #\δ #\t))))
              (prin1-to-string (node->form after-variant))))
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ CELL-PREPEND ~a failures=~d~%"
        (if (zerop *failures*) "OK" "FAILED") *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
