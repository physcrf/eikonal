;;;; 布局查询。所有查询不调用度量接口；盒子已经带几何。
(cl:in-package #:eikonal.typesetting)

(defun %line-at-index (layout index)
  (let ((lines (layout-lines layout)))
    (and (<= 0 index (1- (length lines))) (aref lines index))))

(defun %line-index-at-y (layout y)
  "最后一个 top <= Y 的行号；没有返回 NIL。"
  (let ((index (layout-index layout)))
    (when (plusp (length index))
      (let ((low 0) (high (1- (length index))))
        (loop while (< low high)
              do (let ((mid (floor (+ low high 1) 2)))
                   (if (<= (aref index mid) y)
                       (setf low mid)
                       (setf high (1- mid)))))
        (and (<= (aref index low) y) low)))))

(defun layout-line-at-y (layout y)
  "Y 像素落在哪一行；返回线盒或 NIL。

两行之间的**行距**（LEADING，见 ENGINE-DOCUMENT 的 *LINE-LEADING-RATIO*）算下面
那一行：它视觉上是下一行的上边距，点在那里就落到下一行。2026-11-26 加行距之后，
14px 的行高 + 3px 行距让 15px 落在两行之间，以前那里谁都不算，光标会停住不动。
最后一行下方的空白仍然返回 NIL —— 那里不是文字，交给调用方按文末处理。"
  (let* ((line-index (layout-page-line-index layout))
         (index (line-index-line-number-at-y line-index y)))
    (when index
      (let ((line (line-index-line line-index index)))
        (if (< y (+ (line-box-y line) (line-box-height line)))
            line
            (let ((next (1+ index)))
              (and (< next (line-index-count line-index))
                   (line-index-line line-index next))))))))

(defun layout-boxes-in (layout y0 y1)
  "与 [Y0,Y1) 相交的盒，按行序返回。二分到第一行，再取连续区间。"
  (let ((result '())
        (index (layout-page-line-index layout)))
    (multiple-value-bind (start end) (line-index-range-in-y index y0 y1)
      (loop for i from start below end
            for line = (line-index-line index i)
            do (ensure-line-boxes layout line)
               (dolist (box (line-box-boxes line))
                 (push box result))))
    (nreverse result)))

(defun %line-range-for-node (layout node-index)
  "节点 NODE-INDEX 可能落在的行号区间 (start . end)，end 不含。"
  (let ((lines (layout-lines layout)))
    (when (plusp (length lines))
      (let ((low 0) (high (length lines)))
        (loop while (< low high)
              do (let ((mid (floor (+ low high) 2)))
                   (if (<= (line-box-node-first (aref lines mid)) node-index)
                       (setf low (1+ mid))
                       (setf high mid))))
        (let ((last (max 0 (1- low))))
          ;; 往回找到第一个可能覆盖该节点的行（同节点的折行）。
          (loop while (and (plusp last)
                           (>= (line-box-node-last (aref lines (1- last)))
                               node-index))
                do (decf last))
          (let ((first last))
            (loop while (and (< last (length lines))
                             (<= (line-box-node-first (aref lines last))
                                 node-index))
                  do (incf last))
            (cons first last)))))))

(defun %line-starting-at-or-before (layout node-index)
  "最后一个 `line-box-node-first <= NODE-INDEX` 的行；没有给 NIL。

LINE-BREAK 节点和篇末（下标 = 节点数）不在任何盒里，光标兜底要的是「它之前最后
一行」；二分即可，不必从第一行扫。"
  (let ((lines (layout-lines layout)))
    (when (plusp (length lines))
      (let ((low 0) (high (length lines)))
        (loop while (< low high)
              do (let ((mid (floor (+ low high) 2)))
                   (if (<= (line-box-node-first (aref lines mid)) node-index)
                       (setf low (1+ mid))
                       (setf high mid))))
        (when (plusp low)
          (aref lines (1- low)))))))

(defun layout-line-range-for-node (layout node-index)
  "节点 NODE-INDEX 可能落在的行号区间 (START . END)，END 不含；没有给 NIL。

给按节点找光标格/盒的调用方用：不必每次重画都从头扫 LAYOUT-LINES。"
  (%line-range-for-node layout node-index))

(defun %trailing-caret-x (line node-index offset)
  "光标落在**被裁掉的行尾空白**里时回答 (values X T)，否则 (values NIL NIL)。

X 从行尾算起，逐盒往右加；落在某个空白盒里就按它的 offsets 算偏移。行尾是
`BOX-X + BOX-WIDTH`，**不是** `BOX-WIDTH`：聊天的用户消息整段右对齐（见
`%SHIFT-LINE-X`），只拿行宽会把行尾空白里的光标画到行首去。"
  (let ((cursor-x (+ (box-x line) (box-width line))))
    (dolist (box (line-box-trailing line))
      (when (and (text-box-p box)
                 (= (text-box-node-index box) node-index)
                 (<= (text-box-start box) offset)
                 (<= offset (text-box-end box)))
        (let* ((relative (- offset (text-box-start box)))
               (offsets (text-box-offsets box)))
          (return-from %trailing-caret-x
            (values (+ cursor-x
                       (cond ((< relative (1- (length offsets)))
                              (aref offsets relative))
                             ((= relative (1- (length offsets)))
                              (box-width box))
                             (t 0.0)))
                    t))))
      (incf cursor-x (box-width box)))
    (values nil nil)))

(defun %block-line-geometry (box &optional (edge :first))
  "块盒 BOX 第一行（EDGE `:LAST` 时最后一行）的 (values DX DY ASCENT DESCENT RIGHT)，
相对 BOX 左上角。

  **光标停在块节点本身时不要用外层行的度量**：目录/代码卡在版面里占一整行，
  外层行盒的 ascent 就是整块的高度，画出来是一根几乎和整块一样高的光标
  （用户 2026-12-02 报「光标在目录顶端时变得很长」）。往下走到块里第一个行盒，
  取那一行的行度量；DX 指到该行第一个**真文字**盒的左缘（生成的行首前缀不算，
  见 `TEXT-BOX-LINE-PREFIX-P`）。

  块**末尾**的位置（列表项文字末尾按右键走到的那个位置）要用最后一行：外层行盒同样
  是整块高，而光标的 Y 也该落在最后一行上，不能顶到整条列表项的最上面（用户
  2026-12-09 报「对话框里那三点，光标到最右边会变得很高，把每行当作整体」）。

  RIGHT 是那一行**自己**的右缘（相对 BOX 左上角）。别拿外层行盒的 `BOX-X + BOX-WIDTH`
  代替：外层行盒整块宽（列表项/代码卡铺满版面），光标和「上下移动记住的列」都会被甩到
  版面右边缘（用户 2026-12-09：「从下方按上会跳到右边缘」）。"
  (labels ((pick (children)
             (if (eq edge :last) (car (last children)) (first children)))
           (walk (box dx dy)
             (typecase box
               (line-box
                ;; 行里第一个**真内容**盒：文字盒或行内对象盒都算。只有一条公式的
                ;; 标题没有文字盒，只认文字盒的话 DX 会退回 0，光标就被画到节号
                ;; **左边**（用户 2026-12-10 报「现在又只能到最左边了，2.1 左边」）。
                (let ((content (find-if (lambda (child)
                                          (not (and (text-box-p child)
                                                    (text-box-line-prefix-p child))))
                                        (line-box-boxes box))))
                  (values (+ dx (if content (box-x content) 0.0))
                          dy
                          (line-box-ascent box)
                          (line-box-descent box)
                          (+ dx (box-x box) (box-width box)))))
               (block-box
                (let ((child (pick (vbox-children box))))
                  (cond ((null child)
                         (values dx dy (box-height box) (box-depth box) nil))
                        ((typep child 'line-box)
                         (walk child
                               (+ dx (box-x child))
                               (+ dy (line-box-y child))))
                        (t
                         (walk child
                               (+ dx (box-x child))
                               (+ dy (block-box-y child)))))))
               (t (values dx dy (box-height box) (box-depth box) nil)))))
    (walk box 0.0 0.0)))

(defun %block-first-line-geometry (box)
  "见 `%BLOCK-LINE-GEOMETRY`。"
  (%block-line-geometry box :first))

(defun layout-caret (layout position &key prefer-next-line)
  "节点位置 -> (values x y ascent descent boundary-p)；找不到返回 NIL。

**节点下标可以等于节点数**（文档末尾；BUFFER-DOCUMENT-POSITION 就是这么表示行尾的）。
这种位置、以及 LINE-BREAK 节点上的位置不在任何 text-box 里，按「前一行/最后一行的
行尾」回答：行尾位置 = 行尾像素，y/ascent/descent 取那一行。没有这个兜底，`abc` 打
完字后光标没有像素位置（NIL）、也画不出来；空文档仍然返回 NIL（由 surface 用字体
度量兜底）。

X 取盒自己的 `BOX-X`，**不**从 0 累加盒宽：聊天的用户消息整段右对齐（`%SHIFT-LINE-X`
改的就是 BOX-X），累加出来的 x 是 0 —— 光标被画到行首那片空白里，方块还带着正文那个
字，看上去就是「光标滑过气泡左边时闪出重复的输入内容」（用户 2026-11-03 报）。同一个
x 也决定上下移动时的目标列，错位会连带把光标带到别的行首。

**软换行边界**：offset 正好是上一行行尾、又是下一行行首时，一个位置有两个画法。
默认取上一行行尾（返回第 5 值 T 告诉调用方这是边界）；`PREFER-NEXT-LINE` 为真则改取
下一行行首。surface 用这个让光标在两侧之间走，而不是直接跳过句号（用户 2026-11-04 报
「在句尾按右键无反应，再按一次直接越过」）。"
  (let ((node-index (doc:document-position-index position))
        (offset (doc:document-position-offset position))
        (found-line nil)
        (found-x nil)
        (found-line-index nil)
        (found-in-box-p nil)
        ;; 块节点上的光标：Y 与行度量取块里第一行，不用外层（整块高）的行盒。
        (found-y nil)
        (found-ascent nil)
        (found-descent nil)
        (boundary-p nil))
    (let ((range (%line-range-for-node layout node-index)))
      (when range
        (loop for i from (car range) below (cdr range)
              for line = (aref (layout-lines layout) i)
              do (ensure-line-boxes layout line)
                 (dolist (box (line-box-boxes line))
                   (when (and (null found-line)
                              (= (%box-node-index box) node-index))
                     (cond
                       ((text-box-p box)
                        (when (and (<= (text-box-start box) offset)
                                   (<= offset (text-box-end box)))
                          (let* ((relative (- offset (text-box-start box)))
                                 (offsets (text-box-offsets box))
                                 (dx (cond ((< relative (1- (length offsets)))
                                            (aref offsets relative))
                                           ((= relative (1- (length offsets)))
                                            (box-width box))
                                           (t 0.0))))
                            (setf found-line line
                                  found-x (+ (box-x box) dx)
                                  found-line-index i
                                  found-in-box-p t))))
                       ((zerop offset)
                        (setf found-line line
                              found-x (box-x box)
                              found-line-index i
                              found-in-box-p t)
                        (when (typep box 'block-box)
                          (multiple-value-bind (dx dy ascent descent)
                              (%block-first-line-geometry box)
                            (setf found-x (+ (box-x box) dx)
                                  found-y (+ (line-box-y line) dy)
                                  found-ascent ascent
                                  found-descent descent)))))))))
    ;; 兜底：LINE-BREAK 上的位置 / 文档末尾（下标 = 节点数）不在任何盒里。
    ;; 取**节点区间覆盖到它之前**的最后一行，光标放在那一行的行尾；二分，不全文扫。
    ;;
    ;; **行尾空白也要算宽度**：断行时行尾空白被裁掉（行宽不算它），可是在编辑器里
    ;; 敲一个空格光标就该往右走一格 —— 少了这一步，行尾敲空格光标纹丝不动，要等
    ;; 下一个字进来才「跳」过去（用户 2026-11-02 报）。
    (unless found-line
      (let ((line (%line-starting-at-or-before layout node-index)))
        (when line
          (multiple-value-bind (x trailing-p)
              (%trailing-caret-x line node-index offset)
            (setf found-line line
                  found-x (if trailing-p
                              x
                              (+ (box-x line) (box-width line))))
            (let ((host (find-if (lambda (box) (typep box 'block-box))
                                 (line-box-boxes line))))
              ;; 这一行是**装整块**的外层行盒（列表项 / 代码卡占一整行）：它的
              ;; ascent 就是整块高，直接用会画出一根和整条列表项一样高的光标
              ;; （用户 2026-12-09 报「对话框里那三点，光标到最右边会变得很高」）；
              ;; 它的 BOX-X + BOX-WIDTH 又是整块宽，会让光标和上下移动记住的列一起
              ;; 贴到版面右边缘（同一天：「从下方按上会跳到右边缘」）。
              ;;
              ;; 块里的**哪一行**取决于偏移：偏移 0 是块的开头，取第一行、X 取那一行
              ;; 第一个真文字的左缘；块末尾（偏移大于 0）取最后一行、X 取那一行的右缘。
              ;; 以前一律按块末尾算，于是标题里只有一条公式时偏移 0 也被画到公式
              ;; **右边**，光标进不去公式左边（用户 2026-12-10 报「只能在 G 的右边」）。
              (let ((at-start (and host (zerop offset) (not trailing-p))))
                (multiple-value-bind (dx dy ascent descent right)
                    (if host
                        (%block-line-geometry host (if at-start :first :last))
                        (values 0.0 0.0 (line-box-ascent line)
                                (line-box-descent line) nil))
                  (setf found-y (+ (line-box-y line) dy)
                        found-ascent ascent
                        found-descent descent)
                  (cond (at-start
                         (setf found-x (+ (box-x host) dx)))
                        ((and host right (not trailing-p))
                         (setf found-x (+ (box-x host) right)))))))))))
    ;; 边界：同一节点下一行的第一个盒正好从 OFFSET 开始。只查紧邻的下一行 —— 一个
    ;; 位置最多同时属于两行，多查没有意义。
    (when (and found-in-box-p found-line-index)
      (let* ((lines (layout-lines layout))
             (next-index (1+ found-line-index))
             (next-line (and (< next-index (length lines))
                             (aref lines next-index))))
        (when next-line
          (dolist (box (line-box-boxes next-line))
            (when (and (text-box-p box)
                       (= (%box-node-index box) node-index)
                       (= (text-box-start box) offset))
              (setf boundary-p t)
              (when prefer-next-line
                (setf found-line next-line
                      found-x (box-x box)
                      found-y nil
                      found-ascent nil
                      found-descent nil))))))))
    (when found-line
      (values found-x
              (or found-y (line-box-y found-line))
              (or found-ascent (line-box-ascent found-line))
              (or found-descent (line-box-descent found-line))
              boundary-p))))

(defun %line-content-boxes (line)
  "LINE 里真正属于文档节点的盒；丢掉公式编号之类的合成盒。

`%MAKE-EQUATION-NUMBER-BOX` 造的盒 node-index 是 -1、路径为空：它挂在页边，不是正文的
位置。行尾问「最后一个可见字符之后」时必须跳过它 —— 否则带编号的公式行会算出
(-1 3) 这种非法位置，C-e 原地不动（用户 2026-11-29 检查数学环境光标移动时抓到）。
"
  (remove-if (lambda (box)
               (minusp (if (text-box-p box)
                           (text-box-node-index box)
                           (box-node-index box))))
             (line-box-boxes line)))

(defun layout-line-edge-at (layout position edge &key prefer-next-line)
  "POSITION 所在**视觉行**的行首/行尾，返回 (values node-index offset)。

EDGE 是 :START 或 :END。软换行只在排版层：这里只回答「这一视觉行的两端对应哪个
document 位置」，不动 document 的位置语义。

行首取这一行第一个盒的起点；行尾取最后一个**文字盒**的 END（行尾被裁掉的空白不算，
光标停在最后一个可见字符之后）。整行只有行内对象时，行尾取对象之后的位置。
LINE-BREAK 节点上的位置由 LAYOUT-CARET 折到前一行行尾（见它的注释），所以行尾落在
硬换行上时仍然给出「最后一个可见字符之后」。
"
  (multiple-value-bind (x y)
      (layout-caret layout position :prefer-next-line prefer-next-line)
    (declare (ignore x))
    (let ((line (and y (layout-line-at-y layout y))))
      (when line
        (let* ((boxes (progn (ensure-line-boxes layout line)
                            (line-box-boxes line)))
               ;; 编号盒在页边，不算正文位置（见 %LINE-CONTENT-BOXES）。
               (content (and boxes (%line-content-boxes line))))
          (ecase edge
            (:start
             (cond ((null content) (values (line-box-node-first line) 0))
                   ((text-box-p (first content))
                    (values (text-box-node-index (first content))
                            (text-box-start (first content))))
                   (t (values (%box-node-index (first content)) 0))))
            (:end
             (cond ((null content) (values (line-box-node-first line) 0))
                   ((text-box-p (car (last content)))
                    (values (text-box-node-index (car (last content)))
                            (text-box-end (car (last content)))))
                   (t (values (1+ (%box-node-index (car (last content)))) 0))))))))))

(defun layout-line-next-row-start (layout position &key prefer-next-line)
  "POSITION 所在视觉行的**下一折**行首，返回 (values node-index offset)；没有下一折给 NIL。

给 C-k 用：光标停在一折的行尾时，下一折的行首与它之间只隔着被裁掉的软换行空白；
删掉这一段就是「把这一折与下一折接上」，与 Emacs 在行尾 C-k 删换行等价。
"
  (multiple-value-bind (x y)
      (layout-caret layout position :prefer-next-line prefer-next-line)
    (declare (ignore x))
    (let* ((line (and y (layout-line-at-y layout y)))
           (index (and line (%line-index-at-y layout y)))
           (lines (layout-lines layout)))
      (when (and index (< (1+ index) (length lines)))
        (let* ((next (aref lines (1+ index)))
               (box (first (line-box-boxes next))))
          (cond ((null box) (values (line-box-node-first next) 0))
                ((text-box-p box)
                 (values (text-box-node-index box) (text-box-start box)))
                (t (values (%box-node-index box) 0))))))))

(defun layout-position-at (layout x y)
  "像素 -> (values node-index offset)；对象框回答对象节点、偏移 0。

X 与盒的 `BOX-X` 比，不按盒宽从 0 累加：右对齐的行（聊天用户气泡）盒被整体挪到右边，
累加出来的命中区留在行首 —— 点在气泡上没反应，点左边空白反而落进正文（同一个
2026-11-03 的 bug，光标和鼠标一起错）。

生成的行首前缀（节号、圆点）不是文档位置：跳过它；X 落在前缀里时回答这一行第一个
真文字的起点（「点在节号上 = 光标停在标题开头」），而不是 NIL。"
  (let ((line (layout-line-at-y layout y)))
    (when line
      (ensure-line-boxes layout line)
      (let ((first-text (find-if (lambda (box)
                                   (and (text-box-p box)
                                        (not (text-box-line-prefix-p box))))
                                 (line-box-boxes line)))
            (prefix (find-if #'text-box-line-prefix-p (line-box-boxes line))))
        (multiple-value-bind (index offset)
            (dolist (box (line-box-boxes line))
              (unless (text-box-line-prefix-p box)
                (when (<= (box-x box) x (+ (box-x box) (box-width box)))
                  (return
                    (if (text-box-p box)
                        (let* ((offsets (text-box-offsets box))
                               (relative (- x (box-x box)))
                               (position 0))
                          (loop for i below (1- (length offsets))
                                while (<= (aref offsets (1+ i)) relative)
                                do (setf position (1+ i)))
                          (values (text-box-node-index box)
                                  (+ (text-box-start box) position)))
                        ;; 块盒的 NODE-INDEX 是 -1（块用自己的路径），扁平命中要用
                        ;; 路径头那一位 —— 否则整行是一个块时（列表项/代码卡/只有一条
                        ;; 公式的标题）点上去回答节点 0（用户 2026-12-10 报「$G$ 那个
                        ;; 标题光标进不去」）。
                        (let ((path (and (block-box-p box)
                                         (block-box-path box))))
                          (values (if (and path (= (length path) 1))
                                      (aref path 0)
                                      (%box-node-index box))
                                  0)))))))
          (if index
              (values index offset)
              (multiple-value-bind (path path-offset)
                  (layout-path-at layout x y)
                (cond
                  ;; 这一行整行就是一个块（标题/列表项/代码卡占一整行，行里只有一个块盒）：
                  ;; 扁平命中扫不到盒里的文字，于是回答 NIL，上下移动会**跳过**这一行
                  ;; （用户 2026-12-10 报「$G$ 那个标题光标进不去」，从下一行按 ↑ 直接
                  ;; 落到上一个标题里）。块路径只有一层时它就是扁平下标，照抄即可。
                  ((and path (= (length path) 1)
                        ;; 点在行内容**左边**的空白里（右对齐的气泡、缩进行）仍然回答
                        ;; NIL：那是「不在这一行」，由 NEAR 版本自己夹（用户 2026-11-03）。
                        (>= x (reduce #'min (line-box-boxes line) :key #'box-x)))
                   (values (aref path 0) path-offset))
                  ;; 点在前缀上：落到这一行第一个真文字的起点。只对真有前缀的行这样做 ——
                  ;; 右对齐/缩进行左边那片空白不在任何盒里，回答 NIL（由 near 版本夹）。
                  ((and prefix first-text
                        (<= (box-x prefix) x)
                        (< x (box-x first-text)))
                   (values (text-box-node-index first-text)
                           (text-box-start first-text)))))))))))

(defun %selection-x-range (box start-index start-offset end-index end-offset)
  "BOX 与选区重叠时返回 (values x0 x1)，否则 NIL。

文字盒按 TEXT-BOX-OFFSETS 截到字符边界；对象盒整块选中。这样选一个词里的两个字
只高亮两个字，不是整词。"
  (let ((index (%box-node-index box)))
    (cond
      ((and (text-box-p box)
            (>= index start-index)
            (<= index end-index))
       (let* ((box-start (text-box-start box))
              (box-end (text-box-end box))
              (from (if (= index start-index)
                        (max box-start (min start-offset box-end))
                        box-start))
              (to (if (= index end-index)
                      (min box-end (max end-offset box-start))
                      box-end)))
         (when (< from to)
           (let* ((offsets (text-box-offsets box))
                  (first (- from box-start))
                  (last (- to box-start)))
             (when (and (>= first 0)
                        (< last (length offsets)))
               (values (+ (box-x box) (aref offsets first))
                       (+ (box-x box) (aref offsets last))))))))
      ((and (not (text-box-p box))
            (>= index start-index)
            (<= index end-index))
       (values (box-x box) (+ (box-x box) (box-width box)))))))

(defun layout-selection-rects (layout range &key y-min y-max)
  "选区的矩形列表 (x y width height)；跨行按行拆，行内按盒/字符边界截。

带块版面（树文档/eikon 页）走 `%PATH-SELECTION-RECTS`：扁平下标只指到顶层块，
块里的选区画不出来（UD1 4.1 前置）。扁平版面仍走原来的按行算法。

Y-MIN/Y-MAX 非空时只收纵向与这一段相交的矩形（版面坐标）。局部重画/大选区时
按可见带过滤，避免每键都全量构造——用户 2026-11-30 报选区操作尤其卡。
"
  (when (layout-has-block-boxes-p layout)
    (return-from layout-selection-rects
      (%path-selection-rects layout
                             (doc:document-range-start range)
                             (doc:document-range-end range)
                             :y-min y-min :y-max y-max)))
  (let* ((start (doc:document-range-start range))
         (end (doc:document-range-end range))
         (start-index (doc:document-position-index start))
         (end-index (doc:document-position-index end))
         (start-offset (doc:document-position-offset start))
         (end-offset (doc:document-position-offset end))
         (rects '()))
    (loop for line across (layout-lines layout)
          do (let* ((line-start (line-box-node-first line))
                    (line-end (line-box-node-last line)))
               (when (and (<= line-start end-index)
                          (>= line-end start-index)
                          (or (null y-min) (<= (line-box-y line) y-max))
                          (or (null y-max)
                              (>= (+ (line-box-y line)
                                     (line-box-height line))
                                  y-min)))
                 (dolist (box (line-box-boxes line))
                   (multiple-value-bind (x0 x1)
                       (%selection-x-range box start-index start-offset
                                          end-index end-offset)
                     (when (and x0 (> x1 x0))
                       (push (list x0 (line-box-y line)
                                   (- x1 x0)
                                   (line-box-height line))
                             rects)))))))
    (nreverse rects)))
