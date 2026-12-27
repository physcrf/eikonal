;;; check-math-cell-prepend.lisp --- 删格后输入原子另起一格，不吞掉下一格。
;;;
;;; 用户 2026-12-27：`(seq (upright "d") #\t #\= #\δ #\t)` 里 Backspace 删掉直立 d，
;;; 再输入 `d` 按 Tab 得 δ，后面的 `t` 不见了。修复后 `t = δt` -> `dt = δt` -> `δt = δt`。
;;;
;;; 回归面：删口左边是任意下一格（变量/标识符/数字/TEXT/算符/复合节点），键入的
;;; 是任意原子（字母/数字/符号表字形）时，都必须在删口新建一格；下一格是空槽时
;;; 原地填槽，不再多插一格。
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

(defun tail-after-delete-type (tail character)
  "删掉 `(upright \"d\") + TAIL' 的首格，再在删口键入 CHARACTER，返回页面形式。"
  (let* ((state (ensure-formula-edit-state (eikonal.editor.api:make-view-state)))
         (formula (make-math-formula
                   (apply #'seq (cons (upright "d") tail)))))
    (formula-editor-focus state formula (list 0) 1)
    (formula-editor-delete-key state :backward)
    (formula-editor-type-character state character)
    (node->form (ensure-formula-node
                 (formula-node (formula-edit-state-formula state))))))

(defun check-prepend (label tail character expected)
  (let ((actual (tail-after-delete-type tail character))
        (wanted (node->form (ensure-formula-node
                             (apply #'seq expected)))))
    (expect label (equal actual wanted)
            (format nil "expected ~s, got ~s" wanted actual))))

(handler-case
    (progn
      ;; 原始用户场景：d 被删后 d + Tab 应变成 δ，t 不能丢。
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

      ;; 原子字符 × 下一格种类的矩阵：每次都必须保住下一格。
      (check-prepend "数字在变量前新建格" (list #\t) #\2 (list 2 #\t))
      (check-prepend "数字在算符前新建格" (list #\= #\t) #\2 (list 2 #\= #\t))
      (check-prepend "字母在算符前新建格" (list #\= #\t) #\d (list #\d #\= #\t))
      (check-prepend "数字在标识符前新建格" (list "abc" #\t) #\2 (list 2 "abc" #\t))
      (check-prepend "字母在 TEXT 前新建格"
                     (list (text "abc") #\t) #\x
                     (list #\x (text "abc") #\t))
      (check-prepend "字母在数字前新建格" (list 23 #\t) #\x (list #\x 23 #\t))
      (check-prepend "字母在复合节点前新建格"
                     (list (frac #\a #\b) #\t) #\x
                     (list #\x (frac #\a #\b) #\t))
      (check-prepend "符号表字形在变量前新建格"
                     (list #\t) #\∞ (list #\∞ #\t))
      (check-prepend "符号表字形在算符前新建格"
                     (list #\= #\t) #\∞ (list #\∞ #\= #\t))
      (check-prepend "反斜杠在变量前新建格"
                     (list #\t) #\\ (list (text "\\") #\t))
      (check-prepend "斜杠在变量前新建格"
                     (list #\t) #\/ (list #\/ #\t))
      (check-prepend "逗号在变量前新建格"
                     (list #\t) #\, (list #\, #\t))
      (check-prepend "逗号在算符前新建格"
                     (list #\= #\t) #\, (list #\, #\= #\t))
      (check-prepend "两格序列删首格后，剩余算符前也能新建格"
                     (list #\=) #\d (list #\d #\=))
      (check-prepend "两格序列删首格后，剩余 TEXT 前也能新建格"
                     (list (text "abc")) #\x (list #\x (text "abc")))
      (check-prepend "(EMPTY) 空槽原地填槽，不再多插一格"
                     (list (empty) #\t) #\d (list #\d #\t)))
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ CELL-PREPEND ~a failures=~d~%"
        (if (zerop *failures*) "OK" "FAILED") *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
