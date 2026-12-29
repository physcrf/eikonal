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

;;; Bug 20261228-205618: typing inside a leaf at offset 0 must insert before
;;; the first character, not replace the whole atom.
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:upright "bath")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil 0)
  (eikonal.math:formula-editor-type-character state #\x)
  (check "叶内 offset 0 键入插入而不是覆盖"
         (search "xbath" (format nil "~s" (expression-of state)))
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

;; Bug 20261228-205809: the script cell's stop must sit where the last leaf
;; ends.  An upright "S" argument resolved to offset 0 = its left edge, so the
;; second Right looked like a jump back.
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq
                  (eikonal.math:var "x")
                  (eikonal.math:sub
                   (eikonal.math:accent :hat #\H)
                   (eikonal.math:upright "S"))
                  (eikonal.math:var "y"))))
       (leaf-end (multiple-value-list
                  (eikonal.math::formula-caret-local-box
                   formula '(1 1) 1)))
       (script-cell (multiple-value-list
                     (eikonal.math::formula-caret-local-box
                      formula '(1) 0))))
  (check "upright 下标的脚本格光标与 S 尾对齐（不再跳回）"
         (equal leaf-end script-cell)
         (format nil "S-end=~s script-cell=~s" leaf-end script-cell)))

;; Bug 20261228-205726: at one script level the caret must use one line-height
;; box; the operator's own short ink must not make it shrink beside `=`.
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "d") #\=
                                   (eikonal.math:var "t"))))
       (boxes (loop for path in '((0) (1) (2))
                    collect (multiple-value-bind (x top bottom)
                                (eikonal.math::formula-caret-local-box
                                 formula path 0)
                              (declare (ignore x))
                              (list top bottom)))))
  (check "同层 d = t 的光标上下沿一致"
         (and (apply #'= (mapcar #'first boxes))
              (apply #'= (mapcar #'second boxes)))
         (format nil "boxes=~s" boxes)))

;; The line-height box follows the script level: an exponent's caret is
;; shorter than the main-level caret and equal to its own script cell.
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq
                  (eikonal.math:var "x")
                  (eikonal.math:sup (eikonal.math:var "y")
                                    (eikonal.math:var "z")))))
       (box-of (lambda (path)
                 (multiple-value-bind (x top bottom)
                     (eikonal.math::formula-caret-local-box formula path 0)
                   (declare (ignore x))
                   (- bottom top)))))
  (check "上下标光标按 script level 变矮"
         (and (> (funcall box-of '(0))
                 (funcall box-of '(1 1)))
              (= (funcall box-of '(1))
                 (funcall box-of '(1 1))))
         (format nil "main=~s script=~s script-cell=~s"
                 (funcall box-of '(0))
                 (funcall box-of '(1 1))
                 (funcall box-of '(1)))))

;; A composite cell inside a script has no leaf font to ask: the level-based em
;; must still use the script em, not fall back to the main 10pt.
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq
                  (eikonal.math:var "x")
                  (eikonal.math:sup
                   (eikonal.math:var "y")
                   (eikonal.math:frac (eikonal.math:var "a")
                                      (eikonal.math:var "b"))))))
       (box-of (lambda (path)
                 (multiple-value-bind (x top bottom)
                     (eikonal.math::formula-caret-local-box formula path 0)
                   (declare (ignore x))
                   (- bottom top)))))
  (check "脚本里的分式格按 script level 的 em（不回落 10pt）"
         (and (= (funcall box-of '(1))
                 (funcall box-of '(1 1)))
              (< (funcall box-of '(1 1 0))
                 (funcall box-of '(1 1)))
              (< (funcall box-of '(1 1))
                 (funcall box-of '(0))))
         (format nil "main=~s script=~s script-frac=~s num=~s"
                 (funcall box-of '(0))
                 (funcall box-of '(1))
                 (funcall box-of '(1 1))
                 (funcall box-of '(1 1 0)))))

;; ME3.1: a local undo entry restores the pre-edit caret offset.
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:upright "bath")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil 2)
  (eikonal.math:formula-editor-type-character state #\x)
  (check "叶中键入后 offset 前进"
         (= 3 (eikonal.math:formula-edit-state-offset state))
         (format nil "~s" (expression-of state)))
  (eikonal.math:formula-editor-undo state)
  (check "undo 恢复表达式与叶内 offset"
         (and (equal (expression-of state) '(upright "bath"))
              (null (eikonal.math:formula-edit-state-path state))
              (= 2 (eikonal.math:formula-edit-state-offset state)))
         (format nil "~s offset=~s"
                 (expression-of state)
                 (eikonal.math:formula-edit-state-offset state))))

;; Bug 20261228-205618: a symbol/number leaf is a character leaf too.  At its
;; true left edge (AT-START-P) typing inserts before the first character; it
;; must not replace the whole atom.
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:var "c")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil 0)
  (eikonal.math:formula-editor-type-character state #\a)
  (multiple-value-bind (text kind)
      (eikonal.math::formula-text-leaf-value
       (eikonal.math:formula-node formula))
    (check "符号叶 offset 0 在叶首插入而不是覆盖整格"
           (and (string-equal "ac" text) (eq kind :symbol))
           (format nil "~s kind=~s" text kind))))

;; Author decision 2026-12-29: an operator typed inside a character leaf splits
;; the leaf at the caret and inserts the operator there, instead of wrapping
;; the whole leaf as its left operand.
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a") #\+
                                   (eikonal.math:var "bc"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(2) 1)
  (eikonal.math:formula-editor-type-character state #\-)
  (check "叶内 offset 键入二元算符：在光标处切开叶"
         (and (equal (expression-of state) '(list a + (- b c)))
              (equal (eikonal.math:formula-edit-state-path state) '(2 1))
              (zerop (eikonal.math:formula-edit-state-offset state)))
         (format nil "~s path=~s"
                 (expression-of state)
                 (eikonal.math:formula-edit-state-path state))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:var "bc")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil 0)
  (eikonal.math:formula-editor-type-character state #\-)
  (check "叶首键入算符：空左槽保留整叶后缀"
         (and (equal (expression-of state) '(- (empty) bc))
              (equal (eikonal.math:formula-edit-state-path state) '(1)))
         (format nil "~s path=~s"
                 (expression-of state)
                 (eikonal.math:formula-edit-state-path state))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:var "bc")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil 2)
  (eikonal.math:formula-editor-type-character state #\-)
  (check "叶尾键入算符：仍按左操作数包裹"
         (and (equal (expression-of state) '(- bc (empty)))
              (equal (eikonal.math:formula-edit-state-path state) '(1)))
         (format nil "~s" (expression-of state))))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a") #\+
                                   (eikonal.math:var "bc"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(2) 1)
  (eikonal.math:formula-editor-type-character state #\=)
  (check "叶内 offset 键入关系：平坦序列插在光标处"
         (and (equal (expression-of state) '(list a + b = c))
              (equal (eikonal.math:formula-edit-state-path state) '(4)))
         (format nil "~s path=~s"
                 (expression-of state)
                 (eikonal.math:formula-edit-state-path state))))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a") #\+
                                   (eikonal.math:var "bc"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(2) 1)
  (eikonal.math:formula-editor-type-character state #\-)
  (eikonal.math:formula-editor-undo state)
  (check "undo 叶内算符编辑恢复原叶与光标"
         (and (equal (expression-of state) '(list a + bc))
              (equal (eikonal.math:formula-edit-state-path state) '(2))
              (= 1 (eikonal.math:formula-edit-state-offset state)))
         (format nil "~s path=~s offset=~s"
                 (expression-of state)
                 (eikonal.math:formula-edit-state-path state)
                 (eikonal.math:formula-edit-state-offset state))))

;; ME3.1: the caret is one FORMULA-CARET value; local history entries carry it
;; and undo restores its fields together.
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:upright "abcd")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil 2)
  (let ((caret (eikonal.math::formula-edit-state-caret state)))
    (check "状态光标是单个 formula-caret 值"
           (and (typep caret 'eikonal.math::formula-caret)
                (null (eikonal.math::formula-caret-path caret))
                (= 2 (eikonal.math::formula-caret-offset caret)))
           (format nil "~s" caret)))
  (eikonal.math:formula-editor-type-character state #\x)
  (check "历史项携带同一个 formula-caret 值"
         (typep (eikonal.math::formula-edit-history-entry-caret
                 (first (eikonal.math::formula-edit-state-undo-stack state)))
                'eikonal.math::formula-caret)))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:var "c")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil 0)
  (check "符号叶左缘的 at-start 由 caret 值保存"
         (eikonal.math::formula-edit-state-atom-caret-start-p state))
  (eikonal.math:formula-editor-type-character state #\a)
  (eikonal.math:formula-editor-undo state)
  (check "undo 经 formula-caret 恢复 at-start 与地址"
         (and (equal (expression-of state) 'c)
              (null (eikonal.math:formula-edit-state-path state))
              (= 0 (eikonal.math:formula-edit-state-offset state))
              (eikonal.math::formula-edit-state-atom-caret-start-p state))
         (format nil "~s offset=~s"
                 (expression-of state)
                 (eikonal.math:formula-edit-state-offset state))))

;; Author decision 2026-12-29: `/` and Unicode operator/relation spellings
;; follow the same leaf-offset rule.  `/` stays a one-character math symbol.
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:upright "abcd")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil 2)
  (eikonal.math:formula-editor-type-character state #\/)
  (check "/ 在叶内 offset 切开 TEXT 叶并插入字面符号"
         (and (equal (expression-of state)
                     '(list (upright "ab") / (upright "cd")))
              (equal (eikonal.math:formula-edit-state-path state) '(2))
              (zerop (eikonal.math:formula-edit-state-offset state)))
         (format nil "~s path=~s"
                 (expression-of state)
                 (eikonal.math:formula-edit-state-path state)))
  (eikonal.math:formula-editor-undo state)
  (check "undo `/` 叶内编辑恢复原叶与 offset"
         (and (equal (expression-of state) '(upright "abcd"))
              (null (eikonal.math:formula-edit-state-path state))
              (= 2 (eikonal.math:formula-edit-state-offset state)))
         (format nil "~s offset=~s"
                 (expression-of state)
                 (eikonal.math:formula-edit-state-offset state))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:var "bc")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil 0)
  (eikonal.math:formula-editor-type-character state #\/)
  (check "/ 在符号叶左缘切成空前缀 + 字面符号 + 原叶"
         (and (equal (expression-of state) '(list (empty) / bc))
              (equal (eikonal.math:formula-edit-state-path state) '(2)))
         (format nil "~s path=~s"
                 (expression-of state)
                 (eikonal.math:formula-edit-state-path state))))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:upright "bc")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil 2)
  (eikonal.math:formula-editor-type-character state #\/)
  (check "/ 在叶尾仍走字面符号的相邻路径"
         (equal (expression-of state) '(list (upright "bc") /))
         (format nil "~s" (expression-of state))))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:upright "abcd")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil 2)
  (eikonal.math:formula-editor-type-character state #\≤)
  (check "Unicode 关系字符在 TEXT 叶内 offset 切成关系原子"
         (and (equal (expression-of state)
                     '(list (upright "ab") ≤ (upright "cd")))
              (equal (eikonal.math:formula-edit-state-path state) '(2))
              (zerop (eikonal.math:formula-edit-state-offset state)))
         (format nil "~s path=~s"
                 (expression-of state)
                 (eikonal.math:formula-edit-state-path state))))

(dolist (case (list (list #\× '* "×")
                    (list #\÷ 'frac "÷")))
  (let* ((formula (eikonal.math:make-math-formula
                   (eikonal.math:upright "abcd")))
         (state (fresh-state))
         (character (first case))
         (head (second case))
         (label (third case)))
    (eikonal.math:formula-editor-focus state formula nil 2)
    (eikonal.math:formula-editor-type-character state character)
    (check (format nil "Unicode 算符 ~a 在 TEXT 叶内 offset 按算符切开" label)
           (and (equal (expression-of state)
                       (list head
                             '(upright "ab")
                             '(upright "cd")))
                (equal (eikonal.math:formula-edit-state-path state) '(1))
                (zerop (eikonal.math:formula-edit-state-offset state)))
           (format nil "~s path=~s"
                   (expression-of state)
                   (eikonal.math:formula-edit-state-path state)))))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:upright "ab")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil 2)
  (eikonal.math:formula-editor-type-character state #\×)
  (check "Unicode 算符在叶尾仍按左操作数包裹"
         (equal (expression-of state) '(* (upright "ab") (empty)))
         (format nil "~s" (expression-of state))))

(format t "~&@@@ ME3 ~d/~d 通过~%" (- *checks* *failures*) *checks*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
