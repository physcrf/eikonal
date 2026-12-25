;;; check-inline-formula-backspace-caret.lisp --- 公式里退格后光标要停在剪口上，
;;; 不能跳回公式开头；序列里的格子删空就摘掉，不留只占宽的 (EMPTY) 空槽。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-inline-formula-backspace-caret.lisp
;;;
;;; 用户 2026-12-25 报：页面公式 `dt = δ` 里退格，光标跳到了公式最前面，于是再按
;;; 退格删的是最前面的 d 而不是 t（「删到等号的时候，再按 BS，删除的最前面的 d，
;;; 而不是 t」）。原因：
;;;   1. 序列末尾的格子被摘掉后，焦点落在父序列路径 offset 0（= 公式开头）；
;;;   2. 单个字符的格子走 CLEAR-CELL 写成 (EMPTY)，再由 COLLAPSE-EMPTY-SLOT
;;;      摘掉后同样把焦点放回父路径 offset 0；
;;;   3. 分支 2b 把「原子格」（`#\=`）一律当成光标在其左缘，所以光标在等号右边
;;;      时退格删的是前一个格 `t`。
;;; 契约：光标右边的退格删光标左边的那个格；摘掉第 k 格后，光标落在顶上来的第 k
;;; 格的开头；摘的是最后一格时落在新的最后一格的末尾。永远不落在父路径 offset 0。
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

(defun backspace-n-at (expression path offset n)
  "在 EXPRESSION 的 PATH 处以 OFFSET 连续回车 N 次，返回 (值 form 焦点路径 焦点偏移)。"
  (let* ((formula (eikonal.math::make-math-formula expression))
         (state (eikonal.math::ensure-formula-edit-state
                 (eikonal.editor.api:make-view-state))))
    (eikonal.math::formula-editor-focus state formula path offset)
    (dotimes (i n)
      (eikonal.math::formula-editor-backspace state))
    (values (eikonal.math::node->form
             (eikonal.math::formula-node
              (eikonal.math::formula-edit-state-formula-or-error state)))
            (eikonal.math::formula-edit-state-path state)
            (eikonal.math::formula-edit-state-offset state))))

(defun dt-delta ()
  (eikonal.math::seq (eikonal.math::upright "d") #\t #\= #\δ))

(defun dt ()
  (eikonal.math::seq (eikonal.math::upright "d") #\t))

(defun d-only ()
  ;; ME1 §3.1.1：序列只剩一格时塌成该格；不再保留 (LIST (UPRT "d")) 壳。
  (eikonal.math::upright "d"))

(defun dt-delta-no-eq ()
  (eikonal.math::seq (eikonal.math::upright "d") #\t #\δ))

(defun d-eq-delta ()
  (eikonal.math::seq (eikonal.math::upright "d") #\= #\δ))

(handler-bind ((error (lambda (c)
                        (format t "~&@@@ 错误 ~a~%" c)
                        (format t "~&@@@ 错误位置 ~a~%" (with-output-to-string (s)
                                                          (sb-debug:print-backtrace :stream s :count 12)))
                        (finish-output)
                        (uiop:quit 2))))
  ;; 1. 光标在 δ 末尾：退格摘掉 δ，光标落在新的最后一格 `=` 的末尾。
  (multiple-value-bind (value path offset) (backspace-n-at (dt-delta) '(3) 1 1)
    (check "δ 末尾退格：δ 整格摘掉"
           (equal value (form-of (eikonal.math::seq
                                  (eikonal.math::upright "d") #\t #\=)))
           (format nil "~s" value))
    (check "δ 末尾退格：光标停在等号末尾而不是公式开头"
           (and (equal path '(2)) (eql offset 1))
           (format nil "~s ~s" path offset)))
  ;; 2. 光标在等号右边再退格：摘掉等号，光标落在 t 的末尾。
  (multiple-value-bind (value path offset) (backspace-n-at (dt-delta) '(3) 1 2)
    (check "等号右边退格：等号摘掉，t 保留"
           (equal value (form-of (dt)))
           (format nil "~s" value))
    (check "等号右边退格：光标停在 t 的末尾（不是最前面的 d）"
           (and (equal path '(1)) (eql offset 1))
           (format nil "~s ~s" path offset)))
  ;; 3. 再退格：摘掉 t，光标落在 d 的末尾，最前面的 d 还在。
  (multiple-value-bind (value path offset) (backspace-n-at (dt-delta) '(3) 1 3)
    (check "t 末尾退格：只摘掉 t，最前面的 d 还在"
           (equal value (form-of (d-only)))
           (format nil "~s" value))
    (check "t 末尾退格：序列塌成 d，光标停在 d 的末尾"
           (and (null path) (eql offset 1))
           (format nil "~s ~s" path offset)))
  ;; 4. 光标在 δ 开头：退格摘掉前面一格（等号），不留 (EMPTY) 空槽。
  (multiple-value-bind (value path offset) (backspace-n-at (dt-delta) '(3) 0 1)
    (check "δ 开头退格：等号摘掉且不留空槽"
           (equal value (form-of (dt-delta-no-eq)))
           (format nil "~s" value))
    (check "δ 开头退格：光标停在顶上来的 δ 开头"
           (and (equal path '(2)) (eql offset 0))
           (format nil "~s ~s" path offset)))
  ;; 5. 序列中间的等号左边：退格摘掉前面的 t，等号与 δ 都还在。
  (multiple-value-bind (value path offset) (backspace-n-at (dt-delta) '(2) 0 1)
    (check "中间格子退格：前面的 t 摘掉且不留空槽"
           (equal value (form-of (d-eq-delta)))
           (format nil "~s" value))
    (check "中间格子退格：光标停在顶上来那一格的开头"
           (and (equal path '(1)) (eql offset 0))
           (format nil "~s ~s" path offset))))

(format t "~&@@@ BACKSPACE-CARET：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ BACKSPACE-CARET-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ BACKSPACE-CARET-FAILED~%") (uiop:quit 1)))
