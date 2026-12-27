;;;; math-alphabets.lisp -- 数学字母的字体变体（黑板体、花体、哥特体、粗体）。
;;;;
;;;; 设计：不新增节点类。字体命令把内容里的字母/希腊名换成 SYMBOLS-UNICODE 里
;;;; 已有的变体字形名（bbb-A、cal-A、frak-A、b-A、b-up-A、b-cal-A），返回普通的
;;;; 基本节点。排版走 unicode fallback（已经能画这些字形），LaTeX 导出认这些字形
;;;; 并写回 \mathbb、\mathcal、\mathfrak、\mathbf、\boldsymbol。
;;;;
;;;; 为什么不是新的节点类：物理命令的约定就是「命令展开成基本节点」，页面存的是
;;;; 基本节点，编辑/选区/断点/复制粘贴都不必为字体多写一套；代价是页面里看到的是
;;;; 变体字符（#\ℝ），不是 (mathbb #\R)。
(cl:in-package #:eikonal.math)

(defparameter *math-alphabet-prefixes*
  '((:blackboard . "bbb")
    (:script . "cal")
    (:fraktur . "frak")
    (:bold . "b")
    (:bold-upright . "b-up")
    (:bold-script . "b-cal"))
  "字体样式 -> SYMBOLS-UNICODE 里的名字前缀。前缀后接 \"-\" 和原字母名。")

(defun %alphabet-source-name (name)
  "单字符非 ASCII 字母先归一成符号表里的名字（#\\ε -> \"epsilon\"）。"
  (if (and (stringp name) (= (length name) 1)
           (> (char-code (char name 0)) 127))
      (or (symbol-name-of-code (char-code (char name 0))) name)
      name))

(defun %styled-variable-parts (name)
  "变体变量名 -> (values 后缀 样式)；不是字体变体给 NIL。

按前缀从长到短匹配，避免 \"b-up-A\" 被当成 \"b-\" 的变体；单字符变体字
（页面存盘会写这种）先归一成名字再匹配。
"
  (when (stringp name)
    (let ((name (%alphabet-source-name name)))
      (loop for (style . prefix)
              in (sort (copy-list *math-alphabet-prefixes*)
                       #'> :key (lambda (entry) (length (cdr entry))))
            for dash = (length prefix)
            when (and (> (length name) (1+ dash))
                      (string= prefix name :end2 dash)
                      (char= (char name dash) #\-)
                      (or (unicode-fallback name)
                          (table-entry name *symbols*)))
              return (values (subseq name (1+ dash)) style)))))

(defun %alphabet-candidate (prefix name)
  "候选变体名；只在符号表里确实有这个字形时返回。"
  (let ((candidate (concatenate 'string prefix "-" name)))
    (when (or (unicode-fallback candidate)
              (table-entry candidate *symbols*))
      candidate)))

(defun %styled-variable-name (name style)
  "NAME 在 STYLE 下的变体名；没有对应字形时给 NIL。

:bold-upright（\\mathbf）的希腊大写没有 b-up- 名字，退回 b-（希腊大写只有
粗体直立一种形状）。
"
  (let* ((prefix (cdr (assoc style *math-alphabet-prefixes*)))
         (name (%alphabet-source-name name)))
    (when prefix
      (or (%alphabet-candidate prefix name)
          (and (eq style :bold-upright)
               (%alphabet-candidate "b" name))
          ;; 已经是这套字体的变体（含页面存盘的单个变体字）：别再套一层。
          (multiple-value-bind (suffix existing-style)
              (%styled-variable-parts name)
            (declare (ignore suffix))
            (and (eq existing-style style) name))))))

(defun %fontify-node (node style)
  "把 NODE 里的变量换成 STYLE 的变体；其余节点原样、递归子节点。"
  (cond
    ((typep node 'math-variable)
     (let* ((name (first (node-arguments node)))
            (styled (and (stringp name) (%styled-variable-name name style))))
       (if styled
           ;; 字形节点只存 Unicode 字符；变体名只是查表键，不进节点。
           (node-from-arguments node (list (%variable-name styled)))
           node)))
    ((typep node 'math-node)
     (node-from-arguments
      node
      (mapcar (lambda (argument)
                (if (typep argument 'math-node)
                    (%fontify-node argument style)
                    argument))
              (node-arguments node))))
    (t node)))

(defun math-alphabet (style content)
  "把 CONTENT 里的字母换成 STYLE 的字体变体，返回基本节点。

STYLE 是 :blackboard、:script、:fraktur、:bold（粗斜体）、:bold-upright
（直立的粗体）或 :bold-script。没有变体的字符（例如黑板体的希腊字母、数字）
原样保留。"
  (unless (assoc style *math-alphabet-prefixes*)
    (error "未知的字母字体：~s（可用：~{~s~^、~}）。"
           style (mapcar #'first *math-alphabet-prefixes*)))
  (%fontify-node (ensure-formula-node content) style))

(defun mathbb (content)
  "黑板体（\\mathbb）：黑板粗体字母。"
  (math-alphabet :blackboard content))

(defun bb (content)
  "MATHBB 的短别名。"
  (mathbb content))

(defun mathcal (content)
  "花体（\\mathcal）。"
  (math-alphabet :script content))

(defun cal (content)
  "MATHCAL 的短别名。"
  (mathcal content))

(defun mathfrak (content)
  "哥特体（\\mathfrak）。"
  (math-alphabet :fraktur content))

(defun frak (content)
  "MATHFRAK 的短别名。"
  (mathfrak content))

(defun mathbf (content)
  "粗体直立字母（\\mathbf）。"
  (math-alphabet :bold-upright content))

(defun bf (content)
  "MATHBF 的短别名。"
  (mathbf content))

(defun bm (content)
  "粗斜体字母（bm 包的 \\bm，导出写成 \\boldsymbol）。"
  (math-alphabet :bold content))

(defun boldsymbol (content)
  "BM 的别名；LaTeX 里 amsmath 的 \\boldsymbol。"
  (bm content))

;;; ---------------------------------------------------------------------------
;;; 页面白名单
;;; ---------------------------------------------------------------------------

(eval-when (:load-toplevel :execute)
  (dolist (symbol '(math-alphabet
                    mathbb bb mathcal cal mathfrak frak
                    mathbf bf bm boldsymbol))
    (eikonal.page:define-page-operator symbol)))
