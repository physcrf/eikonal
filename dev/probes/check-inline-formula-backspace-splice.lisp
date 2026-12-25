;;; check-inline-formula-backspace-splice.lisp --- 公式里退格删掉格子的最后一个字符后，
;;; 序列里的那个格子要摘掉，不能留下一个只占宽的 (EMPTY) 空槽。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-inline-formula-backspace-splice.lisp
;;;
;;; 用户 2026-12-25 报「光标在当前位置按 BS，虽然删除前面的 d，但是 d 的位置仍然显示为空格」。
;;; 页面上的公式是 `(seq #\- (uprt "i") (spc :thin) (uprt "d") #\τ)`：退格把 d 清成
;;; `(empty)`，空槽照常占宽却什么都不画，于是留下一个空格大的洞。
;;;
;;; 契约：序列（LIST）是可变元的，格子清空就摘掉；定元数槽位（FRAC/SUP/…）必须保留
;;; 空槽，否则结构不合法。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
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
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun form-of (expression)
  (eikonal.math::node->form
   (eikonal.math::formula-node
    (eikonal.math::make-math-formula expression))))

(defun backspace-at (expression path offset)
  "在 EXPRESSION 的 PATH 处以 OFFSET 回车一次，返回 (值 form 焦点路径)。"
  (let* ((formula (eikonal.math::make-math-formula expression))
         (state (eikonal.math::ensure-formula-edit-state
                 (eikonal.editor.api:make-view-state))))
    (eikonal.math::formula-editor-focus state formula path offset)
    (eikonal.math::formula-editor-backspace state)
    (values (eikonal.math::node->form
             (eikonal.math::formula-node
              (eikonal.math::formula-edit-state-formula-or-error state)))
            (eikonal.math::formula-edit-state-path state))))

  (handler-bind ((error (lambda (c)
                        (format t "~&@@@ 错误 ~a~%" c)
                        (format t "~&@@@ 错误位置 ~a~%" (with-output-to-string (s)
                                                          (sb-debug:print-backtrace :stream s :count 12)))
                        (finish-output)
                        (uiop:quit 2))))
  ;; 1. 序列中间的格子：`-i dτ` 退格后 d 连同位置一起消失，光标落在 τ 上。
  (multiple-value-bind (value path)
      (backspace-at (eikonal.math::seq (eikonal.math::upright "i")
                                       (eikonal.math::spacing :thin)
                                       (eikonal.math::upright "d")
                                       #\τ)
                    '(2 0) 1)
    (check "序列中间的 d 退格后格子摘掉"
           (equal value
                  (form-of (eikonal.math::seq (eikonal.math::upright "i")
                                              (eikonal.math::spacing :thin)
                                              #\τ)))
           (format nil "~s" value))
    (check "摘掉后光标落在下一个格子上"
           (equal path '(2))
           (format nil "~s" path)))
  ;; 2. 末尾格子：`d = t` 退格只摘 t，等号还在。
  (multiple-value-bind (value path)
      (backspace-at (eikonal.math::seq (eikonal.math::upright "d")
                                       #\=
                                       (eikonal.math::upright "t"))
                    '(2 0) 1)
    ;; 摘掉末尾格子后光标停在新的最后一格（等号），不是跳回公式开头
    ;; （user 2026-12-25：跳回开头会让下一次退格删掉最前面的 d）。
    (check "序列末尾的格子退格后摘掉，等号保留，光标停在等号上"
           (and (equal value
                       (form-of (eikonal.math::seq (eikonal.math::upright "d") #\=)))
                (equal path '(1)))
           (format nil "~s ~s" value path)))
  ;; 3. 只有一个格子的序列：删空后退回空槽而不是坏结构。
  (multiple-value-bind (value)
      (backspace-at (eikonal.math::seq (eikonal.math::upright "a")
                                       (eikonal.math::upright "b"))
                    '(0 0) 1)
    (check "两格序列删第一格后只剩第二格"
           (equal value (form-of (eikonal.math::upright "b")))
           (format nil "~s" value)))
  ;; 4. 定元数槽位：分式分子清空仍保留 (EMPTY)。
  (multiple-value-bind (value)
      (backspace-at (eikonal.math::seq
                     (eikonal.math::upright "d")
                     (eikonal.math::frac (eikonal.math::var "a")
                                         (eikonal.math::var "b")))
                    '(1 0) 1)
    (check "分式分子清空保留空槽"
           (and (consp value)
                (eq (first value) 'eikonal.math::seq)
                (equal (third value)
                       (list 'eikonal.math:frac
                             (list 'eikonal.math:empty)
                             #\b)))
           (format nil "~s" value))))

(format t "~&@@@ BACKSPACE-SPLICE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ BACKSPACE-SPLICE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ BACKSPACE-SPLICE-FAILED~%") (uiop:quit 1)))
