;;; MI3.0：typed-run 的输入状态盘点/残留审计。
;;;
;;;   sbcl --non-interactive --load check-input-state.lisp
;;;
;;; 本文件不测“公式长得对不对”（那在 check-formula-input 等），只测**状态机卫生**：
;;; 哪些瞬时槽在一段 token 结束后必须复位，哪些会保留、为什么保留。保留项单独
;;; 断言并标注为 MI3.3 的待收口项，避免以后悄悄改变时没有信号。
;;;
;;; 现状（2026-11-25 盘点）：
;;; - 模板安装（sqrt/text/…）、边界 finalize 与退格到空都会清 typing/typing-path；
;;;   2026-11-25 起 FINALIZE-TYPING 在提交后不再把 TEXT 写回 typing（MI3.3 的
;;;   “一次 commit 结束这段 token”），因此 FLUSH-TYPING 不再重复提交同一段；
;;; - headless 测试没有文档光标，PATH 与 TYPING-PATH 都是 NIL，无法断言“跟住焦点”；
;;;   本文件只断言“typing 为空时 typing-path 必须为空”这一条不依赖文档。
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

(defun fresh-state (&optional (initial (eikonal.math:empty)))
  (let* ((formula (eikonal.math:make-math-formula initial))
         (state (eikonal.math:ensure-formula-edit-state
                 (eikonal.editor.api:make-view-state))))
    (eikonal.math:formula-editor-focus state formula nil)
    state))

(defun typed (state string)
  (loop for character across string
        do (eikonal.math:formula-editor-type-character state character))
  state)

(defun expression-of (state)
  (eikonal.math:formula-expression
   (eikonal.math:formula-edit-state-formula state)))

(defun typing (state)
  (or (eikonal.math:formula-edit-state-typing state) ""))

(defun typing-path (state)
  (eikonal.math::formula-edit-state-typing-path state))

(defun pending-text (state)
  (eikonal.math::formula-edit-state-pending-text state))

(defun space-pending-p (state)
  (eikonal.math::formula-edit-state-space-pending state))

(defun factor-active-p (state)
  (eikonal.math::formula-edit-state-factor-active-p state))

(defun stale-typing-path-p (state)
  "typing 为空但 typing-path 还指着旧格时真（不依赖文档光标的不变量）。"
  (and (zerop (length (typing state)))
       (typing-path state)))

(defun check-core-clean (label state)
  (check (format nil "~a：typing 为空时没有 stale typing-path" label)
         (null (stale-typing-path-p state))
         (format nil "typing=~s typing-path=~s pending=~s"
                 (typing state) (typing-path state) (pending-text state)))
  (check (format nil "~a：无因子上下文残留" label)
         (null (factor-active-p state))
         (format nil "factor-active=~s" (factor-active-p state))))

;;; ---------------------------------------------------------------------------
;;; 1. 初始状态
;;; ---------------------------------------------------------------------------

(let ((state (fresh-state)))
  (check "空公式初始 typing 为空" (zerop (length (typing state)))
         (format nil "~s" (typing state)))
  (check "空公式初始没有 typing-path" (null (typing-path state))
         (format nil "~s" (typing-path state)))
  (check "空公式初始没有 space-pending" (null (space-pending-p state))
         (format nil "~s" (space-pending-p state)))
  (check "空公式初始没有 factor 上下文" (null (factor-active-p state))
         (format nil "~s" (factor-active-p state))))

;;; ---------------------------------------------------------------------------
;;; 2. 裸键入 -> 边界确认；记录 finalize 的 typing 保留行为
;;; ---------------------------------------------------------------------------

(let ((state (fresh-state)))
  (typed state "a")
  (check "键入 a 时 typing 是 a" (string= "a" (typing state))
         (format nil "~s" (typing state)))
  (check "键入 a 后没有 pending-text" (zerop (length (pending-text state)))
         (format nil "~s" (pending-text state)))
  (let ((result (eikonal.math:formula-editor-finalize-typing state)))
    (check "a 的边界确认返回 :VALUE" (eq result :value)
           (format nil "~s" result))
    (check "a 的边界确认结束这段 token（typing 清空）"
           (zerop (length (typing state)))
           (format nil "~s" (typing state)))
    (check "a 的边界确认后没有 typing-path" (null (typing-path state))
           (format nil "~s" (typing-path state))))
  (check-core-clean "a 边界确认后" state)
  (check "a 边界确认后是符号 A"
         (and (symbolp (expression-of state))
              (string= "A" (symbol-name (expression-of state))))
         (format nil "~s" (expression-of state))))

;;; finalize 之后 typing 已空：再次 flush 必须什么都不做（旧实现的重复提交）。
(let ((state (fresh-state)))
  (typed state "a")
  (eikonal.math::formula-editor-flush-typing state)
  (let ((expression (expression-of state)))
    (eikonal.math::formula-editor-flush-typing state)
    (check "重复 flush 不再提交同一段 token"
           (and (zerop (length (typing state)))
                (equal expression (expression-of state)))
           (format nil "typing=~s expr=~s" (typing state)
                   (expression-of state)))))

(let ((state (fresh-state)))
  (typed state "foo")
  (eikonal.math:formula-editor-finalize-typing state)
  (check-core-clean "foo 边界确认后" state)
  (check "foo 边界确认后是符号 FOO"
         (and (symbolp (expression-of state))
              (string= "FOO" (symbol-name (expression-of state))))
         (format nil "~s" (expression-of state))))

;;; ---------------------------------------------------------------------------
;;; 3. 模板安装：typing 必须清掉
;;; ---------------------------------------------------------------------------

(let ((state (fresh-state)))
  (typed state "sqrt")
  (check "sqrt 安装模板后 typing 清空" (zerop (length (typing state)))
         (format nil "~s" (typing state)))
  (check "sqrt 安装模板后没有 typing-path" (null (typing-path state))
         (format nil "~s" (typing-path state)))
  (check-core-clean "sqrt 安装模板后" state)
  (check "sqrt 是模板而不是符号"
         (consp (expression-of state))
         (format nil "~s" (expression-of state))))

(let ((state (fresh-state)))
  (typed state "cos")
  (check-core-clean "cos 键入中（延后模板）" state)
  (eikonal.math:formula-editor-finalize-typing state)
  (check "cos 边界确认后 typing 清空" (zerop (length (typing state)))
         (format nil "~s" (typing state)))
  (check-core-clean "cos 边界确认后" state))

(let ((state (fresh-state)))
  (typed state "sinx")
  (check "sinx 拆模板后 typing 只剩余文 x" (string= "x" (typing state))
         (format nil "~s" (typing state)))
  (check-core-clean "sinx 拆模板后" state)
  (check "sinx 拆成模板包含 X"
         (search "SIN" (format nil "~s" (expression-of state)))
         (format nil "~s" (expression-of state))))

;;; ---------------------------------------------------------------------------
;;; 4. Space / Tab / 运算符边界
;;; ---------------------------------------------------------------------------

(let ((state (fresh-state)))
  (typed state "a")
  (eikonal.math:formula-editor-type-character state #\Space)
  (check "Space 后 space-pending 置位" (space-pending-p state)
         (format nil "space-pending=~s" (space-pending-p state)))
  (check "Space 后 finalize 结束这段 token（typing 清空）"
         (zerop (length (typing state)))
         (format nil "~s" (typing state)))
  (check "Space 后没有 stale typing-path" (null (stale-typing-path-p state))
         (format nil "~s" (typing-path state)))
  (eikonal.math::formula-editor-confirm-space state)
  (check "Tab 确认间距后 space-pending 清空" (null (space-pending-p state))
         (format nil "~s" (space-pending-p state)))
  (check "Tab 确认间距后 typing 为空" (zerop (length (typing state)))
         (format nil "~s" (typing state)))
  (check-core-clean "Tab 确认间距后" state)
  (check "Tab 确认后公式里有 SPACING"
         ;; 打印的是**旧 quoted-list 视图**（SPACING），不是页面形式（spc）。
         (search "SPACING" (format nil "~s" (expression-of state)))
         (format nil "~s" (expression-of state))))

(let ((state (fresh-state)))
  (typed state "a+p")
  (check "a+p 键入中允许 typing=p" (string= "p" (typing state))
         (format nil "~s" (typing state)))
  (eikonal.math:formula-editor-finalize-typing state)
  (check-core-clean "a+p 边界确认后" state))

(let ((state (fresh-state)))
  (typed state "a mod b")
  (eikonal.math:formula-editor-finalize-typing state)
  (check-core-clean "a mod b 词运算符后" state)
  (check "a mod b 是词运算符结构"
         (search "MOD" (format nil "~s" (expression-of state)))
         (format nil "~s" (expression-of state))))

;;; ---------------------------------------------------------------------------
;;; 5. 退格收尾（不许把旧 typing-path 留下）
;;; ---------------------------------------------------------------------------

(let ((state (fresh-state)))
  (typed state "ab")
  (eikonal.math:formula-editor-backspace state)
  (eikonal.math:formula-editor-backspace state)
  (check "ab 退两格后 typing 为空" (zerop (length (typing state)))
         (format nil "~s" (typing state)))
  (check "ab 退两格后没有 stale typing-path" (null (stale-typing-path-p state))
         (format nil "~s" (typing-path state)))
  (check-core-clean "ab 退两格后" state)
  (check "ab 退两格后回到空槽"
         (search "EMPTY" (format nil "~s" (expression-of state)))
         (format nil "~s" (expression-of state))))

(let ((state (fresh-state)))
  (typed state "cos")
  (eikonal.math:formula-editor-finalize-typing state)
  (eikonal.math:formula-editor-backspace state)
  (check-core-clean "cos 模板退格后" state))

;;; ---------------------------------------------------------------------------
;;; 6. 文本模板：text-entry 是有意保留的状态
;;; ---------------------------------------------------------------------------

(let ((state (fresh-state)))
  (typed state "text")
  (eikonal.math:formula-editor-finalize-typing state)
  (check "text 模板安装后 typing 为空" (zerop (length (typing state)))
         (format nil "~s" (typing state)))
  (check "text 模板安装后 text-entry 指向内容格"
         (equal (eikonal.math::formula-edit-state-text-entry state) '(0))
         (format nil "text-entry=~s path=~s"
                 (eikonal.math::formula-edit-state-text-entry state)
                 (eikonal.math:formula-edit-state-path state))))

(report-audit :label "MI3 输入状态残留")
(if (zerop *failures*)
    (progn (format t "~&@@@ INPUT-STATE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ INPUT-STATE-FAILED~%") (uiop:quit 1)))
