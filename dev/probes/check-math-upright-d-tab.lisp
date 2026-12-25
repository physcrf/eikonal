;;; check-math-upright-d-tab.lisp --- 数学环境里 d + Tab 的变体里应有正体 d。
;;;
;;; 用户 2026-12-25：「数学环境里面 d 接 tab 里面应该有正体 d」。
;;; 变体表里原来给 d 的是 mathd，其字码点和斜体 d 相同（#x64），页面上看不出变化；
;;; 正体 d 在页模型里是 (uprt "d")，所以 d 的 Tab 圈应装上 math-upright 原子。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-math-upright-d-tab.lisp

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
(format t "~&@@@ 环境就绪~%") (finish-output)

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push name *failed*)
    (format t "~&@@@ FAIL ~a~@[ ~a~]~%" name detail))
  (finish-output)
  ok)

(defun fresh-state ()
  (eikonal.math:ensure-formula-edit-state
   (eikonal.editor.api:make-view-state)))

(defun tab-steps (times)
  "在一个空公式里键入 d，然后按 TIMES 次 Tab；返回每步的 (name value state)。"
  (let* ((state (fresh-state))
         (formula (eikonal.math:make-math-formula (eikonal.math:empty))))
    (eikonal.math:formula-editor-focus state formula nil)
    (eikonal.math:formula-editor-type-character state #\d)
    (loop repeat times
          collect (multiple-value-bind (name count index candidates)
                      (eikonal.math:formula-editor-complete-variant state)
                    (declare (ignore count index candidates))
                    (list name
                          (eikonal.math:formula-expression
                           (eikonal.math:formula-edit-state-formula state))
                          state)))))

(defun upright-d-form-p (form)
  (and (consp form)
       (string-equal "uprt" (symbol-name (first form)))
       (equal "d" (second form))))

(handler-case
    (let* ((first (first (tab-steps 1)))
           (second (nth 1 (tab-steps 2)))
           (third (nth 2 (tab-steps 3)))
           (fourth (nth 3 (tab-steps 4)))
           (value (second third))
           (page-form (ignore-errors
                        (eikonal.math::node->form
                         (eikonal.math::formula-node
                          (eikonal.math:formula-edit-state-formula (third third)))))))
      ;; 第 1、2 次 Tab 仍是 delta、partial（原有顺序不变）。
      (check "d + Tab 第一次是 delta"
             (equal "delta" (first first))
             (format nil "~s" (first first)))
      (check "d + Tab 第二次是 partial"
             (equal "partial" (first second))
             (format nil "~s" (first second)))
      ;; 第 3 次 Tab：正体 d —— math-upright 原子，页面形态 (uprt "d")。
      (check "d + Tab 第三次给出正体 d 变体"
             (and (consp (first third))
                  (eq :upright (first (first third)))
                  (equal "d" (second (first third))))
             (format nil "~s" (first third)))
      (check "d + Tab 第三次装入直立原子 (uprt \"d\")"
             (and (consp value)
                  (symbolp (first value))
                  (string= "UPRIGHT" (symbol-name (first value)))
                  (equal "d" (second value))
                  (upright-d-form-p page-form))
             (format nil "~s ~s" value page-form))
      ;; 第 4 次 Tab 回到 delta：正体 d 上仍按同一个 d 圈循环。
      (check "正体 d 上再 Tab 回到 delta"
             (and (equal "delta" (first fourth))
                  (eq 'delta (second fourth)))
             (format nil "~s ~s" (first fourth) (second fourth)))
      ;; 光标本来就落在一个已有的正体 d 上（没有键入串）：Tab 也能展开。
      (let* ((source (fresh-state))
             (formula (eikonal.math:make-math-formula (eikonal.math:empty)))
             (state (fresh-state)))
        (eikonal.math:formula-editor-focus source formula nil)
        (eikonal.math::formula-editor-replace-content
         source (eikonal.math:upright "d"))
        (eikonal.math:formula-editor-focus
         state (eikonal.math:formula-edit-state-formula source) nil)
        (multiple-value-bind (name)
            (eikonal.math:formula-editor-complete-variant state)
          (check "已有正体 d 上 Tab 展开为 delta"
                 (and (stringp name) (string= "delta" name))
                 (format nil "~s" name)))))
  (error (e)
    (incf *failures*)
    (push :error *failed*)
    (format t "~&@@@ ERROR: ~a~%" (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ MATH-UPRIGHT-D-TAB-~a checks=~d failures=~d~@[ failed=~s~]~%"
        (if (zerop *failures*) "OK" "FAILED")
        *checks* *failures* *failed*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
