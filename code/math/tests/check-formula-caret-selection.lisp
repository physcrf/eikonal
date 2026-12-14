;;; MI1 M3：公式内的光标/选区/按键（Delete 方向、复合格追加因子、Shift 扩选、Esc）。
;;;
;;;   sbcl --non-interactive --load check-formula-caret-selection.lisp
;;;
;;; 需要 frame 的部分（Esc 处理器、Shift+箭头走 document surface）在这里只验登记与
;;; 模型侧语义；离屏 surface 的整链路由 eikonal.eikon 的 surface 测试覆盖。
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


(defun fresh-state ()
  (eikonal.math:ensure-formula-edit-state (eikonal.editor.api:make-view-state)))

(defun state-for (expression &optional path offset)
  (let ((formula (eikonal.math:make-math-formula expression))
        (state (fresh-state)))
    (if offset
        (eikonal.math:formula-editor-focus state formula path offset)
        (eikonal.math:formula-editor-focus state formula path))
    (values formula state)))

(defun expression-of (state)
  (eikonal.math:formula-expression
   (eikonal.math:formula-edit-state-formula state)))

;;; ---------------------------------------------------------------------------
;;; 1. Delete 是前向删除
;;; ---------------------------------------------------------------------------

(multiple-value-bind (formula state) (state-for (eikonal.math:text "abc") nil 1)
  (declare (ignore formula))
  (eikonal.math:formula-editor-forward-delete state)
  (check "文本叶里 Delete 删右边的字符"
         (equal (expression-of state) '(text "ac"))
         (format nil "~s" (expression-of state)))
  (check "Delete 之后 offset 不动"
         (= (eikonal.math:formula-edit-state-offset state) 1)
         (format nil "~d" (eikonal.math:formula-edit-state-offset state))))

(multiple-value-bind (formula state) (state-for (eikonal.math:text "ab") nil 1)
  (declare (ignore formula))
  (eikonal.math:formula-editor-delete-key state :forward)
  (check "inline-object-delete :forward 走前向删除"
         (equal (expression-of state) '(text "a"))
         (format nil "~s" (expression-of state))))

(multiple-value-bind (formula state) (state-for (eikonal.math:text "ab") nil 1)
  (declare (ignore formula))
  (eikonal.math:formula-editor-delete-key state :backward)
  (check "inline-object-delete :backward 仍是退格"
         (equal (expression-of state) '(text "b"))
         (format nil "~s" (expression-of state))))

(multiple-value-bind (formula state) (state-for (eikonal.math:text "a") nil 1)
  (declare (ignore formula))
  (eikonal.math:formula-editor-forward-delete state)
  (check "删空文本叶变成空槽"
         (equal (expression-of state) '(empty))
         (format nil "~s" (expression-of state))))

;;; ---------------------------------------------------------------------------
;;; 2. 复合格上打字 = 追加因子（不再吞键）
;;; ---------------------------------------------------------------------------

(multiple-value-bind (formula state) (state-for (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b")) nil)
  (declare (ignore formula))
  (eikonal.math:formula-editor-type-character state #\c)
  (check "复合格上打字追加因子"
         (equal (expression-of state) '(list (frac a b) c))
         (format nil "~s" (expression-of state)))
  (check "追加后焦点在新因子上"
         (equal (eikonal.math:formula-edit-state-path state) '(1))
         (format nil "~s" (eikonal.math:formula-edit-state-path state))))

;;; ---------------------------------------------------------------------------
;;; 3. 选区：Shift+方向键的模型语义（锚点 + 移动 = 选区）
;;; ---------------------------------------------------------------------------

(multiple-value-bind (formula state) (state-for (eikonal.math:plus #\a #\b) '(0))
  (declare (ignore formula))
  (check "选区端点（0）可标记"
         (equal (eikonal.math:formula-editor-mark state) '(0)))
  (eikonal.math:formula-editor-focus
   state (eikonal.math:formula-edit-state-formula state) '(1))
  (check "标记 + 移动形成 (0)(1) 选区"
         (equal (eikonal.math:formula-selection-paths state) '((0) (1)))
         (format nil "~s" (eikonal.math:formula-selection-paths state)))
  (check "跨格选区的包装路径是共同父式（根）"
         (multiple-value-bind (path found-p)
             (eikonal.math:formula-selection-subexpression-path state)
           (and found-p (null path)))))

(multiple-value-bind (formula state) (state-for (eikonal.math:plus #\a #\b) '(0))
  (declare (ignore formula))
  (eikonal.math:formula-editor-mark state)
  (eikonal.math:formula-editor-focus
   state (eikonal.math:formula-edit-state-formula state) '(1))
  (check "Shift+方向键的协议方法在框架里是可选扩展"
         (null (eikonal.editor.api:inline-object-extend-selection
                (make-instance 'eikonal.rich-text:rich-text :text "x")
                :right))
         "默认实现不消费"))

;;; ---------------------------------------------------------------------------
;;; 4. Esc：公式焦点下退出公式（注册的 Esc 处理器）
;;; ---------------------------------------------------------------------------

(check "Esc 处理器没有活动公式时返回 NIL"
       (null (eikonal.math::formula-focus-escape-handler)))

;;; ---------------------------------------------------------------------------
;;; 5. 算符格（等号/加号…）的左右两个落点 + 光标高度（用户 2026-12-05）
;;; ---------------------------------------------------------------------------

(defun caret-box-of (formula state)
  "当前焦点的 caret 盒，像素：(values x top bottom)。"
  (multiple-value-list
   (eikonal.math::formula-caret-local-box
    formula
    (eikonal.math:formula-edit-state-path state)
    (eikonal.math:formula-edit-state-offset state)
    nil
    (eikonal.math::formula-edit-state-atom-caret-start-p state))))

(defun caret-height (formula state)
  (destructuring-bind (x top bottom) (caret-box-of formula state)
    (declare (ignore x))
    (and top bottom (- bottom top))))

(multiple-value-bind (formula state) (state-for (eikonal.math:seq #\ε #\= #\µ) '(1))
  ;; 焦点在 `=` 时 caret 在它的右边缘。
  (let ((right-x (first (caret-box-of formula state))))
    (eikonal.math::formula-editor-spatial-move state :left)
    (let ((left-x (first (caret-box-of formula state))))
      (check "算符格里按左先到它自己的左边缘"
             (and (equal (eikonal.math:formula-edit-state-path state) '(1))
                  (< left-x right-x))
             (format nil "left=~s right=~s" left-x right-x))
      (eikonal.math::formula-editor-spatial-move state :right)
      (check "再按右回到算符格的右边缘（左右对称）"
             (and (equal (eikonal.math:formula-edit-state-path state) '(1))
                  (= (first (caret-box-of formula state)) right-x))
             (format nil "~s" (caret-box-of formula state)))
      (eikonal.math::formula-editor-spatial-move state :left)
      (eikonal.math::formula-editor-spatial-move state :left)
      (check "从左边缘再按左才离开算符格，落到前一叶"
             (equal (eikonal.math:formula-edit-state-path state) '(0))
             (format nil "~s" (eikonal.math:formula-edit-state-path state))))))

;; 等号的墨只有 0.39em，旁边字母是 0.69em：只按字形画的话光标只有字母一半高。
(multiple-value-bind (formula state) (state-for (eikonal.math:seq #\ε #\= #\µ) '(1))
  (let ((equal-height (caret-height formula state)))
    (eikonal.math:formula-editor-focus state formula '(0))
    (let ((letter-height (caret-height formula state)))
      (check "算符格的光标和旁边字母一样高（不是只有字形高）"
             (and equal-height letter-height
                  (>= equal-height letter-height))
             (format nil "=~s 字母=~s" equal-height letter-height)))))

(check "算符格判定：等号是、字母不是、多字符名字不是"
       (and (eikonal.math::formula-operator-symbol-cell-p
             (eikonal.math::%character-atom #\=))
            (eikonal.math::formula-operator-symbol-cell-p
             (eikonal.math::%character-atom #\∈))
            (not (eikonal.math::formula-operator-symbol-cell-p
                  (eikonal.math::%character-atom #\x)))
            (not (eikonal.math::formula-operator-symbol-cell-p
                  (eikonal.math::%character-atom #\ε)))))


;;; ---------------------------------------------------------------------------
;;; 6. C-a / C-e：整条公式的第一个/最后一个内容格（2026-12-08 统一移动）
;;; ---------------------------------------------------------------------------

(multiple-value-bind (formula state)
    (state-for (eikonal.math:seq (eikonal.math:var "a") #\+ (eikonal.math:var "b")) '(1))
  (declare (ignore formula))
  (eikonal.math::formula-editor-goto-edge state :start)
  (check "C-a 到公式第一个内容格"
         (and (equal (eikonal.math:formula-edit-state-path state) '(0))
              (zerop (eikonal.math:formula-edit-state-offset state)))
         (format nil "~s @~d" (eikonal.math:formula-edit-state-path state)
                 (eikonal.math:formula-edit-state-offset state)))
  (eikonal.math::formula-editor-goto-edge state :end)
  (check "C-e 到公式最后一个内容格格尾"
         (and (equal (eikonal.math:formula-edit-state-path state) '(2))
              (= 1 (eikonal.math:formula-edit-state-offset state)))
         (format nil "~s @~d" (eikonal.math:formula-edit-state-path state)
                 (eikonal.math:formula-edit-state-offset state))))

(multiple-value-bind (formula state)
    (state-for (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b")) nil)
  (declare (ignore formula))
  (eikonal.math::formula-editor-goto-edge state :end)
  (check "C-e 在分式里落到分母格尾"
         (and (equal (eikonal.math:formula-edit-state-path state) '(1))
              (= 1 (eikonal.math:formula-edit-state-offset state)))
         (format nil "~s @~d" (eikonal.math:formula-edit-state-path state)
                 (eikonal.math:formula-edit-state-offset state))))

;;; ---------------------------------------------------------------------------
;;; 4. CM2.2：C-k 清当前格（保留槽/结构焦点，可一步 undo）
;;; ---------------------------------------------------------------------------

(multiple-value-bind (formula state)
    (state-for (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) '(0))
  (declare (ignore formula))
  (check "C-k 清掉当前格内容"
         (progn
           (eikonal.math::formula-editor-clear-cell state)
           (equal (expression-of state) '(+ (empty) b)))
         (format nil "~s" (expression-of state)))
  (check "清格后结构焦点仍在原格"
         (equal (eikonal.math:formula-edit-state-path state) '(0))
         (format nil "~s" (eikonal.math:formula-edit-state-path state)))
  (check "清格是一步 undo"
         (progn
           (eikonal.math:formula-editor-undo state)
           (equal (expression-of state) '(+ a b)))
         (format nil "~s" (expression-of state))))

(multiple-value-bind (formula state) (state-for (eikonal.math:empty) nil)
  (declare (ignore formula))
  (check "空槽上 C-k 是 no-op（不报错、不压 undo）"
         (and (null (eikonal.math::formula-editor-clear-cell state))
              (equal (expression-of state) '(empty)))
         (format nil "~s" (expression-of state))))

(report-audit :label "公式光标/选区/按键")
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-CARET-SELECTION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-CARET-SELECTION-FAILED~%") (uiop:quit 1)))
