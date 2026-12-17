;;; 几何快照：纯文本、CJK、行内对象、块、折行、查询。
(in-package #:eikonal.typesetting.tests)

(def-suite :typesetting/snapshots :in :typesetting)

(in-suite :typesetting/snapshots)

(defun text-document (text)
  (eikonal.document:make-text-document text))

(test simple-lines
  (let* ((layout (typeset-document (text-document "hello world")
                                   (make-fixed-metrics)
                                   :width 40))
         (lines (layout-lines layout)))
    (is (= 2 (length lines)))
    (is (= 40.0 (layout-width layout)))
    ;; 这两行是**同一段折出来的**：「hello world」在 40 宽里放不下。行距
    ;; *LINE-LEADING-RATIO* = 0.32（14 的行高 + 4 的行距），但段内续行只吃
    ;; *INTRA-PARAGRAPH-LEADING-SCALE* = 0.4 那一档（4 × 0.4 = 2）：14 + 2 = 16。
    ;; 段与段之间仍是整档 18（见 WRAPPED-ROWS-TIGHTER-THAN-PARAGRAPH-GAP）。
    (is (= 16.0 (line-box-y (aref lines 1))))
    (is (= 34.0 (layout-height layout)))
    (is (every (lambda (line) (= 40.0 (box-width line))) lines))))

(test boxes-in-and-caret
  (let* ((layout (typeset-document (text-document "hello world")
                                   (make-fixed-metrics)
                                   :width 40))
         (boxes (layout-boxes-in layout 0 100)))
    (is (= 2 (length boxes)))
    (multiple-value-bind (x y ascent descent)
        (test-caret layout (eikonal.document:make-document-position 0 1))
      (is (= 8.0 x))
      (is (= 0.0 y))
      (is (= 11.0 ascent))
      (is (= 3.0 descent)))
    (multiple-value-bind (node offset)
        (test-position-at layout 9.0 5.0)
      (is (= 0 node))
      (is (= 1 offset)))))

(test cache-identity
  (let* ((document (text-document "cache me"))
         (metrics (make-fixed-metrics))
         (first (typeset-document document metrics :width 200))
         (second (typeset-document document metrics :width 200)))
    (is (eq first second))
    (is (= 1 (layout-version first)))))

(test cjk-wrap
  (let* ((layout (typeset-document (text-document "中文ab")
                                   (make-fixed-metrics)
                                   :width 24))
         (lines (layout-lines layout)))
    (is (> (length lines) 1))
    (is (every (lambda (line) (<= (box-width line) 24)) lines))))

(defmethod typeset-node ((node eikonal.document:inline-object) context)
  (declare (ignore node context))
  ;; 对象盒走 BOX 而不是 TEXT-BOX：命中要能靠 BOX-NODE-INDEX 找回节点。
  (make-box :width 10.0 :height 8.0 :depth 2.0))

(test inline-object-box
  (let* ((layout (typeset-document
                  (eikonal.document:make-simple-document
                   :nodes (list (eikonal.document:make-text-run "a")
                                (eikonal.document:make-inline-object 42)
                                (eikonal.document:make-text-run "b")))
                  (make-fixed-metrics) :width 100))
         (boxes (layout-boxes-in layout 0 100)))
    (is (= 3 (length boxes)))
    (is (= 10.0 (box-width (second boxes))))))

(test block-vbox
  (let* ((block (eikonal.document:make-block
                 :test (list (eikonal.document:make-text-run "block"))))
         (layout (typeset-document
                  (eikonal.document:make-simple-document :nodes (list block))
                  (make-fixed-metrics) :width 100))
         (line (aref (layout-lines layout) 0)))
    (is (= 1 (length (layout-lines layout))))
    (is (typep (first (line-box-boxes line)) 'vbox))
    (is (= 40.0 (box-width (first (line-box-boxes line)))))))

(test group-after-space
  "`:AFTER` 是**组**后留白：同一 :GROUP 的段落之间不加，整组落下去之后才加。

聊天的用户气泡靠它把 `padding-bottom` 交进版面：气泡下沿在文字下沿之外，下一段
（过程串总账、回复正文）得从气泡外沿起排；逐段加会把一条多行消息的行距撑开。"
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-text-run "a")
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "b")
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "c"))))
         (layout (typeset-document
                  document (make-fixed-metrics) :width 100
                  :paragraph-style (lambda (nodes width &optional base)
                                     (declare (ignore nodes width base))
                                     (list :group :g :after 18))))
         (lines (layout-lines layout)))
    ;; 组内每行是行高 14 + 行距 4 = 18；18 只出现在最后一行的下面。
    (is (= 18.0 (line-box-y (aref lines 1))))
    (is (= 36.0 (line-box-y (aref lines 2))))
    (is (= 72.0 (layout-height layout)))))

(test block-skips-collapse
  "上一段的 :AFTER 与下一段的 :BEFORE **合并取大者**，不叠加。

LaTeX 的 \\addvspace 和 CSS 的 margin 塌缩都是这个规矩：display 公式上下要留
\\abovedisplayskip（10pt），而下面那段还带自己的段间距，加起来就空出两倍。
COLLAPSED = 上一段落下去的位置；不塌缩的话第二行会再往下让 8px。"
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-text-run "a")
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "b"))))
         (calls 0)
         (layout (typeset-document
                  document (make-fixed-metrics) :width 100
                  :paragraph-style (lambda (nodes width &optional base)
                                     (declare (ignore nodes width base))
                                     (if (= (incf calls) 1)
                                         (list :after 20)
                                         (list :before 8)))))
         (lines (layout-lines layout)))
    ;; 第一段一行：14 行高 + 4 行距 = 18，再落 20 的行后留白 → 第二段顶边 38。
    ;; 不塌缩的话是 18 + 20 + 8 = 46。
    (is (= 0.0 (line-box-y (aref lines 0))))
    (is (= 38.0 (line-box-y (aref lines 1))))
    (is (= 56.0 (layout-height layout)))))

(test code-block-has-no-leading
  "代码块自己指定行高（:LINE-HEIGHT），别再加 0.2 行距 —— 那条行高是给等宽字
ascent 太大的调校，加回去就白调了。"
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-text-run "a")
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "b"))))
         (layout (typeset-document
                  document (make-fixed-metrics) :width 100
                  :style-context (lambda (node start end attributes)
                                   (declare (ignore node start end attributes))
                                   (list :text-style nil
                                         :line-height 11))))
         (lines (layout-lines layout)))
    (is (= 11.0 (line-box-y (aref lines 1))))))

(test text-script-runs-shift-and-reserve-line-space
  "正文上下标：盒按 :SCRIPT-RISE 抬/降，行高按偏移后的占位增长，字体度量仍另存。

固定度量不看字号，所以这里只验几何（真实字号缩放由 CLIM-STYLE-CONTEXT 的
TEXT-ATTRIBUTES-TEXT-STYLE 规则负责）。"
  (let* ((document
           (eikonal.document:make-simple-document
            :nodes (list (eikonal.document:make-text-run "x")
                         (eikonal.document:make-text-run
                          "2" :attributes '(:script :super))
                         (eikonal.document:make-text-run "a")
                         (eikonal.document:make-text-run
                          "i" :attributes '(:script :sub)))))
         (layout
           (typeset-document
            document (make-fixed-metrics) :width 200
            :style-context
            (lambda (node start end attributes)
              (declare (ignore node start end))
              (if (getf attributes :script)
                  (append (list :script-rise
                                (if (eq (getf attributes :script) :sub)
                                    -2.0 4.0))
                          attributes)
                  attributes))))
         (boxes (layout-boxes-in layout 0 200))
         (line (aref (layout-lines layout) 0))
         (super (second boxes))
         (sub (fourth boxes)))
    (is (eq :rich-text
            (eikonal.document:document-object-kind
             (eikonal.document:make-text-run
              "2" :attributes '(:script :super)))))
    (is (= 4 (length boxes)))
    (is (= 4.0 (text-box-rise super)))
    (is (= 11.0 (text-box-ascent super)))
    (is (= 3.0 (text-box-descent super)))
    (is (= 15.0 (box-height super)))
    (is (= 0.0 (box-depth super)))
    (is (= -2.0 (text-box-rise sub)))
    (is (= 9.0 (box-height sub)))
    (is (= 5.0 (box-depth sub)))
    (is (= 15.0 (line-box-ascent line)))
    (is (= 5.0 (line-box-descent line)))
    (is (= 0.0 (box-x (first boxes))))
    (is (= 8.0 (box-x super)))
    (is (= 24.0 (box-x sub)))))
