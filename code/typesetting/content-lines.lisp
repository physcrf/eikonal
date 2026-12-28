;;;; CM3 T2：内容行索引与「缝隙 ↔ 像素」的唯一几何入口。
;;;;
;;;; 行盒在成行时携带两个文档缝隙（START-POSITION / END-POSITION，见 box.lisp）；
;;;; 本文件按文档顺序把**所有**带位置的行（顶层、块内、表格/引用/嵌套列表里）收集
;;;; 成一个按缝隙排序的索引，然后只在这一个索引上回答：
;;;;
;;;;   * LAYOUT-LINE-INDEX     缝隙 + affinity → 行
;;;;   * LAYOUT-STOP-GEOMETRY  停靠点 → (x y ascent descent boundary-p)
;;;;   * LAYOUT-GAP-AT-PIXEL   像素 → 缝隙（命中）
;;;;   * LAYOUT-LINE-PREFIX-STOPS 行首生成前缀的字符位停靠点
;;;;
;;;; 包装行（行里只有一个 block-box）没有位置，不进索引：块路径在几何层没有落点。
;;;;
;;;; 绝对坐标的规则与 PAINT-TYPESET-LAYOUT 一致：行盒加自己的 LINE-BOX-Y，块/其它
;;;; 结构盒按 BOX-X / BLOCK-BOX-Y 叠放。现有 MAP-BOX-TREE 对嵌套行不累加行自己的 Y，
;;;; 所以这里用单独的走盒器（不能直接复用）。
(cl:in-package #:eikonal.typesetting)

;;; ---------------------------------------------------------------------------
;;; 行 → 位置（排版时写进 line-box）
;;; ---------------------------------------------------------------------------

(defun text-box-document-p (box)
  "True when TEXT-BOX names a document position.

Generated boxes — the line prefix (section numbers, list markers) and the
equation number — are DECORATION-BOXes with an **empty path**: they belong to no
document node, so `MAKE-DOCUMENT-POSITION-PATH` rejects them.  Geometry queries
must treat them like decorations, not content (2026-12-10: a caret after a
display equation hit the equation-number box through LAYOUT-STOP-GEOMETRY and
raised \"document-position 的路径不能为空\").
"
  (and (text-box-p box)
       (not (decoration-box-p box))
       (let ((path (text-box-path box)))
         (and path (plusp (length path))))))

(defun %object-box-document-path (box)
  "对象盒对应的文档路径；不是对象盒/没有路径给 NIL。"
  ; swallow-ok: 排版对象来源/行位置查询回落；文档数据不变
  (let ((source (ignore-errors (box-source box))))
    (and source
         (vectorp source)
         (plusp (length source))
         source)))

(defun box-document-p (box)
  "True when BOX names a document position (content text or inline object)."
  (or (text-box-document-p box)
      (and (%object-box-document-path box) t)))

(defun %content-boxes (line)
  "LINE 里参与文档位置的盒：内容文字盒和行内对象盒。"
  (remove-if-not #'box-document-p (line-box-boxes line)))

(defun %path-after (path)
  "PATH 之后那个缝隙的路径：末段加一（对象是原子，占一个槽位）。"
  (let ((copy (copy-seq (coerce path 'simple-vector))))
    (incf (aref copy (1- (length copy))))
    copy))

(defun %box-start-position (box)
  "BOX 左缘对应的文档缝隙，或 NIL。"
  (cond
    ((text-box-p box)
     (eikonal.document:make-document-position-path
      (text-box-path box) (text-box-start box)))
    ((%object-box-document-path box)
     (eikonal.document:make-document-position-path
      (%object-box-document-path box) 0))))

(defun %box-end-position (box)
  "BOX 右缘对应的文档缝隙，或 NIL。"
  (cond
    ((text-box-p box)
     (eikonal.document:make-document-position-path
      (text-box-path box) (text-box-end box)))
    ((%object-box-document-path box)
     (eikonal.document:make-document-position-path
      (%path-after (%object-box-document-path box)) 0))))

(defun text-box-covers-position-p (box position &optional document)
  "POSITION（文档缝隙）落在文字盒 BOX 的左缘到右缘之间吗。

比的是**文档位置**（路径 + 偏移），不是只比偏移。只比偏移的话，换行缝隙（路径已经换到
下一个节点、偏移 0）会「命中」上一行的第一个字：光标一格都没动，字却是别人的。用户
2026-12-10 报的「光标移动到行末按右，光标会再往右一个，然后反白显示行首的字符」就是
这条 —— 几何按文档位置找不到盒（停在行尾），光标格却按偏移找到了本行第一个字，于是
行尾的方块里画出了行首那个字。"
  (and (text-box-document-p box)
       (%gap<= (%box-start-position box) position document)
       (%gap<= position (%box-end-position box) document)))

(defun text-box-stop-offset (box position &optional document)
  "POSITION（盒左缘到右缘之间的缝隙）在文字盒 BOX 内的偏移。

同一个缝隙有两种拼法：盒右缘既能写成本盒的 `(path, END)`，也能写成下一个缝隙
`(下一节点, 0)`。后者直接取 `DOCUMENT-POSITION-OFFSET` 会得到 0，光标就退回盒的
左缘（行尾空白的盒右缘、内容盒的右缘都会中招）。给了 DOCUMENT 时按同一个缝隙比较，
命中盒右缘就取盒右缘的偏移。"
  (if (and document
           (eikonal.document:position-same-gap-p
            document position (%box-end-position box)))
      (text-box-end box)
      (eikonal.document:document-position-offset position)))

(defun %assign-line-positions (lines nodes base-path base-index document)
  "Write START-POSITION / END-POSITION into each of LINES (CM3 T2).

NODES is the paragraph's node list (NIL for an empty paragraph); BASE-PATH is the
container path and BASE-INDEX the paragraph's first local index.  A wrapper line
(only block boxes) keeps NIL positions: the block's inside has its own lines.

2026-12-11: positions are stored **canonical** (`(run, len)` folds to the next
gap).  The old raw spelling made one gap two different positions — line end and
next line start — and `POSITION=` (spelling equality) then treated them as
different places, which is what made arrow keys asymmetrical at line ends."
  (declare (ignore nodes))
  (dolist (line lines)
    (when (some (lambda (box) (typep box 'block-box)) (line-box-boxes line))
      ;; 包装行：块的内容在它自己的行里，这一行不写位置（几何层没有块路径光标）。
      (return-from %assign-line-positions lines))
    (let* ((boxes (%content-boxes line))
           (start (and boxes (%box-start-position (first boxes))))
           (end (and boxes (%box-end-position (car (last boxes))))))
      (unless start
        ;; 空行：后一个 break 的路径、偏移 0；文档/块末尾用尾隙。
        (let ((path (concatenate 'simple-vector base-path
                                 (vector (line-box-node-first line)))))
          (setf start (eikonal.document:make-document-position-path path 0)
                end start)))
      (flet ((canonical (position)
               (and position
                    ; swallow-ok: 排版对象来源/行位置查询回落；文档数据不变
                    (or (ignore-errors
                          (eikonal.document:document-position-canonical
                           document position))
                        position))))
        (setf (line-box-start-position line) (canonical start)
              (line-box-end-position line) (canonical end)))))
  lines)

;;; ---------------------------------------------------------------------------
;;; 内容行索引
;;; ---------------------------------------------------------------------------

(defstruct (content-line (:constructor %make-content-line
                                      (line y x ascent descent boxes prefix)))
  "一行可命中的内容：绝对 Y、行左缘绝对 X、行度量与盒（含行首前缀盒）。"
  (line nil)
  (y 0.0)
  (x 0.0)
  (ascent 0.0)
  (descent 0.0)
  (boxes '())
  (prefix nil))

(defvar *layout-content-line-cache* (make-hash-table :test #'eq :weakness :key)
  "LAYOUT -> (VECTOR . LAZY-TICK)。按惰性 tick 失效；版面对象换掉就自然淘汰。")

(defun %walk-line-boxes (box x y function)
  "按绘制规则遍历 BOX：对每个 line-box 调 (FUNCTION LINE ABS-X ABS-Y)。

绝对 Y 与 PAINT-TYPESET-LAYOUT 一致：行加 LINE-BOX-Y；块/其它结构盒按 BOX-X /
BLOCK-BOX-Y 叠放。
"
  (typecase box
    (line-box
     (let ((top (+ y (line-box-y box))))
       (funcall function box x top)
       (dolist (child (line-box-boxes box))
         ;; 结构盒（block-box / vbox / hbox）的坐标相对父行，自己的 X 不在子盒里；
         ;; 绘制时 `LINE-BOX-CHILD-PAINTER` 会给它们加上 `BOX-X`，遍历也要加。叶子
         ;; 文字/对象盒的 X 由停靠几何自己加，不能在这里加（会双倍）。
         (%walk-line-boxes child
                           (if (or (typep child 'vbox) (typep child 'hbox))
                               (+ x (box-x child))
                               x)
                           top function))))
    (block-box
     (dolist (child (vbox-children box))
       (%walk-line-boxes child
                         (+ x (box-x child))
                         (+ y (if (typep child 'line-box)
                                  0.0
                                  (block-box-y child)))
                         function)))
    (vbox
     (dolist (child (vbox-children box))
       (%walk-line-boxes child
                         (+ x (box-x child))
                         (+ y (if (typep child 'line-box)
                                  0.0
                                  (box-y child)))
                         function)))
    (hbox
     (dolist (child (hbox-children box))
       (%walk-line-boxes child (+ x (box-x child)) y function)))
    (t nil)))

(defun layout-content-lines (layout)
  "All positioned content lines of LAYOUT, in document order (a vector).

Cached on the layout's lazy tick.  Wrapper lines (no START-POSITION) are
skipped; nested block/table/cell lines are included with absolute Y."
  (let* ((tick (layout-%lazy-tick layout))
         (cached (gethash layout *layout-content-line-cache*)))
    (if (and cached (= (cdr cached) tick))
        (car cached)
        (let ((lines '()))
          (dolist (top (coerce (layout-lines layout) 'list))
            (%walk-line-boxes
             top 0.0 0.0
             (lambda (line x y)
               (when (line-box-start-position line)
                 (let ((boxes (line-box-boxes line)))
                   (push (%make-content-line
                          line y x
                          (line-box-ascent line)
                          (line-box-descent line)
                          boxes
                          (find-if #'text-box-line-prefix-p boxes))
                         lines))))))
          (let ((vector (coerce (nreverse lines) 'vector)))
            (setf (gethash layout *layout-content-line-cache*)
                  (cons vector tick))
            vector)))))

(defun %content-lines-invalidate (layout)
  "Drop LAYOUT's cached content-line index (tests/结构改动用；tick 也会失效它)。"
  (remhash layout *layout-content-line-cache*)
  layout)

;;; ---------------------------------------------------------------------------
;;; 缝隙比较与行查找
;;; ---------------------------------------------------------------------------

(defun %gap<= (left right &optional document)
  "LEFT 不晚于 RIGHT。给了 DOCUMENT 时，同一个缝隙的两种拼法
（`(run, len)` 与下一个缝隙）也算相等（见 `DOCUMENT-POSITION-CANONICAL`）。"
  (or (eikonal.document:position= left right)
      (eikonal.document:position< left right)
      (and document
           (eikonal.document:position-same-gap-p document left right))))

(defun %content-line-fits-p (line position)
  "POSITION 是否落在 LINE 的 [start, end] 上（软换行边界两行都算）。"
  (and (%gap<= (line-box-start-position (content-line-line line)) position)
       (%gap<= position (line-box-end-position (content-line-line line)))))

(defun %line-ends-at-gap-p (line position)
  "LINE 自己的内容是否正好在 POSITION 收尾（同一路径）—— 即 POSITION 是这一行的行尾缝隙。

`LAYOUT-LINE-INDEX` 在「上一行的 END == 这一行的 START」的缝隙上默认把光标留给上一行（软
换行就是这样）。可是段落/块边界也满足同一个条件：上一行是公式/图片行时，它的 END 就是下
一段的第一个节点，盒子里却没有字能落在那里。用户 2026-12-10 报「`In absorption` 行首宽度
不匹配、位置有偏差、没有反白直接盖住」就是这么来的 —— 上一行是公式行，光标按「上一行行
尾」算进公式里（x=743，在公式那一行），格子里又没有字。

看上一行最后一个内容盒（文字或对象）和行尾空白盒的右缘：都不在 POSITION，就说明这一行只
是「在 POSITION 之前结束」，POSITION 属于下一行的行首。"
  (let* ((line-box (content-line-line line))
         (content (car (last (%content-boxes line-box))))
         (trailing (line-box-trailing line-box)))
    (flet ((ends-here-p (box)
             (cond ((text-box-document-p box)
                    (eikonal.document:position=
                     position
                     (eikonal.document:make-document-position-path
                      (text-box-path box) (text-box-end box))))
                   ((box-p box)
                    (let ((path (%object-box-document-path box)))
                      (and path
                           (eikonal.document:position=
                            position
                            (eikonal.document:make-document-position-path path 0)))))
                   (t nil))))
      (or (and content (ends-here-p content))
          (and trailing (ends-here-p (car (last trailing))))))))

(defun layout-canonical-position (layout position)
  "POSITION 的规范缝隙：`(run, len)` 折成下一个缝隙（2026-12-11）。

布局造出来时带着 document，所以行尾的原始拼法 `(0,N)` 与「下一个缝隙」
`(i+1,0)` 在这里是同一件事。没有 document 的旧版面/手工布局原样返回。"
  (let ((document (layout-document layout)))
    (if (and document position (not (consp position)))
        ; swallow-ok: 排版对象来源/行位置查询回落；文档数据不变
        (or (ignore-errors (eikonal.document:document-position-canonical
                            document position))
            position)
        position)))

(defun layout-line-index (layout position &optional affinity)
  "The content line POSITION belongs to; AFFINITY picks at soft-wrap boundaries.

AFFINITY `:next' chooses the following line when two lines share the gap,
anything else chooses the earlier one.  NIL when LAYOUT has no positioned lines.
"
  (let ((lines (layout-content-lines layout))
        (position (layout-canonical-position layout position)))
    (when (plusp (length lines))
      (let* ((low 0)
             (high (1- (length lines)))
             (found nil))
        ;; 最后一个 start <= position 的行。
        (loop while (<= low high)
              do (let* ((mid (floor (+ low high) 2))
                        (line (aref lines mid))
                        (start (line-box-start-position (content-line-line line))))
                   (if (%gap<= start position)
                       (progn (setf found line
                                    low (1+ mid)))
                       (setf high (1- mid)))))
        (when found
          (let* ((position-line found)
                 (start (line-box-start-position (content-line-line position-line)))
                 (end (line-box-end-position (content-line-line position-line))))
            (cond
              ;; 缝隙正好是这行的行首、上一行也在这里结束：AFFINITY 决定。
              ((and (eikonal.document:position= position start)
                    (not (eq affinity :next)))
               (let ((previous (cl:position position-line lines :test #'eq)))
                 (if (and previous (plusp previous)
                          (eikonal.document:position=
                           (line-box-end-position
                            (content-line-line (aref lines (1- previous))))
                           position)
                          ;; 上一行真的在 POSITION 收尾才算软换行；段落/块边界（上一行
                          ;; 是公式/图片行）上 POSITION 是这一行的行首。
                          (%line-ends-at-gap-p (aref lines (1- previous)) position))
                     (aref lines (1- previous))
                     position-line)))
              ;; 行尾且下一行从这里开始：AFFINITY :NEXT 取下一行。
              ((and (eikonal.document:position= position end)
                    (eq affinity :next))
               (let ((index (cl:position position-line lines :test #'eq)))
                 (if (and index (< (1+ index) (length lines))
                          (eikonal.document:position=
                           (line-box-start-position
                            (content-line-line (aref lines (1+ index))))
                           position))
                     (aref lines (1+ index))
                     position-line)))
              (t position-line))))))))

;;; ---------------------------------------------------------------------------
;;; 停靠点 → 像素
;;; ---------------------------------------------------------------------------

(defun %line-first-content-box (line)
  (find-if #'box-document-p (content-line-boxes line)))

(defun %line-last-content-box (line)
  (car (last (%content-boxes (content-line-line line)))))

(defun %line-text-metrics (line)
  "The line's TEXT metrics (values ASCENT DESCENT), excluding inline objects.

  A tall formula/image sharing a visual line raises the line-box ascent/descent
  (the line layout has to reserve that height), but it is not the text the caret
  is covering.  Using the line metrics for every stop made a text caret as tall
  as the image/formula beside it (mnd.eikon: 「The second order has」 and an
  88px image on the same line -> a 93px caret over ordinary text).  Text stops
  use the text boxes' metrics and are shifted down to the shared baseline;
  object stops still use the object's own box (see LAYOUT-STOP-GEOMETRY).

  Lines with no text boxes (display formula/image alone, empty line) fall back
  to the line metrics: there is no text caret there to size separately."
  (let ((ascent nil)
        (descent 0.0))
    (dolist (box (content-line-boxes line))
      (when (text-box-p box)
        (setf ascent (max (or ascent 0.0) (box-height box))
              descent (max descent (box-depth box)))))
    (if ascent
        (values ascent descent)
        (values (content-line-ascent line) (content-line-descent line)))))

(defun %line-trailing-stop-x (line position &optional document)
  "POSITION 落在**被裁掉的行尾空白**里时的行内 X；不在里面给 NIL。

成行时行尾空白盒被裁出来放进 `LINE-BOX-TRAILING`：它们不占行宽，也不再出现在
`CONTENT-LINE-BOXES` 里（见 %TRIM-TRAILING-WHITESPACE）。少了这一眼，停在行尾空白里的
光标一律算成「行尾」，于是聊天输入框里按空格时字进了文档、光标却不动，要等下一个可见
字符整段跳过去 —— 用户 2026-12-10 报的「按空格无响应，再输入才会体现，多次空格只显示
一个」。旧版 `LAYOUT-CARET` 有一条专门的 %TRAILING-CARET-X 处理这件事，CM3 T2 把光标
几何搬进内容行时没跟过来，这里是补回来。

X 从行尾（`BOX-WIDTH`，即裁掉空白后的行宽）起逐盒往右加：裁剪时这些盒没被赋过
`BOX-X`，位置只能这样累出来。"
  (let* ((line-box (content-line-line line))
         (position-offset (eikonal.document:document-position-offset position))
         ;; 行尾空白在**最后一个正文盒之后**。带项目符号/悬挂缩进的行，盒的 X 抬起
         ;; 了缩进量而 (BOX-WIDTH LINE-BOX) 只是宽度之和，直接拿行宽当基准会把行尾
         ;; 光标放回正文里（盖住末尾几个字），所以取各正文盒右缘的最大值。
         (boxes (content-line-boxes line))
         (cursor-x (if boxes
                       (loop for b in boxes
                             maximize (+ (box-x b) (box-width b)))
                       (box-width line-box))))
    (dolist (box (line-box-trailing line-box))
      (when (text-box-covers-position-p box position document)
        (let* ((offset (if document
                           (text-box-stop-offset box position document)
                           position-offset))
               (offsets (text-box-offsets box))
               (relative (max 0 (min (- offset (text-box-start box))
                                     (1- (length offsets))))))
          (return-from %line-trailing-stop-x
            (+ cursor-x (aref offsets relative)))))
      (incf cursor-x (box-width box)))
    nil))

(defun %stop-prefix-p (stop)
  (and (consp stop) (eq (first stop) :prefix)))

(defun %stop-position (stop)
  (if (%stop-prefix-p stop) (second stop) stop))

(defun %stop-prefix-index (stop)
  (and (%stop-prefix-p stop) (third stop)))

(defun layout-stop-geometry (layout stop &optional affinity)
  "STOP 的像素几何：(values X Y ASCENT DESCENT BOUNDARY-P).

STOP is a document position (a gap) or `(:prefix POSITION K)` for the K-th
character cell of the generated line prefix.  Y is the top of the box the caret
covers, baseline-aligned within the line; ASCENT and DESCENT are the text
metrics for text/prefix stops and the object box metrics for an object stop.
BOUNDARY-P is true when the gap is a soft-wrap boundary (two lines share it;
AFFINITY picked one).
"
  (let* ((position (%stop-position stop))
         (prefix-index (%stop-prefix-index stop))
         (affinity (or affinity
                       (and (consp stop) (>= (length stop) 4)
                            (getf (cddr stop) :affinity))))
         (line (layout-line-index layout position affinity)))
    (when line
      (let* ((line-x (content-line-x line))
             (line-y (content-line-y line))
             (ascent (content-line-ascent line))
             (descent (content-line-descent line))
             (index (cl:position line (layout-content-lines layout) :test #'eq))
             (lines (layout-content-lines layout))
             (start (line-box-start-position (content-line-line line)))
             (end (line-box-end-position (content-line-line line)))
             ;; 只有**软换行**边界才算 BOUNDARY-P：两行共享缝隙还不够，上一行必须真的在
             ;; 这里收尾（`%LINE-ENDS-AT-GAP-P`）。段落/块边界（上一行是公式/图片行）
             ;; 也共享同一个缝隙，但那是下一段的行首 —— 当成软换行会让右键在行首空转一次
             ;; （`%DOCUMENT-SURFACE-CHARACTER-TARGET` 先翻侧再走），并把亲和度留在
             ;; `:next` 上。
             (boundary-p
               (or (and index (plusp index)
                        (eikonal.document:position= position start)
                        (eikonal.document:position=
                         (line-box-end-position
                          (content-line-line (aref lines (1- index))))
                         start)
                        (%line-ends-at-gap-p (aref lines (1- index)) start))
                   (and index (< (1+ index) (length lines))
                        (eikonal.document:position= position end)
                        (eikonal.document:position=
                         (line-box-start-position
                          (content-line-line (aref lines (1+ index))))
                         end)
                        (%line-ends-at-gap-p line end)))))
        (multiple-value-bind (text-ascent text-descent)
            (%line-text-metrics line)
          (cond
            (prefix-index
             (let ((prefix (content-line-prefix line)))
               (if prefix
                   (values (+ line-x (box-x prefix)
                              (aref (text-box-offsets prefix)
                                    (min prefix-index
                                         (1- (length (text-box-offsets prefix))))))
                           (+ line-y (- ascent text-ascent))
                           text-ascent text-descent boundary-p)
                   (values line-x (+ line-y (- ascent text-ascent))
                           text-ascent text-descent boundary-p))))
            (t
             (let* ((boxes (content-line-boxes line))
                    (document (layout-document layout))
                    ;; 行尾空白不在 BOXES 里（被裁进 LINE-BOX-TRAILING）：先问它，否则
                    ;; 行尾敲出来的空格会把光标按在行尾不动（见 %LINE-TRAILING-STOP-X）。
                    (trailing-x (%line-trailing-stop-x line position document))
                    (x (or (loop for box in boxes
                                 when (text-box-covers-position-p box position document)
                                   return (+ line-x (box-x box)
                                             (aref (text-box-offsets box)
                                                   (max 0 (min (- (text-box-stop-offset
                                                                   box position document)
                                                                  (text-box-start box))
                                                               (1- (length (text-box-offsets
                                                                            box)))))))
                                 when (and (%object-box-document-path box)
                                           (and (zerop (eikonal.document:document-position-offset position))
                                                (equalp (eikonal.document:document-position-path position)
                                                        (%object-box-document-path box))))
                                   ;; 对象缝隙的两个停靠位：左缘（affinity 不是 :AFTER）
                                   ;; 和右缘（:AFTER，多一个盒宽）；调用方再加对象后面的
                                   ;; 细缝宽度。
                                   return (+ line-x (box-x box)
                                             (if (eq affinity :after)
                                                 (box-width box)
                                                 0)))
                           ;; 行尾空白里：X 由 %LINE-TRAILING-STOP-X 给，已相对行左缘。
                           (and trailing-x (+ line-x trailing-x))
                           (let ((first-box (%line-first-content-box line))
                                 (last-box (%line-last-content-box line)))
                             (cond
                               ;; 行上没有任何文档文字盒（空标题：唯一的盒是生成前缀「1 」）。
                               ;; 这时光标要落在前缀**之后**——文字本来该开始的位置；落在行左缘
                               ;; 会正好盖住节号那一位，而那里没有文档字符可重画，光标块一涂
                               ;; 「1」就没了（用户 2026-12-24：「标题删除最后一个字符后 1 看不见
                               ;; 了，光标跑到编辑区最前面」）。
                               ((null first-box)
                                (let ((prefix (content-line-prefix line)))
                                  (if prefix
                                      (+ line-x (box-x prefix) (box-width prefix))
                                      line-x)))
                               ((%gap<= position start)
                                (+ line-x (box-x first-box)))
                               (t
                                (+ line-x (box-x last-box)
                                   (box-width last-box)))))))
                    (object-box
                      (find-if (lambda (box)
                                 (and (%object-box-document-path box)
                                      (zerop (eikonal.document:document-position-offset position))
                                      (equalp (eikonal.document:document-position-path position)
                                              (%object-box-document-path box))))
                               boxes)))
               ;; 对象位置用对象自己的盒高/深（旧 LAYOUT-PATH-CARET 的行为：光标块
               ;; 与对象同高）；文字/行尾用该行文字盒的度量，并按共用基线对齐。
               ;; 对象盒在行内按基线对齐（盒顶在基线之上 box-height），所以盒顶是
               ;; line-y + (ascent - box-height)，不是行顶；行间公式独占一行时
               ;; line-ascent 就是盒高，结果不变。少了这一项行内公式两侧的细光标
               ;; 贴行顶、底端离开基线（用户 2026-12-15）。
               (if object-box
                   (values x (+ line-y (- ascent (box-height object-box)))
                           (box-height object-box)
                           (box-depth object-box) boundary-p)
                   (values x (+ line-y (- ascent text-ascent))
                           text-ascent text-descent boundary-p))))))))))

(defun layout-line-prefix-stops (layout position &optional affinity)
  "The prefix character stops of POSITION's line: a list of `(:prefix POSITION K)'.

K runs over the prefix box's character cells (0 … len-1).  NIL when the line has
no generated prefix.
"
  (let* ((line (layout-line-index layout position affinity))
         (prefix (and line (content-line-prefix line))))
    (when prefix
      (let ((count (1- (length (text-box-offsets prefix)))))
        (loop for index below count
              collect (list :prefix position index))))))

;;; ---------------------------------------------------------------------------
;;; 像素 → 缝隙（命中）
;;; ---------------------------------------------------------------------------

(defun %line-at-y (lines y)
  "The content line whose vertical band contains Y; clamps to the nearest line."
  (let ((found nil))
    (loop for line across lines
          for top = (content-line-y line)
          for bottom = (+ top (content-line-ascent line)
                          (content-line-descent line))
          do (cond ((<= top y bottom) (return line))
                   ((< top y) (setf found line))
                   (t (return (or found line))))
          finally (return (or found (and (plusp (length lines))
                                         (aref lines (1- (length lines)))))))))

(defun %text-box-column (box x line-x)
  "TEXT-BOX 内 X 落在第几个字符位（0 起；超过盒尾给字符数）。"
  (let* ((left (+ line-x (box-x box)))
         (offsets (text-box-offsets box))
         (count (1- (length offsets))))
    (loop for index below count
          when (< x (+ left (aref offsets (1+ index))))
            return index
          finally (return count))))

(defun layout-gap-at-pixel (layout x y)
  "像素 (X, Y) → 最近的缝隙（文档位置或 `(:prefix POSITION K)`）；空版面给 NIL.

Y is clamped to the first/last line; X inside a text box interpolates to a
column, inside an object box gives the object's position, on a generated prefix
gives a prefix stop; whitespace inside the line goes to the gap after the last
content box (the line end).
"
  (let* ((lines (layout-content-lines layout))
         (line (and (plusp (length lines)) (%line-at-y lines y))))
    (when line
      (let* ((line-x (content-line-x line))
             (position (line-box-start-position (content-line-line line)))
             (prefix (content-line-prefix line)))
        (cond
          ;; 行首生成前缀：点进去就是前缀停靠位。
          ((and prefix
                (<= (+ line-x (box-x prefix)) x)
                (< x (+ line-x (box-x prefix) (box-width prefix))))
           (list :prefix position
                 (%text-box-column prefix x line-x)))
          (t
           (let ((boxes (content-line-boxes line)))
             (dolist (box boxes)
               (let ((left (+ line-x (box-x box)))
                     (right (+ line-x (box-x box) (box-width box))))
                 (when (and (text-box-document-p box)
                            (<= left x)
                            (< x right))
                   (return-from layout-gap-at-pixel
                     (eikonal.document:make-document-position-path
                      (text-box-path box)
                      (+ (text-box-start box)
                         (%text-box-column box x line-x)))))
                 (when (and (%object-box-document-path box)
                            (<= left x)
                            (< x right))
                   (return-from layout-gap-at-pixel
                     (eikonal.document:make-document-position-path
                      (%object-box-document-path box) 0)))))
             ;; 行内空白/行尾：盒左边之前算行首，其余算这一行最后一个内容盒之后的缝隙。
             (let ((content (remove-if-not #'box-document-p boxes)))
               (if (and content
                        (< x (+ line-x (box-x (first content)))))
                   position
                   (line-box-end-position (content-line-line line)))))))))))

;;; ---------------------------------------------------------------------------
;;; 光标细胞（caret cell）：位置 + 软换行侧
;;; ---------------------------------------------------------------------------
;;;
;;; 2026-12-11 S3：光标在用户眼里是「屏幕上的一个格」，在文档里是「一个缝隙」。两者
;;; 差一个 `SIDE`（软换行边界两侧）：同一个缝隙既是上一行行尾、又是下一行行首。
;;; 把 `(position . side)` 收成一个对象之后：
;;;
;;;   - `CARET-CELL-NEXT` / `CARET-CELL-PREV` 是**总函数**（走不动给 NIL），左右移动
;;;     不再在 GUI 里手写「先翻侧再走」的分支；
;;;   - `CARET-CELL-VERTICAL` 是纵向邻居总函数：候选行必须真的在方向上、落点细胞
;;;     必须真的换 y，取代「搜索 + 一堆跳过规则」；
;;;   - `CHECK-CARET-ESCAPE` 的单调性就是这两个函数的契约。
;;;
;;; 块路径上的缝隙一律先折成块内第一叶（光标不能落在块路径上），这样「判断的位置」
;;; 和 `SET-CARET` 最终写入的位置是同一个。

(defparameter +caret-cell-y-tolerance+ 0.5
  "纵向邻居「真的换了一行」的像素容差。")

(defstruct (caret-cell (:constructor %make-caret-cell (position side))
                        (:conc-name caret-cell-))
  "一个光标格：文档缝隙 + 软换行侧（NIL / :NEXT）。"
  (position nil)
  (side nil))

(defun fold-block-gap (document position)
  "把块路径上的缝隙折成块内第一个叶子缝隙；其它位置原样返回。

光标永远不落在块路径上（CM3 §1.1）。这个折叠必须发生在**判断几何之前**，否则
上下移动会按块起点算几何、写入时又被折回块内第一行（2026-12-11 嵌套块循环）。"
  (if (and document position)
      (let* ((path (eikonal.document:document-position-path position))
             (node (eikonal.document:document-node-at-path document path)))
        (if (and node (eq (eikonal.document:node-kind node) :block)
                 (zerop (eikonal.document:document-position-offset position)))
            (or (eikonal.document:document-gap-next document position) position)
            position))
      position))

(defun %root-block-gap-is-block-start-p (document position)
  "顶层块前缝隙是否应折成块首（而不是上一行行尾）。

块前有显式 :LINE-BREAK，或者在文档起点时，块路径就是块自己那一行的行首。前一个
顶层节点是文字/行内对象时，块前缝隙才是上一行的行尾；前一个节点是块时保持版面
的行尾判断（紧邻的两个块之间没有显式换行，删除后光标可能正停在那里）。
"
  (let ((path (eikonal.document:document-position-path position)))
    (and (= (length path) 1)
         (zerop (eikonal.document:document-position-offset position))
         (< (aref path 0) (eikonal.document:document-node-count document))
         (let ((node (eikonal.document:document-node-at document (aref path 0))))
           (and (eq (eikonal.document:node-kind node) :block)
                (let ((index (aref path 0)))
                  (or (zerop index)
                      (let ((previous (eikonal.document:document-node-at
                                       document (1- index))))
                        (eq (eikonal.document:node-kind previous)
                            :line-break)))))))))

(defun layout-fold-block-gap (layout position)
  "Fold a block gap forward only when the folded gap sits on the same content line.

顶层块边界缝隙属于**上一行**的行尾（光标就画在上一节正文末尾）；无条件折成块内第一行
的行首以后，`CARET-CELL-LINE` / `CARET-CELL-GEOMETRY` 都按块的第一行算，从上一节末尾
按 ↓ 就成了从标题行往下走，直接跳过标题落到正文行（用户 2026-12-24，derivations.eikon：
删掉标题行和正文行之后光标停在上一节末尾，按下跳过下一个标题行）。块和上一段同一行
（行内块）时折叠照旧，2026-12-11 的嵌套块循环不受影响。"
  (let ((folded (fold-block-gap (layout-document layout) position)))
    (if (and folded
             (not (eikonal.document:position= folded position))
             (let ((line (layout-line-index layout position))
                   (folded-line (layout-line-index layout folded)))
               (or (null line) (null folded-line) (eq line folded-line)
                   ;; 版面行索引可能把文件起点/LINE-BREAK/块后面的块前缝隙算在
                   ;; 上一行；文档结构说它是块自己的行首，仍要折进去。
                   (%root-block-gap-is-block-start-p
                    (layout-document layout) position))))
        folded
        position)))

(defun %object-gap-position-p (layout position)
  "True when POSITION is the gap just before an inline-object node.

行内对象在文档里只有一个缝隙（对象节点、offset 0），屏幕上却有两个「光标在对象外面」
的停靠位：对象左缘（side NIL）和对象右缘（side :AFTER）。光标先停在边界位，再按一次
同方向键才进出对象（用户 2026-12-15：最左/最右要有个位置表明光标在公式外面）。"
  (let* ((document (layout-document layout))
         (node (and document position
                    ; swallow-ok: 排版对象来源/行位置查询回落；文档数据不变
                    (ignore-errors
                      (eikonal.document:document-node-at-path
                       document
                       (eikonal.document:document-position-path position))))))
    (and node
         (eq (eikonal.document:node-kind node) :inline-object)
         (zerop (eikonal.document:document-position-offset position)))))

(defun %object-after-stop-p (layout position)
  "行内对象缝隙 POSITION 是否另有 :AFTER（对象右缘）停靠位。

对象后面紧跟**同一视觉行**的文字时（行内公式后面跟着 \" vanishes\"），对象后的
缝隙本身就是文本光标格，已经站在对象右缘：再给一个 :AFTER 停靠位只会与它重合成
两个同x的格子，按一次键屏幕不动（用户 2026-12-15「光标在行内公式两边表现异常」）。
只有对象后面没有同行文字（独占一行的行间公式、行末/软换行边界的公式）才需要 :AFTER。"
  (when (and layout position (%object-gap-position-p layout position))
    (let* ((document (layout-document layout))
           (line (layout-line-index layout position))
           (next (and document
                      (eikonal.document:document-gap-next document position)))
           (next-line (and next (layout-line-index layout next))))
      (or (null next-line)
          (not (eq line next-line))))))

(defun caret-cell (layout position &optional side)
  "规范化的光标格：折叠块路径、折成规范缝隙；SIDE 只在真正有两个停靠位时保留。

两个停靠位：软换行边界的 :NEXT（下一行行首）和行末行内对象缝隙的 :AFTER（对象
右缘）；对象左缘就是 SIDE NIL。紧跟同行文字的行内对象只有一个缝隙，对象后的文本
格就是右边界位（见 `%OBJECT-AFTER-STOP-P`）。布局没有 document 时（手工版面）只做
位置搬运，不做语义折叠。"
  (let* ((position (if layout
                       (layout-fold-block-gap
                        layout (layout-canonical-position layout position))
                       position))
         (boundary (and layout position
                        (nth-value 4 (layout-stop-geometry layout position))))
         (object-p (and layout position (%object-gap-position-p layout position)))
         (after-p (and object-p (%object-after-stop-p layout position))))
    (%make-caret-cell position
                      (cond
                        ((and after-p (eq side :after)) :after)
                        ((and boundary (eq side :next)) :next)
                        (t nil)))))

(defun caret-cell= (first second)
  "两个细胞是同一个（位置相同、侧相同）。"
  (and (caret-cell-p first) (caret-cell-p second)
       (eikonal.document:position= (caret-cell-position first)
                                   (caret-cell-position second))
       (eql (caret-cell-side first) (caret-cell-side second))))

(defun caret-cell-line (layout cell)
  "细胞所在的 CONTENT-LINE（SIDE 决定共享边界落在哪一行）。"
  (and cell
       (layout-line-index layout (caret-cell-position cell) (caret-cell-side cell))))

(defun caret-cell-geometry (layout cell)
  "细胞的 (values X Y ASCENT DESCENT BOUNDARY-P)。"
  (and cell
       (layout-stop-geometry layout (caret-cell-position cell) (caret-cell-side cell))))

(defun caret-cell-next (layout cell)
  "屏幕顺序的下一个细胞；文档尾给 NIL。

右下：共享边界上先翻到下一行行首（同一个缝隙、side :NEXT），行内对象缝隙上先走到
对象右缘（同一个缝隙、side :AFTER），再走下一个缝隙；普通缝隙直接走
`DOCUMENT-GAP-NEXT`。"
  (when cell
    (let* ((position (caret-cell-position cell))
           (side (caret-cell-side cell))
           (document (layout-document layout))
           (boundary (nth-value 4 (layout-stop-geometry layout position)))
           (object-p (%object-gap-position-p layout position)))
      (cond
        ((and object-p (null side) (%object-after-stop-p layout position))
         (caret-cell layout position :after))
        ((and boundary (null side))
         (caret-cell layout position :next))
        (t
         (let ((next (and document
                          (eikonal.document:document-gap-next document position))))
           (and next (caret-cell layout next nil))))))))

(defun caret-cell-prev (layout cell)
  "屏幕顺序的上一个细胞；文档头给 NIL。

向左落在共享边界上时，落到下一行的行首（side :NEXT），不是上一行行尾；向左落到
行内对象缝隙上时落在对象右缘（side :AFTER）—— 光标在对象外面，再按一次左才进对象。"
  (when cell
    (let* ((position (caret-cell-position cell))
           (side (caret-cell-side cell))
           (document (layout-document layout))
           (boundary (nth-value 4 (layout-stop-geometry layout position)))
           (object-p (%object-gap-position-p layout position)))
      (cond
        ((and object-p (eq side :after))
         (caret-cell layout position nil))
        ((and boundary (eq side :next))
         (caret-cell layout position nil))
        (t
         (let ((previous (and document
                              (eikonal.document:document-gap-prev document position))))
           (when previous
             (caret-cell layout previous
                         (cond
                           ((and (%object-gap-position-p layout previous)
                                 (%object-after-stop-p layout previous))
                            :after)
                           ((nth-value 4 (layout-stop-geometry layout previous)) :next)
                           (t nil))))))))))

(defun %content-line-clamp-x (line x)
  "把纵向移动的像素命中 X 夹进 LINE 自己的内容范围（首内容盒左缘 … 末内容盒右缘）。

行间公式这一行通常只有一个窄/居中的盒：下面一行的光标 x 落在公式盒右缘之外时，
`LAYOUT-GAP-AT-PIXEL` 会把命中算成这一行的行尾缝隙，而那个缝隙和相邻段落共享、
解析到别的行上，落点细胞 y 不变被丢掉，搜索继续往上，整条行间公式就被跳过
（用户 2026-12-16）。夹进本行内容范围后命中必然落在这一行上。"
  (let ((line-x (content-line-x line))
        (first-box (%line-first-content-box line))
        (last-box (%line-last-content-box line)))
    (if (null first-box)
        x
        (let ((left (+ line-x (box-x first-box)))
              (right (+ line-x (box-x last-box) (box-width last-box))))
          (cond ((< x left) left)
                ((<= x right) x)
                ;; 行外右边：文字行的行尾缝隙就是本行文字的结束位置（行尾停靠位），
                ;; 夹到 right 保持原来的行为；对象行（行间公式）的行尾缝隙属于
                ;; 下一行，夹回盒内一点，命中才是这个对象自己的停靠位。
                ((typep last-box 'text-box) right)
                (t (max left (- right 0.01))))))))

(defun %content-line-inside-x (line x)
  "把 X 推到 LINE 某个内容盒内部一点，给「夹到行尾的命中落到相邻行上」兜底。

  行尾缝隙（`LINE-BOX-END-POSITION`）和下一行的行首是同一个文档缝隙时（标题块后面
  直接跟正文、中间没有 :line-break，见 derivations.eikon），按行尾命中解析出来的是
  下一行的细胞：比 y 时这一行整个被跳过（用户 2026-12-24）。退到盒内一点，命中才是
  这一行自己的文字。"
  (let* ((first-box (%line-first-content-box line))
         (last-box (%line-last-content-box line)))
    (when last-box
      (let ((left (+ (content-line-x line) (box-x first-box)))
            (right (+ (content-line-x line) (box-x last-box) (box-width last-box))))
        (cond ((< x left) (+ left 0.01))
              ((< x right) x)
              (t (max left (- right 0.01))))))))

(defun %content-line-vertical-candidate (layout target target-y x direction from-y)
  "在候选行 TARGET 上按像素 X 命中一个光标细胞；落点必须就在这一行、且真的换了 y。"
  (let* ((hit (layout-gap-at-pixel layout x (+ target-y 1.0)))
         (hit-position (and hit (if (consp hit) (second hit) hit))))
    (when hit-position
      (let* ((hit-position (layout-fold-block-gap layout hit-position))
             (side (and (eikonal.document:position=
                         hit-position
                         (line-box-start-position (content-line-line target)))
                        (nth-value 4 (layout-stop-geometry layout hit-position))
                        :next))
             (candidate (caret-cell layout hit-position side))
             (to-y (nth-value 1 (caret-cell-geometry layout candidate))))
        (when (and (numberp to-y)
                   (eq (caret-cell-line layout candidate) target)
                   (if (eq direction :up)
                       (< to-y (- from-y +caret-cell-y-tolerance+))
                       (> to-y (+ from-y +caret-cell-y-tolerance+))))
          candidate)))))

(defun caret-cell-vertical (layout cell direction &key goal-x)
  "纵向上/下的邻居细胞（总函数）；到头给 NIL。

候选行必须与当前细胞**不同 y** 且方向一致；落点细胞的 y 也必须真的在方向上
（0.5 容差）——同一 y 的落点（块行共用块起点、表格同一行的另一格）跳过，继续找
更远的候选行。找不到就不动，不再返回一个「位置变了、屏幕没动」的细胞。

像素命中的 x 先夹进候选行自己的内容范围（`%CONTENT-LINE-CLAMP-X`）：候选行比
当前行窄（行间公式）时，行外的 x 不能把命中算到相邻行共享的缝隙上。"
  (when (and cell (member direction '(:up :down)))
    (let* ((lines (layout-content-lines layout))
           (line (caret-cell-line layout cell))
           (document (layout-document layout)))
      (when (and line (plusp (length lines)))
        (let* ((here (cl:position line lines :test #'eq))
               (step (if (eq direction :up) -1 1)))
          (when here
            (multiple-value-bind (from-x from-y)
                (caret-cell-geometry layout cell)
              (when (numberp from-y)
                (let ((x (or goal-x from-x)))
                  (loop for next = (+ here step) then (+ next step)
                        while (and (<= 0 next) (< next (length lines)))
                        do (let* ((target (aref lines next))
                                  (target-y (content-line-y target))
                                  (target-x (%content-line-clamp-x target x))
                                  (candidate
                                    (and (if (eq direction :up)
                                             (< target-y from-y)
                                             (> target-y from-y))
                                         (or (%content-line-vertical-candidate
                                              layout target target-y target-x
                                              direction from-y)
                                             ;; 夹到行尾的命中落到相邻行上时（标题块
                                             ;; 后面直接跟正文），退到盒内一点再命中一次。
                                             (let ((inside (%content-line-inside-x
                                                            target target-x)))
                                               (and inside
                                                    (%content-line-vertical-candidate
                                                     layout target target-y inside
                                                     direction from-y)))))))
                             (when candidate
                               (return candidate)))
                        finally (return nil)))))))))))
