;;;; 查询：选区按字符截断、对象盒带回节点下标。
(in-package #:eikonal.typesetting.tests)

(def-suite :typesetting/query :in :typesetting)

(in-suite :typesetting/query)

(test selection-clips-inside-text-box
  (let* ((document (eikonal.document:make-text-document "hello"))
         (layout (typeset-document document (make-fixed-metrics) :width 200))
         (range (eikonal.document:make-document-range
                 (eikonal.document:make-document-position 0 1)
                 (eikonal.document:make-document-position 0 3)))
         (rects (layout-selection-rects layout range)))
    (is (= 1 (length rects)))
    ;; 固定度量 8px/字符：选 "el" 是 16px，不是整个 "hello" 的 40px。
    (is (= 16.0 (third (first rects))))))

(test selection-rects-respect-y-band
  "选区矩形可以按纵向带过滤：局部重画只要看得见的那几行。

大选区每键都全量构造矩形会把方向键拖慢（用户 2026-11-30 报选区操作尤其卡）；
过滤后行数以外的一律不出现，带内的矩形与全量结果相同。
"
  (let* ((document (eikonal.document:make-text-document (format nil "alpha~%beta~%gamma")))
         (layout (typeset-document document (make-fixed-metrics) :width 200))
         (range (eikonal.document:make-document-range
                 (eikonal.document:make-document-position 0 0)
                 (eikonal.document:make-document-position
                  (eikonal.document:document-node-count document) 0)))
         (all (layout-selection-rects layout range))
         (line (aref (layout-lines layout) 1))
         (y (line-box-y line))
         (height (box-height line))
         (band (layout-selection-rects layout range
                                       :y-min y :y-max (+ y height))))
    (is (= 3 (length all)))
    (is (= 1 (length band)))
    (is (= y (second (first band))))
    (is (= height (fourth (first band))))))

(test y-band-selection-keeps-box-x
  "带纵向过滤的选区矩形不能把行内盒的 X 加两遍。

MAP-BOX-TREE-IN-Y 回调的 X 与 MAP-BOX-TREE 一样是「行盒左边」，盒自己的
BOX-X 由 %PATH-SELECTION-RECTS 加。以前前者多加了 BOX-X，屏幕上第一个字之后
的选区整体右移一个盒宽（用户 2026-11-30 报「一些蓝一些不蓝」）。
"
  (let* ((document (eikonal.document:make-text-document "alpha beta"))
         (layout (typeset-document document (make-fixed-metrics) :width 200))
         (range (eikonal.document:make-document-range
                 (eikonal.document:make-document-position 0 0)
                 (eikonal.document:make-document-position 0 10)))
         (all (layout-selection-rects layout range))
         (line (aref (layout-lines layout) 0))
         (y (line-box-y line))
         (height (box-height line))
         (band (layout-selection-rects layout range
                                       :y-min y :y-max (+ y height))))
    (is (equal all band))
    (is (equal '(0.0 40.0 48.0)
               (mapcar #'first band)))))

(test object-box-carries-node-index
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-text-run "a")
                                 (eikonal.document:make-inline-object 42)
                                 (eikonal.document:make-text-run "b"))))
         (layout (typeset-document document (make-fixed-metrics) :width 100))
         (boxes (layout-boxes-in layout 0 100))
         (object-box (find-if (lambda (box) (not (text-box-p box))) boxes)))
    (is (not (null object-box)))
    (is (= 1 (nth-value 0 (test-position-at
                          layout (+ (box-x object-box) 1) 1))))))

(test annotation-attributes-invalidate-layout
  (let* ((document (eikonal.document:make-text-document "hello"))
         (annotation (eikonal.document:make-annotation
                      (eikonal.document:make-document-position 0 0)
                      (eikonal.document:make-document-position 0 2)
                      (list :ink :red))))
    (eikonal.document:document-add-annotation document annotation)
    (let* ((first (typeset-document document (make-fixed-metrics) :width 200))
           (version (layout-version first)))
      ;; 只改属性、不动位置：缓存键必须含属性，否则会一直复用旧样式/旧度量。
      (setf (eikonal.document:annotation-attributes annotation) (list :ink :blue))
      (let ((second (typeset-document document (make-fixed-metrics) :width 200)))
        (is (not (eq first second)))
        (is (> (layout-version second) version))))))

(test right-aligned-caret-and-hit-follow-box-x
  "右对齐的行：光标和命中都用盒自己的 X，不从 0 累加盒宽。

聊天把用户消息整段右对齐（`%SHIFT-LINE-X` 只改 BOX-X，行宽不变）。按盒宽累加出来的
x 是 0 —— 光标画在气泡左边的空白里（方块里还带着正文那个字），点在气泡上反而落空。
用户 2026-11-03 报「光标滑过那一行左边，会显露出同样的输入内容」，就是它。"
  (let* ((document (eikonal.document:make-text-document "hello"))
         (layout (typeset-document
                  document (make-fixed-metrics) :width 200
                  :paragraph-style (lambda (nodes width &optional base)
                                     (declare (ignore nodes base))
                                     (list :align :right
                                           :align-width width
                                           :group :probe))))
         (line (aref (layout-lines layout) 0))
         (box (first (line-box-boxes line))))
    (is (plusp (box-x box)))
    (multiple-value-bind (x y)
        (test-caret layout (eikonal.document:make-document-position 0 0))
      (declare (ignore y))
      (is (= (box-x box) x)))
    ;; CM3：命中会夹到这一行最近的缝隙；点右侧空白/行左沿给行首，不再给 NIL。
    (multiple-value-bind (index offset)
        (test-position-at layout 0 (line-box-y line))
      (is (eql 0 index))
      (is (eql 0 offset)))
    ;; 点在盒上：第一个字符。
    (is (= 0 (nth-value 1 (test-position-at
                           layout (+ (box-x box) 1) (line-box-y line)))))))

(test indented-paragraph-starts-after-indent
  "段首缩进（`:indent`）：行整体右移、可排宽度让出这一档。

聊天用它把过程串展开后的成员行缩进在总账抬头下面（用户 2026-11-04 要「总账行是一个
总框包含其他折叠行」）。缩进只动 X 与折行宽度，段前/段后留白和组逻辑不变。"
  (let* ((document (eikonal.document:make-text-document "hello world"))
         (style (lambda (nodes width &optional base)
                  (declare (ignore nodes width base))
                  (list :indent 16 :group :probe)))
         (layout (typeset-document document (make-fixed-metrics) :width 200
                                   :paragraph-style style))
         (line (aref (layout-lines layout) 0))
         (boxes (line-box-boxes line)))
    (is (= 16.0 (box-x (first boxes))))
    ;; 固定度量 8px/字符：可用 200-16=184 时 "hello world"（11 字）仍是一行。
    (is (= 1 (length (layout-lines layout))))
    ;; 光标跟缩进走。
    (multiple-value-bind (x y)
        (test-caret layout (eikonal.document:make-document-position 0 0))
      (declare (ignore y))
      (is (= 16.0 x)))
    ;; 折行宽度让出缩进：12 个字（96px）在 90px 的可用宽度里要折，不缩进时不用折。
    (let* ((narrow (typeset-document document (make-fixed-metrics) :width 95
                                      :paragraph-style style))
           (plain (typeset-document document (make-fixed-metrics) :width 95)))
      (is (> (length (layout-lines narrow)) (length (layout-lines plain)))))))

(test soft-wrap-boundary-has-two-caret-sides
  "软换行边界：同一个 offset 在上一行行尾、下一行行首各有一个画法。

`LAYOUT-CARET` 默认给上一行行尾并报告 boundary-p；`:prefer-next-line` 给下一行行首。
Surface 靠这两个值让左右键在断点两侧各停一站（用户 2026-11-04 报「在句尾按右键无
反应，再按一次直接越过」）。"
  (let* ((document (eikonal.document:make-text-document "abcdefghij"))
         (layout (typeset-document document (make-fixed-metrics) :width 24))
         (lines (layout-lines layout))
         (position (eikonal.document:make-document-position 0 3)))
    (is (> (length lines) 1))
    (multiple-value-bind (x y ascent descent boundary-p)
        (test-caret layout position)
      (declare (ignore ascent descent))
      (is (not (null boundary-p)))
      (is (= 24.0 x))
      (is (= (line-box-y (aref lines 0)) y)))
    (multiple-value-bind (x y ascent descent boundary-p)
        (test-caret layout position :prefer-next-line t)
      (declare (ignore ascent descent))
      (is (not (null boundary-p)))
      (is (= 0.0 x))
      (is (= (line-box-y (aref lines 1)) y)))
    ;; 不在断点的位置没有第二个画法。
    (is (null (nth-value 4 (test-caret
                            layout
                            (eikonal.document:make-document-position 0 2)))))))

(test block-path-index-matches-full-scan
  "块内路径索引与全树扫描给出同样的 caret 位置/行度量。

CR1.3 把 `LAYOUT-PATH-CARET` 从每次 `MAP-BOX-TREE` 改成按 path 查询；这条用
一份带块版面把索引结果和逐盒扫描的参考结果逐项比较，防止索引漏盒/错行。
"
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-block
                                  :quote
                                  (list (eikonal.document:make-text-run "abc")
                                        (eikonal.document:make-line-break)
                                        (eikonal.document:make-text-run "def")))
                                 (eikonal.document:make-text-run "tail"))))
         (layout (typeset-document document (make-fixed-metrics) :width 300)))
    (labels ((reference (path offset)
               (let ((path (coerce path 'simple-vector))
                     (target nil))
                 (eikonal.typesetting:map-box-tree
                  layout
                  (lambda (box bx by line)
                    (when (and (null target)
                               (eikonal.typesetting:text-box-p box)
                               (equalp path (eikonal.typesetting:text-box-path box))
                               (<= (eikonal.typesetting:text-box-start box) offset)
                               (<= offset (eikonal.typesetting:text-box-end box)))
                      (setf target (list box bx by line)))))
                 (when target
                   (destructuring-bind (box bx by line) target
                     (let* ((relative (- offset (eikonal.typesetting:text-box-start box)))
                            (offsets (eikonal.typesetting:text-box-offsets box))
                            (dx (cond ((< relative (1- (length offsets)))
                                       (aref offsets relative))
                                      ((= relative (1- (length offsets)))
                                       (eikonal.typesetting:box-width box))
                                      (t 0.0))))
                       (list (+ bx (eikonal.typesetting:box-x box) dx)
                             by
                             (if line (eikonal.typesetting:line-box-ascent line)
                                 (eikonal.typesetting:box-height box))
                             (if line (eikonal.typesetting:line-box-descent line)
                                 (eikonal.typesetting:box-depth box))
                             nil)))))))
      (dolist (entry '((#(0 0) 1) (#(0 0) 2) (#(0 2) 0) (#(0 2) 3)))
        (destructuring-bind (path offset) entry
          (let ((indexed (multiple-value-list
                          (test-path-caret
                           layout path offset)))
                (scanned (reference path offset)))
            (is (equalp indexed scanned) (format nil "~s @~d: ~s vs ~s"
                                                 path offset indexed scanned))))))
    ;; 最内层块查询：块内路径有块，块外没有。
    (multiple-value-bind (block bx by)
        (eikonal.typesetting:layout-innermost-block-at-path layout #(0 2))
      (declare (ignore bx by))
      (is (not (null block))))
    (is (null (nth-value 0
                         (eikonal.typesetting:layout-innermost-block-at-path
                          layout #(1)))))
    ;; strict-end：盒尾 offset 不属于这个盒。
    (let* ((box-at-end (eikonal.typesetting:layout-path-text-box-at
                        layout #(0 0) 3 :strict-end t))
           (box-inclusive (eikonal.typesetting:layout-path-text-box-at
                           layout #(0 0) 3)))
      (is (null box-at-end))
      (is (not (null box-inclusive))))))

(test block-selection-rects-y-band-prunes
  "带块选区按 y 带只走可见行：过滤结果等于全量里落在带内的那几条。

CR1.4：目录/代码卡在 layout 里是一整块；块行盒自己的 BY 是块顶，行内 y 在
LINE-BOX-Y，剪枝必须按「块顶 + 行长 y」算，不能拿 MAP-BOX-TREE 给的 by。
"
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-block
                                  :quote
                                  (list (eikonal.document:make-text-run "aaa")
                                        (eikonal.document:make-line-break)
                                        (eikonal.document:make-text-run "bbb")
                                        (eikonal.document:make-line-break)
                                        (eikonal.document:make-text-run "ccc")))
                                 (eikonal.document:make-text-run "tail"))))
         (layout (typeset-document document (make-fixed-metrics) :width 300))
         (range (eikonal.document:make-document-range
                 (eikonal.document:make-document-position-path #(0 0) 0)
                 (eikonal.document:document-end-position document)))
         (all (layout-selection-rects layout range))
         (y (second (second all)))
         (height (fourth (second all)))
         (band (layout-selection-rects layout range
                                       :y-min (1+ y) :y-max (+ y height -1))))
    (is (= 4 (length all)))
    (is (= 1 (length band)))
    (is (= y (second (first band))))
    (is (every (lambda (rect) (member rect all :test #'equal)) band))))

(test block-node-caret-uses-first-line-metrics
  "块节点本身上的光标取块内第一行的度量，不是整块高度。

  目录在版面里是一整行：外层行盒的 ascent 等于块高，拿它画光标就会得到一根
  几乎和整个目录一样高的方块（用户 2026-12-02 报「光标在目录顶端时变得很长」）。"
  (let* ((document
           (eikonal.document:make-simple-document
            :nodes
            (list (eikonal.document:make-block
                   :toc
                   (loop for i below 6
                         append (append
                                 (when (plusp i)
                                   (list (eikonal.document:make-line-break)))
                                 (list (eikonal.document:make-text-run
                                        (format nil "entry ~d" i)))))
                   :attributes '(:depth 3))
                  (eikonal.document:make-text-run "tail"))))
         (layout (typeset-document document (make-fixed-metrics) :width 300))
         (block (nth-value 0 (layout-innermost-block-at-path layout #(0))))
         (first-line (first (vbox-children block))))
    ;; 前提：块确实比一行高，否则这条测不出「整块高」那个 bug。
    (is (> (box-height block)
           (* 2 (+ (box-height first-line) (box-depth first-line)))))
    ;; CM3：块路径不是光标位置；SET-CARET 会先折到第一个叶子缝隙，这里照做。
    (multiple-value-bind (x y ascent descent boundary-p)
        (test-caret layout
                    (or (eikonal.document:document-gap-next
                         document (eikonal.document:make-document-position 0 0))
                        (eikonal.document:make-document-position 0 0)))
      (declare (ignore x))
      (is (= (line-box-ascent first-line) ascent))
      (is (= (line-box-descent first-line) descent))
      (is (= (+ (line-box-y (aref (layout-lines layout) 0))
                (line-box-y first-line))
             y))
      (is (null boundary-p)))))

(test path-selection-covers-inline-object-boxes
  "带块版面的选区也要铺行内对象（公式/引用/图片）的底色，不能只铺文字盒。

  以前 `%PATH-SELECTION-RECTS` 只收 TEXT-BOX：.md/.eikon 这种块版面上选到公式时，
  文字有蓝色、公式位置留白；扁平版面本来就会铺对象盒，两边不一致。"
  (let* ((document
           (eikonal.document:make-simple-document
            :nodes (list (eikonal.document:make-text-run "a")
                         (eikonal.document:make-inline-object 42)
                         (eikonal.document:make-text-run "b"))))
         (layout (typeset-document document (make-fixed-metrics) :width 100))
         (line (aref (layout-lines layout) 0))
         (object (find-if-not #'text-box-p (line-box-boxes line)))
         (range (eikonal.document:make-document-range
                 (eikonal.document:make-document-position 0 0)
                 (eikonal.document:make-document-position 2 1))))
    (is (not (null object)))
    ;; 测试用的 TYPESET-NODE 方法不经过 %BOXES-FOR-NODES，补上对象路径。
    (setf (box-source object) #(1))
    (let ((rects (eikonal.typesetting::%path-selection-rects
                  layout
                  (eikonal.document:document-range-start range)
                  (eikonal.document:document-range-end range))))
      ;; 三段：文字 "a"、宽 10 的对象、"b"。
      (is (= 3 (length rects)) (format nil "rects=~s" rects))
      (is (= 1 (count-if (lambda (rect) (= 10.0 (third rect))) rects))
          (format nil "rects=~s" rects)))))

(test block-line-edge-path-at
  "块内视觉行首/尾回答路径位置，不折成块首。

2026-12-06 检查：LAYOUT-LINE-EDGE-AT 返回块内局部 node-index，GUI 拿它拼
顶层位置；块内 C-a/C-e 全部落到块首。路径版直接回答 TEXT-BOX-PATH。
"
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-text-run "before")
                                 (eikonal.document:make-block
                                  :quote
                                  (list (eikonal.document:make-text-run "abc")
                                        (eikonal.document:make-line-break)
                                        (eikonal.document:make-text-run "def")))
                                 (eikonal.document:make-text-run "after"))))
         (layout (typeset-document document (make-fixed-metrics) :width 300)))
    (flet ((edge (path offset edge)
             (multiple-value-list
              (layout-line-edge-path-at
               layout (eikonal.document:make-document-position-path path offset)
               edge))))
      ;; 第二折 "def" 的行首/行尾必须还是 #(1 2)，不是块首 #(1)。
      (is (equalp (list #(1 2) 0) (edge #(1 2) 1 :start)))
      (is (equalp (list #(1 2) 3) (edge #(1 2) 1 :end)))
      ;; 第一折也要按路径回答，而不是折成块起点。
      (is (equalp (list #(1 0) 0) (edge #(1 0) 1 :start)))
      (is (equalp (list #(1 0) 3) (edge #(1 0) 1 :end)))
      ;; 块内下一折行首：从 "abc" 行尾走到 "def" 行首。
      (is (equalp (list #(1 2) 0)
                  (multiple-value-list
                   (layout-line-next-row-start-path
                    layout
                    (eikonal.document:make-document-position-path #(1 0) 3)))))
      ;; 块末不能再给出下一折（不能跨出块，C-k 因此不会杀整块）。
      (is (null (nth-value 0
                           (layout-line-next-row-start-path
                            layout
                            (eikonal.document:make-document-position-path
                             #(1 2) 3))))))))

(test flat-line-edge-path-at
  "扁平文档的路径版行首/尾与老接口一致。"
  (let* ((document (eikonal.document:make-text-document "alpha beta"))
         (layout (typeset-document document (make-fixed-metrics) :width 200))
         (position (eikonal.document:make-document-position 0 3)))
    (is (equalp (list #(0) 0)
                (multiple-value-list
                 (layout-line-edge-path-at layout position :start))))
    (is (equalp (list #(0) 10)
                (multiple-value-list
                 (layout-line-edge-path-at layout position :end))))))

(test block-soft-wrap-boundary-prefers-next-line
  "块内长段落的软换行边界：默认画上一折行尾，PREFER-NEXT-LINE 画下一折行首。

PATH 索引以前 `NREVERSE` 之后没写回表，映射里是倒序（下一折在前）；默认侧于是
取到下一折、PREFER-NEXT-LINE 反倒取到上一折。块内上下移动、点击定侧都靠这两个值，
倒序会让光标在边界上「按下不动」或跳错折。
"
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-block
                                  :quote
                                  (list (eikonal.document:make-text-run
                                         "abcdefghij")))
                                 (eikonal.document:make-text-run "tail"))))
         (layout (typeset-document document (make-fixed-metrics) :width 60))
         (boundary nil))
    (loop for offset from 1 below 10
          for y-default = (nth-value 1 (test-path-caret layout #(0 0) offset))
          for y-next = (nth-value 1 (test-path-caret
                                     layout #(0 0) offset :prefer-next-line t))
          when (and y-default y-next (/= y-default y-next))
            do (setf boundary offset)
               (return))
    (is (not (null boundary)) "块内应当折行并找到边界")
    (when boundary
      (multiple-value-bind (x-default y-default ascent descent boundary-p)
          (test-path-caret layout #(0 0) boundary)
        (declare (ignore ascent descent))
        (is (not (null boundary-p)) "边界位置要报 BOUNDARY-P")
        (multiple-value-bind (x-next y-next ascent-next descent-next boundary-p-next)
            (test-path-caret layout #(0 0) boundary :prefer-next-line t)
          (declare (ignore ascent-next descent-next))
          (is (not (null boundary-p-next)))
          (is (< y-default y-next) "默认侧在上一折、下一侧在下一折")
          (is (> x-default x-next) "上一折行尾在右、下一折行首在左"))))))

(test path-hit-columns-at-box-edges
  "块内文字盒的像素 → 列：左沿是第 0 列，右沿是行尾之后（列 = 字符数）。

以前拿 `x` 和 `offsets[i]` 比：左沿永远不命中第 0 列（落到第 1 列），右沿/行尾
又夹在最后一个字上（COUNT-1）。块文档的点击/拖动因此整体偏右一格、行尾差一个字。
"
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-block
                                  :quote
                                  (list (eikonal.document:make-text-run
                                         "abcdef"))))))
         (layout (typeset-document document (make-fixed-metrics) :width 200)))
    (multiple-value-bind (left top ascent)
        (test-path-caret layout #(0 0) 0)
      (let ((y (+ top (/ ascent 2))))
        (flet ((hit (x) (multiple-value-list (test-path-at layout x y))))
          (is (equalp (list #(0 0) 0) (hit left))
              "点在左沿是第 0 列")
          (is (equalp (list #(0 0) 0) (hit (1+ left)))
              "点第一个字里仍是第 0 列")
          (multiple-value-bind (right right-y right-ascent)
              (test-path-caret layout #(0 0) 6)
            (declare (ignore right-y right-ascent))
            (is (equalp (list #(0 0) 6) (hit right))
                "点在右沿是行尾之后（列 = COUNT）")))))))
