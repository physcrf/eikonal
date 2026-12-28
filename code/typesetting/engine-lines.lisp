;;; 断行：CJK/拉丁边界、拆盒、贪心/最优断行。
;;; 盒模型见 BOX.LISP，入口见 ENGINE.LISP。
(cl:in-package #:eikonal.typesetting)

(defparameter *cjk-latin-spacing* 4.0
  "CJK 与拉丁字母/数字之间的间距（像素）；:CJK-SPACING T 时生效。")

(defun %latin-char-p (character)
  (and (not (%cjk-char-p character))
       (or (alpha-char-p character)
           (digit-char-p character))))

(defun %cjk-latin-boundary-p (left right)
  "LEFT 的末字符与 RIGHT 的首字符是不是 CJK <-> 拉丁/数字的边界。"
  (and (text-box-p left)
       (text-box-p right)
       (plusp (length (text-box-string left)))
       (plusp (length (text-box-string right)))
       (let ((a (char (text-box-string left)
                      (1- (length (text-box-string left)))))
             (b (char (text-box-string right) 0)))
         (or (and (%cjk-char-p a) (%latin-char-p b))
             (and (%latin-char-p a) (%cjk-char-p b))))))

(defun %split-cjk-latin-box (box)
  "把 text-box 按 CJK <-> 拉丁/数字边界切成若干盒（宽度按原 offsets）。"
  (let* ((string (text-box-string box))
         (offsets (text-box-offsets box))
         (length (length string))
         (start 0)
         (result '()))
    (labels ((emit (end)
               (when (< start end)
                 (let* ((base (aref offsets start))
                        (width (- (aref offsets end) base)))
                   (push (make-text-box
                          :string (subseq string start end)
                          :style (text-box-style box)
                          :context (text-box-context box)
                          :ink (text-box-ink box)
                          :width width
                          :height (box-height box)
                          :depth (box-depth box)
                          :rise (text-box-rise box)
                          :ascent (text-box-ascent box)
                          :descent (text-box-descent box)
                          :offsets (map 'vector (lambda (x) (- x base))
                                        (subseq offsets start (1+ end)))
                          :node-index (text-box-node-index box)
                          ;; D2：拆出来的每一段仍属于同一个块内路径；丢了它，
                          ;; 块文档的 caret/命中会退回根路径。
                          :path (text-box-path box)
                          :start (+ (text-box-start box) start)
                          :end (+ (text-box-start box) end))
                         result)))))
      (loop for index from 1 below length
            do (let ((a (char string (1- index)))
                     (b (char string index)))
                 (when (or (and (%cjk-char-p a) (%latin-char-p b))
                           (and (%latin-char-p a) (%cjk-char-p b)))
                   (emit index)
                   (setf start index))))
      (emit length))
    (nreverse result)))

(defun %insert-cjk-latin-spaces (boxes)
  "把 CJK/拉丁混排的 text-box 切开，并在 CJK <-> 拉丁/数字交界插零字符间距盒。"
  (let ((result '()))
    (flet ((add (piece)
             (when (and result (%cjk-latin-boundary-p (first result) piece))
               (push (make-text-box :string "" :width *cjk-latin-spacing*
                                    :offsets (vector 0.0))
                     result))
             (push piece result)))
      (dolist (box boxes)
        (if (and (text-box-p box) (plusp (length (text-box-string box))))
            (dolist (piece (%split-cjk-latin-box box))
              (add piece))
            (add box))))
    (nreverse result)))

(defun %boxes-for-nodes (nodes context &key (base-index 0) (base-path #()))
  "把一段节点排成盒。BASE-PATH 是这段节点的父路径：文字盒的路径 = 它 + 节点下标。"
  (let ((boxes '()))
    (loop for node in nodes
          for node-index from base-index
          do (case (doc:node-kind node)
               (:text
                (let ((path (concatenate 'vector base-path (vector node-index))))
                  (dolist (box (%text-boxes
                                node
                                (typeset-context-metrics context)
                                context
                                node-index
                                (and (typeset-context-boundaries context)
                                     (gethash node-index
                                              (typeset-context-boundaries context)))))
                    (setf (text-box-path box) path)
                    (push box boxes))))
               (:inline-object
                (let ((result (typeset-node node context)))
                  ;; TYPESET-NODE 可以返回一个盒，也可以返回一组断点单元盒（L5：
                  ;; 公式的子式断行）。每个盒都记同一个 document 节点下标与路径。
                  (dolist (box (if (listp result) result (list result)))
                    (setf (box-node-index box) node-index
                          (box-source box) (concatenate 'vector base-path
                                                        (vector node-index)))
                    (push box boxes))))
               (t
                (error "段落里出现 ~s 节点。" (doc:node-kind node)))))
    (let ((boxes (nreverse boxes)))
      (if (typeset-context-cjk-spacing context)
          (%insert-cjk-latin-spaces boxes)
          boxes))))

(defun %split-wide-text-box (box width metrics)
  "把超宽 text-box 按字符切到 WIDTH 内，返回盒列表。"
  (let ((string (text-box-string box))
        (results '()))
    (unless (plusp (length string))
      (return-from %split-wide-text-box (list box)))
    (let ((start 0)
          (current 0)
          (widths (text-box-offsets box)))
      (loop for index from 0 below (length string)
            for advance = (- (aref widths (1+ index)) (aref widths index))
            do (when (and (plusp current)
                          (> (+ current advance) width))
                 (let ((piece (%make-text-box
                               metrics (text-box-style box)
                               (+ (text-box-start box) start)
                               (+ (text-box-start box) index)
                               (subseq string start index)
                               (text-box-node-index box)
                               (text-box-context box))))
                   ;; D2：宽词按宽度切开时同样保留块内路径。
                   (setf (text-box-path piece) (text-box-path box))
                   (push piece results))
                 (setf start index current 0))
               (incf current advance))
      (when (< start (length string))
        (let ((piece (%make-text-box
                      metrics (text-box-style box)
                      (+ (text-box-start box) start)
                      (+ (text-box-start box) (length string))
                      (subseq string start)
                      (text-box-node-index box)
                      (text-box-context box))))
          (setf (text-box-path piece) (text-box-path box))
          (push piece results))))
    (nreverse results)))

(defun %box-node-index (box)
  (cond ((text-box-p box) (text-box-node-index box))
        ((minusp (box-node-index box)) 0)
        (t (box-node-index box))))

(defun %line-box (boxes &optional trailing)
  "把 BOXES 排成一行。TRAILING 是被裁掉的行尾空白盒（不占行宽，只给光标用）。"
  (let ((ascent 0.0)
        (descent 0.0)
        (width 0.0)
        (x 0.0)
        (requested-height nil))
    (dolist (box boxes)
      (setf (box-x box) x)
      (setf ascent (max ascent (box-height box))
            descent (max descent (box-depth box))
            width (+ width (box-width box)))
      (when (and (text-box-p box)
                 (getf (text-box-context box) :line-height))
        (setf requested-height (getf (text-box-context box) :line-height)))
      (incf x (box-width box)))
    ;; 代码块可按属性收窄行高：等宽字体的 ascent 常把整行吃满，同字号下比正文松。
    ;; 只收缩行盒（ascent 不超过 requested），不动正文行。
    (when (and requested-height (plusp requested-height))
      (setf ascent (min ascent requested-height)
            descent (min descent (max 0 (- requested-height ascent)))))
    ;; **整行只有空白**（输入框里只敲了空格）：盒一个不剩，高度得从空白盒取 ——
    ;; 否则这一行没有 ascent/descent，光标没有 y，画不出来。
    (when (and (null boxes) trailing)
      (dolist (box trailing)
        (setf ascent (max ascent (box-height box))
              descent (max descent (box-depth box)))))
    (make-line-box
     :boxes boxes
     :trailing trailing
     ;; 行路径取这一行第一个有路径的盒（块里的文字盒带完整路径）。
     :path (or (loop for box in (append boxes trailing)
                     for path = (and (typep box 'text-box) (text-box-path box))
                     when (and path (plusp (length path)))
                       return path)
               #())
     :width width
     :height (or requested-height (+ ascent descent))
     :ascent ascent
     :descent descent
     ;; 没有盒时归给**第一个行尾空白盒**那个节点；归 0 会把这一行算到第一条消息上，
     ;; 气泡跟着它一起长（见 %WHITESPACE-BOX-P 的注释）。
     :node-first (cond (boxes (%box-node-index (first boxes)))
                       (trailing (%box-node-index (first trailing)))
                       (t 0))
     :node-last (if boxes (%box-node-index (car (last boxes))) 0))))

(defun %whitespace-box-p (box)
  "盒子里只有**空格/制表符**才算「行尾空白」。

`#\Newline` 不算：换行是断行，不是尾巴上的空白。把它算进来时，一串「\n」会被当成
行尾空白裁掉塞进 TRAILING，而这一行没有别的盒 —— 行高就按那一串换行的高度算，
一行能长到几百像素（实测 651px），它还被算进第一条消息（`NODE-FIRST` 兜底 0），
用户气泡于是撑满整个界面（用户 2026-11-03 报的「蓝色气泡不停打换行」）。"
  (and (text-box-p box)
       (plusp (length (text-box-string box)))
       (every (lambda (character)
                (member character '(#\Space #\Tab)))
              (text-box-string box))))

(defun %trim-trailing-whitespace (boxes)
  "去掉行尾空白；同时把被去掉的那些**按原顺序**回答成第二个值（给光标用）。"
  (let ((reversed (nreverse boxes))
        (trailing '()))
    (loop while (and reversed (%whitespace-box-p (first reversed)))
          do (push (pop reversed) trailing))
    (values (nreverse reversed) trailing)))

(defparameter +cjk-no-line-start+
  "。、，．！？；：）〕］｝〉》」』】〙〗〟’”｠»"
  "CJK 收尾标点：不能出现在行首（避头点）。")

(defparameter +cjk-no-line-end+
  "（〔［｛〈《「『【〘〖〝‘“｟«"
  "CJK 起始标点：不能出现在行尾（避尾点）。")

(defun %text-box-first-char (box)
  (and (text-box-p box)
       (plusp (length (text-box-string box)))
       (char (text-box-string box) 0)))

(defun %text-box-last-char (box)
  (and (text-box-p box)
       (plusp (length (text-box-string box)))
       (char (text-box-string box) (1- (length (text-box-string box))))))

(defun %cjk-no-line-start-p (box)
  (let ((char (%text-box-first-char box)))
    (and char (find char +cjk-no-line-start+))))

(defun %cjk-no-line-end-p (box)
  (let ((char (%text-box-last-char box)))
    (and char (find char +cjk-no-line-end+))))

(defun %breakpoint-at (before after index count)
  "INDEX 处（BEFORE 与 AFTER 之间）能不能断行；纯谓词，不看整张表。"
  (cond
    ((or (zerop index) (= index count)) t)
    ;; 避头/避尾：收尾标点不能起行，起始标点不能收行（2026-11-16 审查 §3.6）。
    ((or (%cjk-no-line-end-p before)
         (%cjk-no-line-start-p after)) nil)
    ((or (%whitespace-box-p before) (%whitespace-box-p after)) t)
    ((or (%cjk-text-box-p before)
         (and (text-box-p after)
              (plusp (length (text-box-string after)))
              (%cjk-char-p (char (text-box-string after) 0)))) t)
    ((or (and before (not (text-box-p before)))
         (and after (not (text-box-p after)))) t)
    (t nil)))

(defun %break-opportunities (boxes)
  "BOXES 里所有能断行的位置（含 0 与 LENGTH，升序）。

这是断行机会的**唯一来源**：贪心（%WRAP-BOXES）与最优（%OPTIMAL-BREAK-LINES）都问它，
所以「哪里能断」只有一处规则，改规则不会两边漂。纯函数、不碰版面。

实现走向量 + 一次线性扫描：早先用 `NTH` 逐个问 `%BREAKPOINT-P`，长段落是 O(n²)
（800 条消息首次排版从 14ms 涨到 3.6s），这里不能再退回去。"
  (let* ((vector (coerce boxes 'vector))
         (count (length vector))
         (positions '()))
    (loop for index from 0 to count
          for before = (and (plusp index) (aref vector (1- index)))
          for after = (and (< index count) (aref vector index))
          when (%breakpoint-at before after index count)
            do (push index positions))
    (nreverse positions)))

(defun %breakpoint-p (boxes index)
  "boxes[0..index) 之后能不能断行（测试用的便捷版；内部走 %BREAKPOINT-AT）。"
  (let ((count (length boxes)))
    (%breakpoint-at (and (plusp index) (nth (1- index) boxes))
                    (and (< index count) (nth index boxes))
                    index count)))

(defun %newline-only-text-box-p (box)
  "BOX 是只含换行符的文本盒（它没有可见字形，但高度按换行数算）。"
  (and (text-box-p box)
       (plusp (length (text-box-string box)))
       (every (lambda (character)
                (member character '(#\Newline #\Return)))
              (text-box-string box))))

(defun %wrap-boxes (boxes width metrics &key first-indent)
  "贪心断行；单个 text-box 超宽时按字符拆。行首/行尾空白不进盒。

FIRST-INDENT 是首行缩进（像素）：第一行按 WIDTH - FIRST-INDENT 断行，续行仍按
WIDTH（LaTeX \\parindent 的排版语义）。

断行只在 `%BREAKPOINT-AT` 说是断点的地方发生（唯一规则）：溢出时若当前盒不是断点，
就退到**本行里最后一个断点**把尾巴挪到下一行；行内一个断点都没有时才让这一行宽出去
（一个长词/长代码行本来就没法断，宁可宽出去也不从词中间切）。

实现注意：这里**不预计算整张断点表**。800 条 × 1200 字的中文长会话里，断点表是
每次排版 O(盒数) 的额外分配与谓词调用，实测把首次排版从 ~1s 拖到 ~2s；改为按需问
`%BREAKPOINT-AT`（O(1)，只看相邻两个盒），只在真的溢出时才问。"
  ;; 纯换行的文本盒先摘掉：它们没有可见字形，但高度按换行数算（一个 5 换行的盒
  ;; 高 130px），而且会让 CURRENT-START 与实际盒数对不上（2026-11-05 实测
  ;; LIST-SUBSEQ 0 45 越界）。在进循环前摘掉，下标与盒数才一致。
  (let* ((boxes (remove-if #'%newline-only-text-box-p boxes))
         (lines '())
         (current '())
         (current-width 0.0)
         (current-start 0)
         (position 0)
         (vector (coerce boxes 'vector))
         (count (length boxes))
         ;; 首行缩进：只有**第一行**少用这么宽。第一行于是更早换行，续行仍占满
         ;; WIDTH —— 行盒自己不用再缩，几何与命中照旧。
         (first-width (if (and (numberp first-indent) (plusp first-indent))
                          (max 1.0 (- width first-indent))
                          width))
         (line-index 0))
    (labels ((box-at (index)
               (and (<= 0 index) (< index count) (aref vector index)))
             (breakable-p (index)
               (%breakpoint-at (box-at (1- index)) (box-at index) index count))
             (line-width ()
               (if (zerop line-index) first-width width))
             (emit (ordered)
               (multiple-value-bind (items trailing)
                   (%trim-trailing-whitespace ordered)
                 ;; 只剩行尾空白（整行就是空格）也要留一行：光标得有地方待。
                 (when (or items trailing)
                   (push (%line-box items trailing) lines)
                   (incf line-index))))
             (flush ()
               (emit (nreverse current))
               (setf current '() current-width 0.0))
             (flush-prefix (count)
               "把 CURRENT 最前面 COUNT 个盒单独成行，剩下的留在 CURRENT 里。"
               (let* ((ordered (nreverse current))
                      ;; 盒子被摘掉后 INDEX 与 CURRENT 的实际长度可能对不上；宁可
                      ;; 把这一行都 flush 掉，也不能让 SUBSEQ 越界把整段排版打崩。
                      (count (min count (length ordered)))
                      (head (subseq ordered 0 count))
                      (tail (subseq ordered count)))
                 (emit head)
                 (setf current (nreverse tail))
                 (setf current-width (loop for box in tail sum (box-width box)))
                 (incf current-start count)))
             (last-breakpoint-before (index)
               "本行里 INDEX 之前（不含）最后一个断点；没有给 NIL。"
               (loop for candidate downfrom (1- index) to (1+ current-start)
                     when (and (>= candidate 0) (breakable-p candidate))
                       return candidate))
             (add (box index)
               ;; 纯换行的文本盒：输入已经在外面摘掉了；这里只防按字符拆出来的碎片
               ;; 恰好全是换行。丢掉它，同时把行首指针往前挪，别让 CURRENT-START
               ;; 停在已经不在 CURRENT 里的下标上。
               (when (%newline-only-text-box-p box)
                 (when (null current)
                   (setf current-start (1+ index)))
                 (return-from add nil))
               (cond ;; 行首空白只在**换行之后**丢掉（那个空格属于上一行的行尾）；
                     ;; 段落的第一行要留着 —— 输入框里开头敲的空格得看得见、光标也得跟着走
                     ;; （用户 2026-11-02 报「最开始就输入空格光标不动」）。
                     ((and (null current) (%whitespace-box-p box) lines)
                      ;; 行首空白丢掉；当前行是空的，起点跟着往前走。
                      (setf current-start (1+ index))
                      nil)
                     ((and (> (box-width box) (line-width))
                           (not (text-box-p box)))
                      ;; 对象宽于整行：独占一行，不拆对象。
                      (flush)
                      (setf current-start index)
                      (push box current)
                      (flush))
                     ((and (> (box-width box) (line-width))
                           (text-box-p box)
                           (= 1 (length (text-box-string box))))
                      ;; 单个字符比整行还宽（极窄的表格列/窗口）：它已经是不可再拆的
                      ;; 最小单位。独占一行、允许溢出；再走 SPLIT-WIDE-TEXT-BOX 会把
                      ;; 同一个单字盒无限拆下去（2026-11-16 GUI 审查 §3.4 实测爆栈）。
                      (flush)
                      (setf current-start index)
                      (push box current)
                      (flush))
                     ((> (box-width box) (line-width))
                      (let ((line-w (line-width)))
                        (flush)
                        (setf current-start index)
                        (dolist (piece (%split-wide-text-box box line-w metrics))
                          ;; 拆开的是**同一个超宽盒**，碎片之间当然可以断。
                          (add piece index))))
                     ((and current
                           (> (+ current-width (box-width box)) (line-width)))
                      (cond
                        ((breakable-p index)
                         (flush)
                         (setf current-start index)
                         (unless (%whitespace-box-p box)
                           (push box current)
                           (incf current-width (box-width box))))
                        (t
                         (let ((breakpoint (last-breakpoint-before index)))
                           (if breakpoint
                               ;; 退到本行最后一个断点：行被截短，词的尾巴挪到下一行。
                               (progn
                                 (flush-prefix (- breakpoint current-start))
                                 (setf current-start breakpoint)
                                 (unless (%whitespace-box-p box)
                                   (push box current)
                                   (incf current-width (box-width box))))
                               ;; 整行没有一个断点：宽出去，不从词中间切。
                               (progn
                                 (push box current)
                                 (incf current-width (box-width box))))))))
                     (t
                      (push box current)
                      (incf current-width (box-width box))))))
      (dolist (box boxes)
        (add box position)
        (incf position))
      (flush))
    (nreverse lines)))

(defun %cjk-text-box-p (box)
  (and (text-box-p box)
       (plusp (length (text-box-string box)))
       (%cjk-char-p (char (text-box-string box)
                          (1- (length (text-box-string box)))))))

(defun %trimmed-slack (boxes start end width)
  "从 START 到 END 的行：去掉首尾空白后的内容宽与余量。"
  (let ((first start)
        (last end))
    (loop while (and (< first last) (%whitespace-box-p (nth first boxes)))
          do (incf first))
    (loop while (and (< first last) (%whitespace-box-p (nth (1- last) boxes)))
          do (decf last))
    (let ((used (loop for index from first below last
                      sum (box-width (nth index boxes)))))
      (values (- width used) first last))))

(defun %optimal-break-lines (boxes width metrics &key first-indent)
  "Knuth-Plass 风格断行：在合法断点里最小化行尾余量的平方和。

FIRST-INDENT 同 %WRAP-BOXES：首行可用宽是 WIDTH - FIRST-INDENT，续行是 WIDTH。
只处理左对齐（ragging）的坏度；两端对齐/连字符以后再说。盒数或断点太多时
退回贪心（%WRAP-BOXES），避免 O(n²) 的 DP 拖慢长段落。"
  (let* ((breakpoints (%break-opportunities boxes))
         (positions (coerce breakpoints 'vector))
         (node-count (length positions)))
    (if (or (> node-count 1500)
            (some (lambda (box) (> (box-width box) width)) boxes))
        (%wrap-boxes boxes width metrics :first-indent first-indent)
        ;; D8：把「去掉首尾空白后的宽度」做成 O(1) 查询。旧实现对每个 (a,b)
        ;; 都走 %TRIMMED-SLACK，里面用 NTH 扫整段；DP 本身 O(n²) 次调用，
        ;; 合起来是 O(n³)。这里预先算好三张表：
        ;;   PREFIX[i]     前 i 个盒的总宽；
        ;;   NEXT-CONTENT  i 之后（含）第一个非空白的下标；
        ;;   LAST-CONTENT  i 之前（含）最后一个非空白的下标。
        ;; 于是同一段的是否能放下只做两次数组读。
        (let* ((count (length boxes))
               (box-vector (coerce boxes 'vector))
               (prefix (make-array (1+ count) :initial-element 0.0))
               (next-content (make-array (1+ count) :initial-element count))
               (last-content (make-array count :initial-element -1)))
          (loop for index below count
                for box = (aref box-vector index)
                do (setf (aref prefix (1+ index))
                         (+ (aref prefix index) (box-width box))))
          (loop for index from (1- count) downto 0
                do (setf (aref next-content index)
                         (if (%whitespace-box-p (aref box-vector index))
                             (aref next-content (1+ index))
                             index)))
          (loop for index below count
                do (setf (aref last-content index)
                         (if (%whitespace-box-p (aref box-vector index))
                             (if (zerop index) -1 (aref last-content (1- index)))
                             index)))
          (labels ((trimmed (start end)
                     ;; 首行缩进只作用在从 0 开始的第一行；START > 0 是续行。
                     (let* ((line-width (if (and (zerop start)
                                                 (numberp first-indent)
                                                 (plusp first-indent))
                                            (max 1.0 (- width first-indent))
                                            width))
                            (first (aref next-content start))
                            (last (if (>= first end)
                                      0
                                      (1+ (aref last-content (1- end))))))
                       (if (or (>= first end) (<= last first))
                           (values line-width first first)
                           (values (- line-width (- (aref prefix last)
                                                    (aref prefix first)))
                                   first last)))))
            (let ((best (make-array node-count
                                    :initial-element most-positive-double-float))
                  (previous (make-array node-count :initial-element nil)))
              (setf (aref best 0) 0.0)
              (loop for b from 1 below node-count
                    for end = (aref positions b)
                    do (loop for a below b
                             for start = (aref positions a)
                             when (< (aref best a) most-positive-double-float)
                               do (multiple-value-bind (slack first last)
                                      (trimmed start end)
                                    (when (and (>= slack 0) (< first last))
                                      (let ((cost (+ (aref best a)
                                                     (* slack slack))))
                                        (when (< cost (aref best b))
                                          (setf (aref best b) cost
                                                (aref previous b) a)))))))
              (let ((lines '())
                    (index (1- node-count)))
                (loop while (and (> index 0) (aref previous index))
                      do (let* ((a (aref previous index))
                                (start (aref positions a))
                                (end (aref positions index)))
                           (multiple-value-bind (slack first last)
                               (trimmed start end)
                             (declare (ignore slack))
                             (push (%line-box (subseq boxes first last)
                                              (subseq boxes last end))
                                   lines))
                           (setf index a)))
                (or lines (%wrap-boxes boxes width metrics
                                       :first-indent first-indent)))))))))
