;;;; symbol-index.lisp — 码点 ↔ 符号名 的双向索引（页面方言的字符原子要用）。
;;;;
;;;; 页面里的字符原子只有码点、没有名字：`#\ε`、`#\∞`、`#\∑`。排版要按 CM 字体取字形
;;;; 和 TeX spacing class，就得把码点翻回 TeXmacs 名字 —— 否则 `#\∞` 会退成文本字体的
;;;; 窄 ∞（327680，而 CM 的 ∞ 是 655361，2026-12-04 实测）。
;;;;
;;;; 名字到码点的来源是 *SYMBOLS-UNICODE*（TeXmacs 名字表，同一码点会有多个名字：
;;;; `sum` 与 `big-sum` 都是 U+2211）；class / family / slot 从 *SYMBOLS*、
;;;; *EXTRA-SYMBOLS*、*BIG-OPERATORS* 里按名字补齐。
;;;;
;;;; 同一名字也可以有多个码点（2026-12-29：`mu` 同时有 U+00B5 旧码点与 U+03BC
;;;; 希腊区码点）；BY-NAME 按 *SYMBOLS* / *EXTRA-SYMBOLS* / *SYMBOLS-UNICODE* 的
;;;; 装填顺序后写覆盖先写。生成器把希腊区别名排在后面，所以 `mu` 的规范码点是
;;;; U+03BC；两个码点仍都在 BY-CODE 里。
;;;;
;;;; 同一码点选哪个名字当规范名：先「在大算符表里」，再「有 class 表项」，再
;;;; 不要 `big-` 前缀 / `-1` 后缀 —— 于是 U+2211 的规范名是 `sum`，`(big #\∑ #\k)`
;;;; 才能和 `(big :sum #\k)` 建出同一个节点。
(cl:in-package #:eikonal.math)

(defparameter +symbol-class-priority+ '(:rel :bin :open :close :punct :op :ord)
  "没有 class 表项时按这个顺序兜底；关系符的间距最不能丢，所以 :rel 排最前。")

(defvar *symbol-index-by-code* nil)
(defvar *symbol-index-by-name* nil)

(defun %symbol-class-rank (class)
  (or (position class +symbol-class-priority+) most-positive-fixnum))

(defun %symbol-name-score (name)
  "候选规范名的坏处分数：越小越好（见文件头）。"
  (+ (if (assoc name *big-operators* :test #'string=) 0 1)
     (if (or (assoc name *symbols* :test #'string=)
             (assoc name *extra-symbols* :test #'string=))
         0 2)
     (if (and (>= (length name) 4) (string= "big-" name :end2 4)) 4 0)
     (if (and (>= (length name) 2) (string= "-1" name :start2 (- (length name) 2)))
         8 0)))

(defun %symbol-class-spec (name)
  "NAME 的 (class family slot)：符号表 / 补充表 / 大算符表依次查，都没有给 (:ord NIL NIL)。"
  (let ((entry (or (assoc name *symbols* :test #'string=)
                   (assoc name *extra-symbols* :test #'string=))))
    (if entry
        (list (third entry) (fourth entry) (fifth entry))
        (let ((big (assoc name *big-operators* :test #'string=)))
          (if big
              (list (second big) (third big) (fourth big))
              (list :ord nil nil))))))

(defun symbol-index ()
  "建（或取现成的）码点/名字索引；返回 (values BY-CODE BY-NAME)。

不用 `OR` 包住建表那段：`OR` 只传一个值，调用方按两个值接就会拿到 NIL
（2026-12-04 踩过：`symbol-code-of-name` 直接在 NIL 上 GETHASH）。"
  (unless (and *symbol-index-by-code* *symbol-index-by-name*)
    (let ((by-code (make-hash-table :test #'eql))
          (by-name (make-hash-table :test #'equal))
          (scores (make-hash-table :test #'eql)))
      (flet ((offer (name code)
               (when (and name code)
                 (setf (gethash name by-name) code)
                 (let ((score (%symbol-name-score name)))
                   (when (or (null (gethash code by-code))
                             (< score (gethash code scores most-positive-fixnum)))
                     (setf (gethash code scores) score)
                     (setf (gethash code by-code)
                           (list* name (%symbol-class-spec name))))))))
        (dolist (entry *symbols*)
          (offer (first entry) (second entry)))
        (dolist (entry *extra-symbols*)
          (offer (first entry) (second entry)))
        (dolist (entry *symbols-unicode*)
          (destructuring-bind (name code &rest ignored) entry
            (declare (ignore ignored))
            (offer name code))))
      (setf *symbol-index-by-code* by-code
            *symbol-index-by-name* by-name)))
  (values *symbol-index-by-code* *symbol-index-by-name*))

(defun invalidate-symbol-index ()
  "忘掉派生索引（调用方改了符号表之后用）。"
  (setf *symbol-index-by-code* nil
        *symbol-index-by-name* nil))

(defun %symbol-name-string (name)
  (typecase name
    (string name)
    (character (string name))
    (symbol (string-downcase (symbol-name name)))
    (t (string name))))

(defun symbol-code-of-name (name)
  "符号名 NAME 的码点；不是表里的符号给 NIL。"
  (multiple-value-bind (by-code by-name) (symbol-index)
    (declare (ignore by-code))
    (gethash (%symbol-name-string name) by-name)))

(defun symbol-entry-of-code (code)
  "码点 CODE 的 (NAME CLASS FAMILY SLOT)；表里没有给 NIL。"
  (multiple-value-bind (by-code by-name) (symbol-index)
    (declare (ignore by-name))
    (gethash code by-code)))

(defun symbol-name-of-code (code)
  "码点 CODE 的规范名；表里没有给 NIL。"
  (first (symbol-entry-of-code code)))

(defun symbol-class-of-code (code)
  "码点 CODE 的 TeX spacing class；表里没有给 NIL。"
  (second (symbol-entry-of-code code)))

(defun symbol-char (name-or-char)
  "符号名或字符 -> 那个字符；没有码点（多字符、也不在表里的名字）给 NIL。"
  (let* ((name (%symbol-name-string name-or-char))
         (code (if (= 1 (length name))
                   (char-code (char name 0))
                   (symbol-code-of-name name))))
    (and code (code-char code))))

(defun letter-symbol-char (name)
  "NAME 是表里**字母**类符号（alpha、varepsilon、Gamma…）时给那个字符，否则 NIL。

页面方言里字母是变量、非字母是符号原子（`#\ε` 是变量、`#\∞` 是符号），这条判定靠它。"
  (let ((char (and (stringp name) (symbol-char name))))
    (and char (alpha-char-p char) char)))
