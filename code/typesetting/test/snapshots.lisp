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
    (is (= 28.0 (layout-height layout)))
    (is (every (lambda (line) (= 40.0 (box-width line))) lines))))

(test boxes-in-and-caret
  (let* ((layout (typeset-document (text-document "hello world")
                                   (make-fixed-metrics)
                                   :width 40))
         (boxes (layout-boxes-in layout 0 100)))
    (is (= 2 (length boxes)))
    (multiple-value-bind (x y ascent descent)
        (layout-caret layout (eikonal.document:make-document-position 0 1))
      (is (= 8.0 x))
      (is (= 0.0 y))
      (is (= 11.0 ascent))
      (is (= 3.0 descent)))
    (multiple-value-bind (node offset)
        (layout-position-at layout 9.0 5.0)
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
                  :paragraph-style (lambda (nodes width)
                                     (declare (ignore nodes width))
                                     (list :group :g :after 18))))
         (lines (layout-lines layout)))
    ;; 组内行距仍是行高（14）；18 只出现在最后一行的下面。
    (is (= 14.0 (line-box-y (aref lines 1))))
    (is (= 28.0 (line-box-y (aref lines 2))))
    (is (= 60.0 (layout-height layout)))))
