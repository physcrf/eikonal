;;; check-math-symbol-delete-whole.lisp --- 数学符号（varepsilon）删除要整颗删掉。
;;;
;;; 用户 2026-12-26：「这里 e 接 tab 之后，按删除不是把 varepsilon 删除，而是删成了
;;; varepsilo，并且按删除会显示删除没被接受」。
;;; 公式里 `e' + Tab 装的是符号名 varepsilon 的符号；Backspace 把它当文本叶逐字符截名，
;;; 得到 `varepsilo' 这种不存在的符号（页面里就印成字符串）。符号表里的名字是一颗字形，
;;; 删除应当整颗删掉（序列里摘掉该格）。自己敲的标识符（不在符号表里）仍按字符编辑。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-math-symbol-delete-whole.lisp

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

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)
(defvar *diag* "")

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push name *failed*))
  (format t "~&@@@ ~:[FAIL~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun probe-state ()
  "A sequence formula `d t = <empty>' with the last cell focused."
  (let ((state (ensure-formula-edit-state (eikonal.editor.api:make-view-state))))
    (formula-editor-focus state
                          (make-math-formula (seq (upright "d") #\t #\= (empty)))
                          (list 3))
    state))

(defun probe-expression (state)
  "The formula's expression as a sexp, e.g. (LIST (UPRIGHT \"d\") T = X)."
  (formula-expression (formula-edit-state-formula state)))

(defun probe-text (state)
  (let ((*print-case* :downcase))
    (prin1-to-string (probe-expression state))))

(defun probe-short (state)
  (let ((text (probe-text state)))
    (subseq text 0 (min 80 (length text)))))

(handler-case
    (progn
      ;; 1. e + Tab 装 varepsilon，再 Backspace：整颗符号删掉，不留 (EMPTY)，不截名。
      (let ((state (probe-state)))
        (formula-editor-type-character state #\e)
        (formula-editor-complete-variant state)
        (let ((text (probe-text state)))
          (check "e + Tab 装的是 varepsilon"
                 (search "varepsilon" text)
                 (probe-short state)))
        (let* ((formula (formula-edit-state-formula state))
               (value (formula-path-value (formula-node formula) (list 3)))
               (leaf (formula-text-leaf-value value)))
          ;; The GUI caret sits at the end of the installed name (that is why
          ;; Backspace used to trim its last character into `varepsilo').
          (formula-editor-focus state formula (list 3) (length leaf))
          (setf *diag* (format nil "off=~a"
                               (formula-text-offset state leaf)))
          (formula-editor-backspace state)
          (let ((text (probe-text state)))
            (check "Backspace 整颗删掉 varepsilon（不再截成 varepsilo）"
                   (and (not (search "varepsilon" text))
                        (not (search "empty" text))
                        (search "=" text)
                        (= 4 (length (probe-expression state))))
                   (probe-short state)))))
      ;; 2. Delete（前向）同样整颗删掉。
      (let ((state (probe-state)))
        (formula-editor-type-character state #\e)
        (formula-editor-complete-variant state)
        (formula-editor-focus state (formula-edit-state-formula state) (list 3) 0)
        (formula-editor-delete-key state :forward)
        (let ((text (probe-text state)))
          (check "Delete 也整颗删掉 varepsilon"
                 (and (not (search "varepsil" text))
                      (not (search "empty" text))
                      (= 4 (length (probe-expression state))))
                 (probe-short state))))
      ;; 3. 文本叶（UPRIGHT "xy"）仍逐字符删：只有符号表里的字形名才整颗删。
      (let ((state (ensure-formula-edit-state (eikonal.editor.api:make-view-state))))
        (formula-editor-focus state
                              (make-math-formula (seq (upright "d") (upright "xy")))
                              (list 1) 2)
        (formula-editor-backspace state)
        (let ((text (probe-text state)))
          (check "文本叶仍逐字符删（\"xy\" → \"x\"）"
                 (and (search "\"x\"" text) (not (search "\"xy\"" text)))
                 (probe-short state))))
      ;; 4. Tab 变体装出的其它符号表字形（beth、mathd、mathcatalan 等，来自
      ;;    *EXTRA-SYMBOLS* / *COMPOSITE-SYMBOLS* / *SYMBOLS-UNICODE*）同样按整颗删：
      ;;    删除判定必须和安装侧用同一张名字表（user 2026-12-26：「还会出现按 BS，
      ;;    删除前一个字符的情况」）。
      (let ((trimmed '()))
        (loop for code from (char-code #\a) to (char-code #\z) do
          (loop for times from 1 to 5 do
            (let* ((state (probe-state))
                   (key (code-char code)))
              (formula-editor-type-character state key)
              (loop repeat times do (formula-editor-complete-variant state))
              (let* ((formula (formula-edit-state-formula state))
                     (value (formula-path-value (formula-node formula) (list 3)))
                     (name (nth-value 0 (formula-text-leaf-value value))))
                (when (and (stringp name) (> (length name) 1))
                  (formula-editor-focus state formula (list 3) (length name))
                  (formula-editor-backspace state)
                  ;; 删掉整格后是 `(LIST (UPRIGHT "d") T =)`，cdr 长 3；截名会多留一格。
                  (when (> (length (cdr (probe-expression state))) 3)
                    (push (format nil "~a~d:~a" key times name) trimmed)))))))
        (check "Tab 装出的多字符符号字形按一次 Backspace 整颗删掉"
               (null trimmed)
               (format nil "~{~a~^ ~}" (nreverse trimmed)))))
  (error (e)
    (incf *failures*)
    (push :error *failed*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ DIAG ~a~%" *diag*)
(format t "~&@@@ MATH-SYMBOL-DELETE-WHOLE-~a checks=~d failures=~d~@[ failed=~s~]~%"
        (if (zerop *failures*) "OK" "FAILED") *checks* *failures* *failed*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
