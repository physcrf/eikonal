;;; 行内对象命令（从 DOCUMENT-SURFACE-COMMANDS 拆出）：光标处的对象解析与按键接管。
;;; 命令表定义在 DOCUMENT-SURFACE.LISP（必须最先）。

(cl:in-package #:eikonal.editor.surface)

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

(defun document-surface-inline-object-before-caret (pane)
  "The inline object immediately before PANE's caret, if the caret is after it.

When the caret sits at column 0 of the node after a formula (or at the document
end), Backspace must let that formula consume the key; otherwise the ordinary
document delete removes the whole item (user 2026-11-24)."
  (let* ((session (and pane (document-surface-session pane)))
         (document (and session (base:session-document session)))
         (caret (and session
                     (base:view-state-caret (base:session-view-state session))))
         (index (and caret (doc:document-position-index caret)))
         (offset (and caret (doc:document-position-offset caret)))
         (count (and document (doc:document-node-count document))))
    (when (and document caret index offset count
               (plusp index)
               (zerop offset))
      (let ((node (doc:document-node-at document (1- index))))
        (when (eq (doc:node-kind node) :inline-object)
          (values (doc:node-object node) node))))))

(defun document-surface-object-on-caret-line-p (pane)
  "光标左/右那个行内对象**就在这一视觉行上**吗。

display 公式/图片独占一行时，光标落在下一行行首（节点序列里前一个节点确实是对象），
但屏幕上它并不在左边。按「紧挨对象」处理会让光标离开第一个字的左缘 3px
（`+INLINE-OBJECT-CARET-GAP+`）、还画成细竖条 —— 用户 2026-12-09 报
「段首的 T，光标落上去的时候有偏差」。

两个方向都算「挨着对象」：光标在它后面（offset 0、前一个节点是对象），或光标在文字
末尾、后一个节点是对象。判据是排版事实：光标这一行的盒子里有没有那个对象节点。"
  (let* ((session (and pane (document-surface-session pane)))
         (document (and session (base:session-document session)))
         (layout (and pane (document-surface-layout pane)))
         (caret (and session
                     (base:view-state-caret (base:session-view-state session))))
         (index (and caret (doc:document-position-index caret)))
         (offset (and caret (doc:document-position-offset caret))))
    (when (and document layout caret index offset)
      (let* ((count (doc:document-node-count document))
             (before (and (zerop offset) (plusp index) (< index count)
                          (eq (doc:node-kind (doc:document-node-at document (1- index)))
                              :inline-object)
                          (1- index)))
             (wanted
               (or before
                   (let ((node (and (< index count)
                                    (doc:document-node-at document index))))
                     (when (and node
                                (eq (doc:node-kind node) :text)
                                (= offset (length (doc:node-text node)))
                                (< (1+ index) count)
                                (eq (doc:node-kind
                                     (doc:document-node-at document (1+ index)))
                                    :inline-object))
                       (1+ index))))))
        (when wanted
          (let* ((path (doc:document-position-path caret))
                 (y (nth-value 1 (if (> (length path) 1)
                                     (eikonal.typesetting:layout-path-caret
                                      layout path offset)
                                     (eikonal.typesetting:layout-caret layout caret))))
                 (line (and y (eikonal.typesetting:layout-line-at-y layout y))))
            (when line
              (eikonal.typesetting:ensure-line-boxes layout line)
              (and (find wanted (eikonal.typesetting:line-box-boxes line)
                         :key (lambda (box)
                                (eikonal.typesetting:box-node-index box))
                         :test #'eql)
                   t))))))))

(defun document-surface-inline-object-adjacent-p (pane)
  "光标压在行内对象上，或紧挨在它前面时返回真。

公式退出到前面时，文档光标常落在前一个文本节点末尾（例如 `\"   \"` 后面），
对象不在光标索引上而在**下一个**节点。只看 INLINE-OBJECT-AT-CARET 会漏掉它，
光标又变回宽方块盖住公式第一个字（用户 2026-11-24：从 f(x) 前面出来遮住 f）。"
  (multiple-value-bind (object node)
      (document-surface-inline-object-at-caret pane)
    (declare (ignore node))
    (or object
        (let* ((session (and pane (document-surface-session pane)))
               (document (and session (base:session-document session)))
               (caret (and session
                           (base:view-state-caret
                            (base:session-view-state session))))
               (index (and caret (doc:document-position-index caret)))
               (offset (and caret
                            (doc:document-position-offset caret)))
               (count (and document
                           (doc:document-node-count document))))
          (when (and document caret index offset count
                     (< (1+ index) count))
            (let ((current (doc:document-node-at document index))
                  (next (doc:document-node-at document (1+ index))))
              (and (eq (doc:node-kind current) :text)
                   (= offset
                      (length (doc:node-text current)))
                   (eq (doc:node-kind next) :inline-object))))))))

(defun document-surface-block-content-object-rect (layout node-index)
  "块 NODE-INDEX 里第一行第一个真内容盒是**行内对象**时，返回 (values X WIDTH)（LAYOUT 坐标）。

给「块位置的光标站到对象右边」用（用户 2026-12-10：「只能在 G 的左边」）：对象不占字符，
块里没有「对象之后」的文档位置，只能靠窗格的 `DOCUMENT-SURFACE-CARET-OBJECT-SIDE` 挪 X。"
  (let* ((line (find-if (lambda (candidate)
                          (= (eikonal.typesetting:line-box-node-first candidate)
                             node-index))
                        (eikonal.typesetting:layout-lines layout)))
         (host (and line
                    (find-if (lambda (box)
                               (typep box 'eikonal.typesetting:block-box))
                             (eikonal.typesetting:line-box-boxes line))))
         (inner (and host
                     (find-if (lambda (child)
                                (typep child 'eikonal.typesetting:line-box))
                              (eikonal.typesetting:vbox-children host))))
         (content (and inner
                       (find-if (lambda (child)
                                  (not (and (eikonal.typesetting:text-box-p child)
                                            (eikonal.typesetting:text-box-line-prefix-p
                                             child))))
                                (eikonal.typesetting:line-box-boxes inner)))))
    (when (typep content 'eikonal.typesetting.clim:typeset-object-box)
      (values (+ (eikonal.typesetting:box-x host)
                 (eikonal.typesetting:box-x content))
              (eikonal.typesetting:box-width content)))))

(defun document-surface-object-side-target (pane direction)
  "光标停在「块里只有一个行内对象」的位置上时，按左右在对象两侧切换；吃掉键返回 T。

位置只有一个（偏移 0，对象不占字符），所以「对象右边」只能记在窗格上（见
`DOCUMENT-SURFACE-CARET-OBJECT-SIDE`）。:RIGHT 从左边过去、:LEFT 从右边回来。"
  (let* ((caret (eikonal.editor.surface:document-surface-caret pane))
         (index (and caret (doc:document-position-index caret)))
         (offset (and caret (doc:document-position-offset caret)))
         (layout (and index (eikonal.editor.surface:document-surface-layout pane)))
         (rect (and layout
                    (zerop (or offset 1))
                    (multiple-value-list
                     (document-surface-block-content-object-rect layout index))))
         (side (eikonal.editor.surface:document-surface-caret-object-side pane)))
    (when (and rect (first rect))
      (cond
        ((and (eq direction :right) (null side))
         (setf (eikonal.editor.surface:document-surface-caret-object-side pane) :after)
         t)
        ((and (eq direction :left) (eq side :after))
         (setf (eikonal.editor.surface:document-surface-caret-object-side pane) nil)
         t)
        (t nil)))))

(defun document-surface-move-caret-with-object (pane direction)
  "让行内对象先吃方向键；没吃才移动文本光标，落到对象上时让它接管。"
  ;; OWNED 必须**在移动之前**取：`try-inline-object-move` 在对象末尾没吃键时会
  ;; 主动 deactivate 公式，之后再问 INLINE-OBJECT-CARET-P 就永远是 NIL，于是下面
  ;; 的「先进入」又把光标拉回第一格 —— 右键在公式末尾永远出不去，形成循环
  ;; （用户 2026-11-26 第二次报：依然跳步并陷入循环）。这里和
  ;; COM-DOCUMENT-SURFACE-RIGHT 的 OWNED-BEFORE 是同一个时序。
  (let* ((object (nth-value 0 (document-surface-inline-object-at-caret pane)))
         (owned (and object (inline-object-caret-p object pane))))
    (unless (document-surface-try-inline-object-move pane direction)
      ;; 光标可以停在行内对象上而**没有**对象自己的编辑器接管它：页面重读/撤销后
      ;; 残留的 internal 坐标、一次没聚焦成功的点击、或文档命令把光标放到了对象节点。
      ;; 这时按右键必须像「从左边进来」一样进入第一个格，而不是直接跨过整个对象
      ;; （用户 2026-11-26：公式 (7) 从左边按右键直接跳过）。已经由对象接管时不能
      ;; 再 ENTER：右键在对象末尾没吃键就是主动退出，拉回去会永远出不来（2026-11-24）。
      (unless (and (not owned)
                   (eq direction :right)
                   (document-surface-try-inline-object-enter pane :right))
        (let ((before (eikonal.editor.surface:document-surface-caret pane)))
          (document-surface-move-caret pane direction)
          ;; 光标没真的移动（文档开头左移、末尾右移），不能再让同一个对象接管：
          ;; 公式在开头按左键会先退出、又被原地 ENTER 拉回最后一格，看起来永远
          ;; 出不了数学模式（用户 2026-11-24：f(x) 从最前面离不开）。
          (unless (equalp before (eikonal.editor.surface:document-surface-caret pane))
            (document-surface-try-inline-object-enter pane direction)))))))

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
      (eikonal.editor.base:inline-object-line-edge object edge))))

(defun document-surface-try-inline-object-enter (pane direction)
  "光标刚落到行内对象上时让它接管；吃掉时返回 T。

公式拿它实现「按方向键进入公式区域」（用户 2026-11-22）：光标从左边进来就落在第一个
格，从右边进来就落在最后一个格；离开仍由公式自己的边到边退出负责。链接/图片/嵌入文档
的默认实现什么都不做，仍是一个整体。"
  (multiple-value-bind (object node) (document-surface-inline-object-at-caret pane)
    (when (and object node
               (eikonal.editor.surface:document-surface-object-editable-p pane node)
               (inline-object-enter object direction))
      ;; 对象编辑器只改自己内部的焦点/结构光标，文档与版面都没变：只重画对象那一块。
      ;; 整块 REFRESH 在 475 节点的书页上要 70ms，进公式的第一下就卡（用户 2026-11-30）。
      (document-surface-repaint-inline-object pane object)
      t)))

(defun document-surface-try-inline-object-move (pane direction)
  "让 PANE 光标处的行内对象吃掉方向键；吃掉时返回 T。

对象自己移动焦点（公式在子式之间走）时，文档光标必须留在对象上；否则返回 NIL，
调用方继续执行普通的文本光标移动。"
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
