;;; 行内对象命令（从 DOCUMENT-SURFACE-COMMANDS 拆出）：光标处的对象解析与按键接管。
;;; 命令表定义在 DOCUMENT-SURFACE.LISP（必须最先）。

(cl:in-package #:eikonal.editor.surface)

;; 定义在 DOCUMENT-SURFACE-TABLE-NAVIGATION.LISP（本文件之后加载）：公式方向键
;; 先走同一个焦点移动入口，`INLINE-OBJECT-MOVE` 只留作内部实现（UC1.5）。
(declaim (ftype (function (t t t &key (:count t)) t)
                document-surface-focus-move))

(defun document-surface-inline-object-at-caret (pane)
  "PANE 光标处的行内对象及其节点；不是行内对象就给 NIL。

解析本身在 `INLINE-OBJECT-AT-POSITION`（行内对象协议的公共入口，跟 session 后端
无关）；这里只把「窗格光标 + session 文档」翻成它要的两个参数。"
  (let* ((session (and pane (document-surface-session pane)))
         (document (and session (base:session-document session)))
         (caret (and session
                     (base:view-state-caret (base:session-view-state session)))))
    (and document caret
         (inline-object-at-position document caret))))

(defun %caret-object-node-and-path (document caret &key previous-before-text-p)
  "CARET 压着/紧挨着的行内对象节点及其文档路径：(values NODE PATH)，否则 NIL。

支持块内路径（标题 `2.1 G` 的公式是块的孩子，路径 #(block 0)）：光标可以压在对象
节点上、紧跟在对象后面（offset 0、前一个孩子是对象），或在前一个文字孩子末尾、
下一个孩子是对象。只看顶层 INDEX 会把块当节点，对象两侧退化成空白宽光标。

PREVIOUS-BEFORE-TEXT-P 为真时，光标落在文字节点 offset 0（对象后的第一个文字格）
也算「前面那个对象在光标行上」——版面事实用；细光标（宽度 2px）不用它，那个文字格
占着这个缝隙、用文字格自己的宽度（2026-12-15 的契约）。"
  (let* ((path (doc:document-position-path caret))
         (offset (doc:document-position-offset caret))
         (depth (and path (length path))))
    (when (and document caret path (plusp depth) offset)
      (labels ((object-at (candidate-path)
                 (let ((node (and candidate-path
                                  (doc:document-node-at-path document candidate-path))))
                   (when (and node (eq (doc:node-kind node) :inline-object))
                     (values node candidate-path))))
               (sibling-path (delta)
                 (let ((copy (copy-seq path)))
                   (incf (aref copy (1- depth)) delta)
                   copy))
               (sibling-object (delta)
                 (multiple-value-bind (node node-path)
                     (object-at (sibling-path delta))
                   (when node
                     (values node node-path)))))
        (let ((current (doc:document-node-at-path document path)))
          (cond
            ;; 光标压在对象节点上。
            ((and current
                  (zerop offset)
                  (eq (doc:node-kind current) :inline-object))
             (values current path))
            ;; 对象后没有别的节点（块尾/文末的缝隙）：光标停在对象右边界位。
            ;; 光标落在后面的文字节点上时不算——那个文字格占着这个缝隙（2px
            ;; 细条只在对象左右边界，不抢后面文字格，2026-12-15 的契约）。
            ((and (or (null current) previous-before-text-p)
                  (zerop offset)
                  (plusp (aref path (1- depth))))
             (sibling-object -1))
            ;; 前一个文字节点末尾、下一个兄弟是对象。
            (t
             (when (and current
                        (eq (doc:node-kind current) :text)
                        (= offset (length (doc:node-text current))))
               (sibling-object 1)))))))))

(defun document-surface-inline-object-before-caret (pane)
  "The inline object immediately before PANE's caret, if the caret is after it.

When the caret sits at column 0 of the node after a formula (or at the document
end), Backspace must let that formula consume the key; otherwise the ordinary
document delete removes the whole item (user 2026-11-24)."
  (let* ((session (and pane (document-surface-session pane)))
         (document (and session (base:session-document session)))
         (caret (and session
                     (base:view-state-caret (base:session-view-state session))))
         (path (and caret (doc:document-position-path caret)))
         (offset (and caret (doc:document-position-offset caret)))
         (depth (and path (length path))))
    (when (and document caret path (plusp depth) offset (zerop offset)
               (plusp (aref path (1- depth))))
      (let* ((previous-path (copy-seq path))
             (_ (decf (aref previous-path (1- depth))))
             (node (and _ (doc:document-node-at-path document previous-path))))
        (when (and node (eq (doc:node-kind node) :inline-object))
          (values (doc:node-object node) node))))))

(defun document-surface-object-on-caret-line-p (pane)
  "光标左/右那个行内对象**就在这一视觉行上**吗。

display 公式/图片独占一行时，光标落在下一行行首（节点序列里前一个节点确实是对象），
但屏幕上它并不在左边。按「紧挨对象」处理会让光标离开第一个字的左缘 3px
（`+INLINE-OBJECT-CARET-GAP+`）、还画成细竖条 —— 用户 2026-12-09 报
「段首的 T，光标落上去的时候有偏差」。

两个方向都算「挨着对象」：光标在它后面（offset 0、前一个节点是对象），或光标在文字
末尾、后一个节点是对象。判据是排版事实：光标这一行的盒子里有没有那个对象节点
（按对象盒的文档路径比对，块内对象也成立）。"
  (let* ((session (and pane (document-surface-session pane)))
         (document (and session (base:session-document session)))
         (layout (and pane (document-surface-layout pane)))
         (caret (and session
                     (base:view-state-caret (base:session-view-state session)))))
    (when (and document layout caret)
      (multiple-value-bind (node object-path)
          (%caret-object-node-and-path document caret :previous-before-text-p t)
        (when node
          (let ((line (eikonal.typesetting:layout-line-index layout caret)))
            (when line
              (let ((line-box
                      (eikonal.typesetting:content-line-line line)))
                (eikonal.typesetting:ensure-line-boxes layout line-box)
                (and (find-if (lambda (box)
                                (let ((source
                                        ; swallow-ok: 内联对象相邻/命中探测回落；正文不受影响
                                        (ignore-errors
                                          (eikonal.typesetting:box-source box))))
                                  (and (vectorp source)
                                       (equalp source object-path))))
                              (eikonal.typesetting:line-box-boxes line-box))
                     t)))))))))

(defun document-surface-inline-object-adjacent-p (pane)
  "光标压在行内对象上，或紧挨在它前面时返回真。

公式退出到前面时，文档光标常落在前一个文本节点末尾（例如 `\"   \"` 后面），
对象不在光标索引上而在**下一个**节点。只看 INLINE-OBJECT-AT-CARET 会漏掉它，
光标又变回宽方块盖住公式第一个字（用户 2026-11-24：从 f(x) 前面出来遮住 f）。"
  (let* ((session (and pane (document-surface-session pane)))
         (document (and session (base:session-document session)))
         (caret (and session
                     (base:view-state-caret
                      (base:session-view-state session)))))
    (when (and document caret)
      (multiple-value-bind (node path)
          (%caret-object-node-and-path document caret)
        (declare (ignore path))
        (and node t)))))

(defun document-surface-move-caret-with-object (pane direction)
  "方向键入口：对象自己的编辑器接管时由对象吃键，对象外面则先停在对象两侧的边界位。

行内对象在文档里只有一个缝隙（对象节点、offset 0），屏幕上有两个「光标在对象外面」的
停靠位：对象左缘（side NIL）和对象右缘（side :AFTER，见 CARET-CELL）。所以：

  - 从文字走进行内对象只停在边界位（从右边来停右缘），不直接进公式环境；
  - 在左边界按右、右边界按左才进入对象；
  - 对象内部到边退出（对象 deactivate）时停在对象外侧的边界位，不跳到下一段行首。

  例外：`INLINE-OBJECT-TEXT-LIKE-P` 为真的对象（引用显示文字）走普通字符串语义：
  普通左右键落到它上面就直接进入第一个/最后一个字符，退出时继续走相邻文本，不再造
  对象边界停靠位。

用户 2026-12-15：行间公式最左边和最右边应该有个位置表明光标在公式外面，现在是光标
直接进入公式环境了。OWNED 必须在 `try-inline-object-move` **之前**取：对象没吃键时会
主动 deactivate，之后再问 INLINE-OBJECT-CARET-P 永远是 NIL（用户 2026-11-26 的循环）。"
  (let* ((object (nth-value 0 (document-surface-inline-object-at-caret pane)))
         ;; 2026-12-15：OWNED 还要求文档光标带 INTERNAL（光标真在对象里面）。停在对象
         ;; 两侧的边界位时文档位置只是对象节点、没有 INTERNAL，对象不算接管光标。
         (internal (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
                     (and caret (doc:document-position-internal caret))))
         (owned (and object internal (inline-object-caret-p object pane)))
         ;; 紧跟在行内对象后面的同行文本格：对象后的缝隙就是对象右缘的边界位。
         (after-object (and (not owned)
                            (nth-value 0 (document-surface-inline-object-before-caret pane))
                            (document-surface-object-on-caret-line-p pane)))
         (side (eikonal.editor.surface:document-surface-caret-affinity pane)))
    (cond
      ;; 1. 对象接管着光标（公式内部）：让对象吃键。
      ((and owned (document-surface-try-inline-object-move pane direction))
       t)
      ;; 2. 对象在边界上退出（对象刚 deactivate）：光标停在对象外侧的边界位。
      ;;    :right 落对象右缘；对象后紧跟同行文字时，对象右缘就是下一个文本缝隙，
      ;;    直接落到那个文本格，不再造一个同x的 :AFTER 停靠位（2026-12-15 行内公式
      ;;    两边表现异常）。:left 落对象左缘；文档位置是对象节点，不带 internal。
      (owned
       (if (inline-object-text-like-p object)
           ;; The object already cleared INTERNAL at its edge.  Continue with
           ;; ordinary motion from the object gap: leaving the first/last
           ;; character lands on the adjacent text, with no boundary stop.
           (progn (document-surface-move-caret pane direction) t)
           (progn
             (let* ((caret (eikonal.editor.surface:document-surface-caret pane))
                    (layout (document-surface-layout pane))
                    (position (and caret
                                    (doc:make-document-position-path
                                     (doc:document-position-path caret) 0)))
                    (next (and (eq direction :right) layout position
                               (eikonal.typesetting:caret-cell-next
                                layout
                                (eikonal.typesetting:caret-cell layout position nil))))
                    (next-position (and next
                                        (eikonal.typesetting:caret-cell-position next))))
               (when caret
                 (if (and next-position
                          (not (doc:position= position next-position)))
                     (eikonal.editor.surface:document-surface-apply-caret
                      pane next-position :direction direction :side nil)
                     (eikonal.editor.surface:document-surface-apply-caret
                      pane position :direction direction
                      :side (and (eq direction :right) :after)))))
             t)))
      ;; 3. 光标在对象外面的边界位上：方向指向对象时才进入，否则照常走文档光标
      ;;    （从右缘往右离开对象、投影/图片这类不可编辑对象只跨过它的空隙）。
      ;;    行内对象后面的同行文本格（AFTER-OBJECT）就是右边界位，按左指向对象。
      ((or (and object
                (or (and (eq direction :right) (not (eq side :after)))
                    (and (eq direction :left) (eq side :after))))
           (and after-object (eq direction :left)))
       (unless (document-surface-try-inline-object-enter pane direction)
         (document-surface-move-caret pane direction)))
      (t
       ;; A text-like object has no boundary stop of its own: entering it is
       ;; part of the ordinary move that landed on it.  Everything else (a
       ;; formula, an image) still waits for the next arrow key.
       (let ((result (document-surface-move-caret pane direction)))
         (when (member direction '(:left :right))
           (let ((landed (nth-value 0 (document-surface-inline-object-at-caret pane))))
             (when (and landed (inline-object-text-like-p landed))
               (document-surface-try-inline-object-enter pane direction))))
         result)))))

(defun document-surface-try-inline-object-line-edge (pane edge)
  "让光标处的行内对象吃掉 C-a/C-e（EDGE 是 :START/:END）；吃了返回 T。

公式把它映射到整条公式的第一/最后一个内容格；默认实现不消费，文本行首/行尾照常。
与 `DOCUMENT-SURFACE-TRY-INLINE-OBJECT-MOVE` 同一个「对象先吃键」协议，所以命令
层不用为公式再写一条 C-a/C-e 分支。
"
  (multiple-value-bind (object node)
      (document-surface-inline-object-at-caret pane)
    (when (and object node
               (document-surface-object-editable-p pane node))
      (when (eikonal.editor.base:inline-object-line-edge object edge)
        ;; C-a/C-e moved only the formula-internal caret: repaint the object and
        ;; keep the document caret scrolled into view, like an ordinary move.
        (document-surface-repaint-inline-object pane object)
        (document-surface-ensure-caret-visible pane)
        t))))

(defun document-surface-try-inline-object-enter (pane direction)
  "光标刚落到行内对象上时让它接管；吃掉时返回 T。

公式拿它实现「按方向键进入公式区域」（用户 2026-11-22）：光标从左边进来就落在第一个
格，从右边进来就落在最后一个格；离开仍由公式自己的边到边退出负责。链接/图片/嵌入文档
的默认实现什么都不做，仍是一个整体。"
  (multiple-value-bind (object node)
      (multiple-value-bind (at-object at-node)
          (document-surface-inline-object-at-caret pane)
        (if (or at-object (not (eq direction :left)))
            (values at-object at-node)
            ;; 光标停在行内对象右侧的文本格上（对象后的缝隙 = 右边界位）：按左指向
            ;; 那个对象，应该进入公式而不是跳到公式左缘（2026-12-15）。
            (multiple-value-bind (before before-node)
                (document-surface-inline-object-before-caret pane)
              (if (and before (document-surface-object-on-caret-line-p pane))
                  (values before before-node)
                  (values nil nil)))))
    (when (and object node
               (eikonal.editor.surface:document-surface-object-editable-p pane node)
               (inline-object-enter object direction))
      ;; 对象接管了光标：边界那一侧（:AFTER）不再适用，清掉，免得离开对象时还用旧侧。
      (setf (document-surface-caret-affinity pane) nil)
      ;; 对象编辑器只改自己内部的焦点/结构光标，文档与版面都没变：只重画对象那一块。
      ;; 整块 REFRESH 在 475 节点的书页上要 70ms，进公式的第一下就卡（用户 2026-11-30）。
      (document-surface-repaint-inline-object pane object)
      t)))

(defun document-surface-try-inline-object-move (pane direction)
  "让 PANE 光标处的行内对象吃掉方向键；吃掉时返回 T。

公式的方向键走 `INLINE-OBJECT-MOVE`（公式的 `FORMULA-EDITOR-MOVE`）：字符内移动、
上下按版面、到边 deactivate 都归这个总函数。`:token` 仍服务 focus 的结构格单位，
但不再冒充 GUI 方向键；其它行内对象也仍走同一个 `INLINE-OBJECT-MOVE` 入口。"
  (multiple-value-bind (object node) (document-surface-inline-object-at-caret pane)
    (when (and object node
               (eikonal.editor.surface:document-surface-object-editable-p pane node))
      (let ((owned (inline-object-caret-p object pane))
            (moved (inline-object-move object direction)))
        ;; 在对象边界上按方向键时对象会先 deactivate 再返回 NIL：内部结构光标那几笔
        ;; 也得擦掉，否则它留在屏幕上，看起来像「光标没动」。所以 OWNED 为真时即使
        ;; 没吃键也要重画对象那一块；调用方随后会画普通文档光标。
        (when (or moved owned)
          (document-surface-repaint-inline-object pane object))
        moved))))

(defun document-surface-try-inline-object-extend-selection (pane direction)
  "让 PANE 光标处的行内对象吃掉 Shift+方向键；吃掉时返回 T。

公式用它把结构选区从当前格延伸一格（MI1 M3）；没有对象的页面仍走普通 document
选区。"
  (multiple-value-bind (object node) (document-surface-inline-object-at-caret pane)
    (when (and object node
               (eikonal.editor.surface:document-surface-object-editable-p pane node)
               (inline-object-extend-selection object direction))
      ;; 结构选区只在对象内部变化：只重画对象，不要整块 surface（同上）。
      (document-surface-repaint-inline-object pane object)
      t)))
