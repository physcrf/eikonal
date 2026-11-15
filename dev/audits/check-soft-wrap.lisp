;;; 审计：软换行在排版层，不在 document（Q1-C1 第一切片）。
;;;
;;;   sbcl --non-interactive --load check-soft-wrap.lisp
;;;
;;; 回答什么问题
;;; ------------
;;; 「一行 = 一个节点」是 document 的永久边界（document-contract.md §6）；「这一行在
;;; 窗口里折成几行」必须由排版层算。这个审计锁住三件事：
;;;
;;;   * document 不被软换行污染：长行仍是一个 TEXT-RUN 节点，节点数只跟硬换行有关；
;;;   * 排版真的在断行机会处断：西文按空格、CJK 按字，视觉行宽不超过给定宽度；
;;;   * 回退开关成对存在：`*SOFT-WRAP-P*` NIL（排版不软换行）与 line view 的行数
;;;     逐行一致；切换开关不会拿到旧缓存。
;;;
;;; 设计见 documentation/soft-wrap.md；这里只验**行为**，不验实现方式。
;;;
;;; 哪条断言曾在哪个 bug 上红过
;;; ----------------------------
;;;   * 「光标跨软断点两侧都有位置」对应 2026-11-04 用户报的「句尾按右键无反应，
;;;     再按一次直接越过」——`layout-caret` 的 boundary-p / prefer-next-line 就是
;;;     为它加的（见 code/typesetting/query.lisp 的注释）；
;;;   * 「软换行关掉后行数 = 硬换行行数」是回退路径的存在证明：没有它，
;;;     `*soft-wrap-p*` 只是一个没人验证的变量。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.typesetting" :silent t))

(defun typeset (text &key (width 70))
  (eikonal.typesetting:typeset-document
   (eikonal.document:make-text-document text)
   (eikonal.typesetting:make-fixed-metrics)
   :width width))

(defun rows (layout)
  (length (eikonal.typesetting:layout-lines layout)))

(defun line-boxes (layout)
  (loop for line across (eikonal.typesetting:layout-lines layout)
        collect line))

(defun box-strings (layout)
  (loop for line across (eikonal.typesetting:layout-lines layout)
        append (loop for box in (eikonal.typesetting:line-box-boxes line)
                     when (eikonal.typesetting:text-box-p box)
                       collect (eikonal.typesetting:text-box-string box))))

(defun line-widths (layout)
  (loop for line across (eikonal.typesetting:layout-lines layout)
        collect (loop for box in (eikonal.typesetting:line-box-boxes line)
                      sum (eikonal.typesetting:box-width box))))

(defun hard-line-count (text)
  "line view 会显示几行：按 `\\n` 切（末尾换行不算多一行）。"
  (let ((count 1))
    (loop for char across text
          when (char= char #\Newline) do (incf count))
    (if (and (plusp (length text))
             (char= (char text (1- (length text))) #\Newline))
        (1- count)
        count)))

;;; ---------------------------------------------------------------------------
;;; 1. document 侧：软换行不污染存储
;;; ---------------------------------------------------------------------------

(let* ((long-line (make-string 400 :initial-element #\a))
       (document (eikonal.document:make-text-document long-line)))
  (check "400 字符的一行仍然是一个节点（不塞 soft-break 节点）"
         (= 1 (eikonal.document:document-node-count document))
         (format nil "~d" (eikonal.document:document-node-count document)))
  (check "节点种类是 TEXT-RUN，没有引入新的节点类型"
         (equal '(:text)
                (map 'list #'eikonal.document:node-kind
                     (eikonal.document:document-nodes document)))))

(let ((document (eikonal.document:make-text-document (format nil "a~%b~%c"))))
  (check "节点数只跟硬换行有关：3 行 = 3 个 TEXT-RUN + 2 个 LINE-BREAK"
         (= 5 (eikonal.document:document-node-count document))
         (format nil "~d" (eikonal.document:document-node-count document))))

(check "*soft-wrap-p* 默认是 T"
       (eq t eikonal.typesetting:*soft-wrap-p*))

;;; ---------------------------------------------------------------------------
;;; 2. 排版侧：断行机会
;;; ---------------------------------------------------------------------------

(let ((layout (typeset "alpha beta gamma delta" :width 70)))
  (check "窄宽度把一行折成 4 个视觉行"
         (= 4 (rows layout))
         (format nil "~d" (rows layout)))
  (check "每个视觉行不超过给定宽度"
         (every (lambda (width) (<= width 70)) (line-widths layout))
         (format nil "~s" (line-widths layout)))
  (check "断在空格处：没有 box 内部再含空格（词不被拆开）"
         (every (lambda (string) (not (find #\Space string))) (box-strings layout))
         (format nil "~s" (box-strings layout)))
  (check "每个词正好出现一次，顺序不变"
         (equal '("alpha" "beta" "gamma" "delta") (box-strings layout))))

(let ((layout (typeset "alpha beta gamma delta" :width 400)))
  (check "宽度够大时整行只有一个视觉行"
         (= 1 (rows layout))
         (format nil "~d" (rows layout))))

;; 宽度变小，行数不减（断行是单调的）。
(let* ((text "one two three four five six seven eight")
       (wide (typeset text :width 400))
       (mid (typeset text :width 120))
       (narrow (typeset text :width 40)))
  (check "宽度 400 ≥ 120 ≥ 40 时行数单调不减"
         (and (<= (rows wide) (rows mid)) (<= (rows mid) (rows narrow)))
         (format nil "~d/~d/~d" (rows wide) (rows mid) (rows narrow))))

;; CJK 按字断：16px 一个字宽，24px 宽只能放一个。
(let ((layout (typeset "漢字漢字" :width 24)))
  (check "CJK 每个视觉行不超过 24px"
         (every (lambda (width) (<= width 24)) (line-widths layout))
         (format nil "~s" (line-widths layout)))
  (check "CJK 按字断：每行只有一个字"
         (every (lambda (string) (= 1 (length string))) (box-strings layout))
         (format nil "~s" (box-strings layout))))

;; 连续空格不该产生空视觉行。
(let ((layout (typeset "alpha        beta" :width 30)))
  (check "连续空格不会产生空视觉行（每行都有文本盒）"
         (every (lambda (line)
                  (some (lambda (box) (eikonal.typesetting:text-box-p box))
                        (eikonal.typesetting:line-box-boxes line)))
                (line-boxes layout))))

;; 显式换行仍然必断。
(let ((layout (typeset (format nil "alpha~%beta") :width 400)))
  (check "硬换行在宽行宽下仍然断成两行"
         (= 2 (rows layout))
         (format nil "~d" (rows layout))))

;;; ---------------------------------------------------------------------------
;;; 3. 光标跨软断点
;;; ---------------------------------------------------------------------------

(let* ((layout (typeset "alpha beta gamma delta" :width 70))
       (lines (line-boxes layout))
       (second-line (second lines))
       (second-box (find-if #'eikonal.typesetting:text-box-p
                            (eikonal.typesetting:line-box-boxes second-line))))
  (check "视觉行 Y 逐行递增"
         (let ((ys (mapcar #'eikonal.typesetting:line-box-y lines)))
           (equal ys (sort (copy-list ys) #'<)))
         (format nil "~s" (mapcar #'eikonal.typesetting:line-box-y lines)))
  (check "下一行行首的 caret 落在该行 y 上"
         (let ((position (eikonal.document:make-document-position
                          (eikonal.typesetting:text-box-node-index second-box)
                          (eikonal.typesetting:text-box-start second-box))))
           (multiple-value-bind (x caret-y)
               (eikonal.typesetting:layout-caret layout position)
             (and x (= caret-y (eikonal.typesetting:line-box-y second-line)))))
         "下一行行首的 caret 应回到 x=0、y 是该行"))

;; CJK 按字断时，同一个 offset 既是上一行行尾也是下一行行首（中间没有空格）。
;; 这就是 2026-11-04「句尾按右键无反应」那条路的边界：默认取上一行行尾，
;; PREFER-NEXT-LINE 取下一行行首。
(let* ((cjk (typeset "漢字漢字" :width 24))
       (position (eikonal.document:make-document-position 0 1)))
  (multiple-value-bind (x y ascent descent boundary-p)
      (eikonal.typesetting:layout-caret cjk position)
    (declare (ignore ascent descent))
    (check "CJK 软断点：默认画在上一行行尾，并报 boundary-p"
           (and (eql t boundary-p) (= y 0.0) (= x 16.0))
           (format nil "x=~s y=~s boundary=~s" x y boundary-p))))

(let* ((cjk (typeset "漢字漢字" :width 24))
       (position (eikonal.document:make-document-position 0 1)))
  (multiple-value-bind (x y)
      (eikonal.typesetting:layout-caret cjk position :prefer-next-line t)
    (check "CJK 软断点：PREFER-NEXT-LINE 画在下一行行首"
           (and (= y 14.0) (= x 0.0))
           (format nil "x=~s y=~s" x y))))

;;; ---------------------------------------------------------------------------
;;; 4. 回退：*soft-wrap-p* NIL == line view 的行数
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "alpha~%beta gamma delta epsilon~%zeta"))
       (wrapped (typeset text :width 40))
       (wrapped-rows (rows wrapped)))
  (let ((eikonal.typesetting:*soft-wrap-p* nil))
    (let ((flat (typeset text :width 40)))
      (check "*soft-wrap-p* NIL 时行数 = 硬换行行数（与 line view 逐行一致）"
             (= (rows flat) (hard-line-count text))
             (format nil "~d vs ~d" (rows flat) (hard-line-count text)))
      (check "*soft-wrap-p* NIL 时宽行也不多折"
             (= (rows flat) 3)
             (format nil "~d" (rows flat)))
      (check "*soft-wrap-p* NIL 与 T 的行数关系：软换行只会更多"
             (<= (rows flat) wrapped-rows)
             (format nil "~d <= ~d" (rows flat) wrapped-rows))
      (check "*soft-wrap-p* NIL 时行数严格少于软换行"
             (< (rows flat) wrapped-rows)
             (format nil "~d < ~d" (rows flat) wrapped-rows)))))

;; 动态绑定退出后必须回到 T 的行为：同一条文本，T 下折行、NIL 下不折。
(check "切回 T 之后仍按宽度断行（动态绑定不泄漏）"
       (let* ((text (format nil "alpha~%beta gamma delta epsilon~%zeta"))
              (default-rows (rows (typeset text :width 40)))
              (flat-rows (let ((eikonal.typesetting:*soft-wrap-p* nil))
                           (rows (typeset text :width 40)))))
         (and (< flat-rows default-rows) (< 1 default-rows)))
       "同一文本：软换行 3 行以上，NIL 时正好 3 个硬换行行")

;;; ---------------------------------------------------------------------------
;;; 5. 缓存与边界
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-text-document "alpha beta gamma delta"))
       (metrics (eikonal.typesetting:make-fixed-metrics))
       (first-layout (eikonal.typesetting:typeset-document document metrics :width 70))
       (again (eikonal.typesetting:typeset-document document metrics :width 70))
       (wider (eikonal.typesetting:typeset-document document metrics :width 140)))
  (check "同文档/同宽度返回同一个 layout 对象（缓存命中）"
         (eq first-layout again))
  (check "改宽度会重建 layout"
         (not (eq first-layout wider)))
  (check "改宽度后行数变少"
         (< (rows wider) (rows first-layout))
         (format nil "~d < ~d" (rows wider) (rows first-layout))))

(let ((empty (typeset "" :width 70)))
  ;; 2026-11-16：空文档和文本模型一样占**一行**（空行不再被排版层吃掉），
  ;; 光标就落在这条空行上，不再靠 surface 的 NIL 分支兜底。
  (check "空文档排版占一行（与文本模型一致）"
         (= 1 (rows empty))
         (format nil "~d" (rows empty))))

(let ((eikonal.typesetting:*soft-wrap-p* nil))
  (let ((layout (typeset "alpha beta gamma delta" :width 70)))
    (check "开关切换后不会拿到旧缓存（layout 的行数真的变了）"
           (= 1 (rows layout))
           (format nil "~d" (rows layout)))))

;;; ---------------------------------------------------------------------------
;;; 6. 性能：关掉软换行不该更慢
;;; ---------------------------------------------------------------------------

(let* ((lines (loop repeat 200 collect "alpha beta gamma delta epsilon zeta"))
       (text (format nil "~{~a~%~}" lines))
       (start (get-internal-real-time)))
  (typeset text :width 400)
  (let ((wrapped-ms (/ (* 1000 (- (get-internal-real-time) start))
                       internal-time-units-per-second)))
    (let ((eikonal.typesetting:*soft-wrap-p* nil))
      (let* ((flat-start (get-internal-real-time))
             (flat-layout (typeset text :width 400))
             (flat-ms (/ (* 1000 (- (get-internal-real-time) flat-start))
                         internal-time-units-per-second)))
        (check "关掉软换行后行数 = 201（200 个源码行 + 末尾空行）"
               (= 201 (rows flat-layout))
               (format nil "~d" (rows flat-layout)))
        (check "两种模式排版 200 行都在 2s 内"
               (and (< wrapped-ms 2000) (< flat-ms 2000))
               (format nil "wrapped=~,1fms flat=~,1fms" wrapped-ms flat-ms))))))

;;; ---------------------------------------------------------------------------
;;; C1 第二切片：断行机会只有一处规则（%BREAK-OPPORTUNITIES），贪心/最优都问它。
;;; ---------------------------------------------------------------------------

(defun probe-box (text width)
  (eikonal.typesetting:make-text-box :string text :width width :height 11 :depth 3))

(defun line-starts (lines)
  "每一行第一个盒在整个盒序列里的下标（含被裁到行尾空白里的盒）。"
  (let ((position 0)
        (starts '()))
    (dolist (line lines (nreverse starts))
      (push position starts)
      (incf position (+ (length (eikonal.typesetting:line-box-boxes line))
                        (length (eikonal.typesetting:line-box-trailing line)))))))

(let* ((boxes (list (probe-box "al" 16) (probe-box "pha" 24)
                    (probe-box " " 8) (probe-box "beta" 32)))
       (opportunities (eikonal.typesetting::%break-opportunities boxes)))
  (check "断点函数：0/空格两侧/末尾在，拉丁词中间不在"
         (equal '(0 2 3 4) opportunities)
         (format nil "~s" opportunities))
  (let ((lines (eikonal.typesetting::%wrap-boxes
                boxes 32 (eikonal.typesetting:make-fixed-metrics))))
    (check "贪心只在断点处换行（注解切开的词不断开）"
           (and (> (length lines) 1)
                (every (lambda (start) (member start opportunities))
                       (line-starts lines)))
           (format nil "starts=~s opps=~s" (line-starts lines) opportunities))
    (check "超宽时宁可让这一行宽出去，也不从词中间断"
           (let ((first-line (first lines)))
             (equal '("al" "pha")
                    (mapcar #'eikonal.typesetting:text-box-string
                            (eikonal.typesetting:line-box-boxes first-line))))
           (format nil "~s"
                   (mapcar (lambda (line)
                             (mapcar #'eikonal.typesetting:text-box-string
                                     (eikonal.typesetting:line-box-boxes line)))
                           lines)))))

(check "断点规则：CJK 与拉丁之间可断"
       (eikonal.typesetting::%breakpoint-p
        (list (probe-box "中" 16) (probe-box "a" 8)) 1))

(check "断点规则：两个相邻拉丁文本盒之间不可断"
       (not (eikonal.typesetting::%breakpoint-p
             (list (probe-box "ab" 16) (probe-box "cd" 16)) 1)))

(check "断点规则：行内对象两侧可断"
       (let ((boxes (list (probe-box "ab" 16)
                          (eikonal.typesetting:make-rule :width 8 :height 8 :depth 2)
                          (probe-box "cd" 16))))
         (and (eikonal.typesetting::%breakpoint-p boxes 1)
              (eikonal.typesetting::%breakpoint-p boxes 2))))

(check "最优断行也用同一份断点表（两边不会漂）"
       (let* ((boxes (list (probe-box "alpha" 40) (probe-box " " 8)
                           (probe-box "beta" 32) (probe-box " " 8)
                           (probe-box "gamma" 40)))
              (opportunities (eikonal.typesetting::%break-opportunities boxes))
              (greedy (eikonal.typesetting::%wrap-boxes
                       boxes 70 (eikonal.typesetting:make-fixed-metrics)))
              (optimal (eikonal.typesetting::%optimal-break-lines
                        boxes 70 (eikonal.typesetting:make-fixed-metrics))))
         (and (every (lambda (start) (member start opportunities))
                     (line-starts greedy))
              (every (lambda (start) (member start opportunities))
                     (line-starts optimal))
              (<= (length optimal) (length greedy)))))

;;; ---------------------------------------------------------------------------
;;; 视觉行的行首/行尾（C-a / C-e 问的就是它）：LAYOUT-LINE-EDGE-AT
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "~{~a~^ ~}"
                     (loop repeat 40 collect "alpha")))
       (document (eikonal.document:make-text-document text))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics) :width 70))
       (lines (eikonal.typesetting:layout-lines layout))
       (row (and (> (length lines) 2) (aref lines 1)))
       (box (and row (first (eikonal.typesetting:line-box-boxes row))))
       (start (and box (eikonal.typesetting:text-box-start box))))
  (check "长行折成多行（前提）" (> (length lines) 2)
         (format nil "~d" (length lines)))
  (check "C-a：第二折的行首是这个盒的起点，不是整段开头"
         (and start (plusp start)
              (multiple-value-bind (index offset)
                  (eikonal.typesetting:layout-line-edge-at
                   layout (eikonal.document:make-document-position 0 (1+ start)) :start)
                (and (zerop index) (= offset start))))
         (format nil "start=~a" start))
  (check "C-e：第二折的行尾是最后一个文字盒的 end，不是整段末尾"
         (and start
              (multiple-value-bind (index offset)
                  (eikonal.typesetting:layout-line-edge-at
                   layout (eikonal.document:make-document-position 0 (1+ start)) :end)
                (let ((last (car (last (eikonal.typesetting:line-box-boxes row)))))
                  (and (zerop index)
                       (= offset (eikonal.typesetting:text-box-end last))
                       (< offset (length text))))))
         (format nil "~a" (length text)))
  (check "C-a：首折行首是 0"
         (multiple-value-bind (index offset)
             (eikonal.typesetting:layout-line-edge-at
              layout (eikonal.document:make-document-position 0 1) :start)
           (and (zerop index) (zerop offset))))
  (check "C-e：末折行尾是文本末尾"
         (multiple-value-bind (index offset)
             (eikonal.typesetting:layout-line-edge-at
              layout (eikonal.document:make-document-position 0 (length text)) :end)
           (and (zerop index) (= offset (length text)))))
  (check "关掉软换行后行首/行尾就是整行"
         (let ((eikonal.typesetting:*soft-wrap-p* nil))
           (let* ((flat (eikonal.typesetting:typeset-document
                         document (eikonal.typesetting:make-fixed-metrics) :width 70))
                  (middle (eikonal.document:make-document-position 0 (floor (length text) 2))))
             (multiple-value-bind (i0 o0)
                 (eikonal.typesetting:layout-line-edge-at flat middle :start)
               (multiple-value-bind (i1 o1)
                   (eikonal.typesetting:layout-line-edge-at flat middle :end)
                 (and (zerop i0) (zerop o0)
                      (zerop i1) (= o1 (length text)))))))))

;;; ---------------------------------------------------------------------------
;;; 2026-11-16 审查 §3.6：CJK 避头点 / 避尾点
;;; ---------------------------------------------------------------------------

(let* ((one (eikonal.typesetting:make-text-box :string "一"))
       (two (eikonal.typesetting:make-text-box :string "二"))
       (period (eikonal.typesetting:make-text-box :string "。"))
       (open (eikonal.typesetting:make-text-box :string "（")))
  (check "句号不能出现在行首"
         (not (eikonal.typesetting::%breakpoint-p (list one period) 1)))
  (check "句号之后可以断行"
         (eikonal.typesetting::%breakpoint-p (list one period two) 2))
  (check "左括号不能出现在行尾"
         (not (eikonal.typesetting::%breakpoint-p (list one open two) 2))))

(format t "~&@@@ SOFT-WRAP: 软换行在排版层，document 仍是一行一个节点~%")
(unless (report-audit :label "软换行检查")
  (uiop:quit 1))
(format t "~&@@@ SOFT-WRAP-OK~%")
(finish-output)
