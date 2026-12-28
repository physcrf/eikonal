;;; 断行策略：贪心 vs 最优（Knuth-Plass 风格的行尾余量平方和）。
(in-package #:eikonal.typesetting.tests)

(def-suite :typesetting/line-break :in :typesetting)

(in-suite :typesetting/line-break)

(defparameter *line-break-sample*
  "aaaa bb ccccccc d eeeeeeeee ff ggg hhhhhhhh ii jjjjj kkkk lll mmmmmm nn ooooo"
  "长短词混排，贪心会留下忽大忽小的行尾。")

(defun layout-words (layout)
  "行里的非空白文本（用于比较两种断行是否保字）。"
  (loop for line across (layout-lines layout)
        append (loop for box in (line-box-boxes line)
                     when (and (text-box-p box)
                               (plusp (length (string-trim
                                               '(#\Space #\Tab #\Newline)
                                               (text-box-string box)))))
                       collect (string-trim '(#\Space #\Tab #\Newline)
                                            (text-box-string box)))))

(defun layout-slack (layout width)
  "除最后一行外的行尾余量平方和。"
  (let* ((lines (layout-lines layout))
         (count (length lines)))
    (loop for index below (1- count)
          sum (let* ((line (aref lines index))
                     (slack (- width (box-width line))))
                (* slack slack)))))

(defun paragraph-layout (line-break width)
  (let* ((document (eikonal.document:make-text-document *line-break-sample*))
         (metrics (make-fixed-metrics)))
    (layout-cache-clear)
    (typeset-document document metrics :width width :line-break line-break)))

(test optimal-preserves-words
  (let* ((greedy (paragraph-layout :greedy 120))
         (optimal (paragraph-layout :optimal 120)))
    (is (equal (layout-words greedy) (layout-words optimal)))
    (is (plusp (length (layout-words optimal))))
    (loop for line across (layout-lines optimal)
          do (is (<= (box-width line) 120.5)))))

(test optimal-not-worse-than-greedy
  (let* ((greedy (paragraph-layout :greedy 120))
         (optimal (paragraph-layout :optimal 120)))
    (is (<= (layout-slack optimal 120)
            (+ (layout-slack greedy 120) 0.001)))))

(test default-is-greedy
  (let* ((document (eikonal.document:make-text-document *line-break-sample*))
         (metrics (make-fixed-metrics)))
    (layout-cache-clear)
    (let ((default (typeset-document document metrics :width 120))
          (greedy (typeset-document document metrics :width 120
                                    :line-break :greedy)))
      (is (eq default greedy)))))

(test line-break-is-in-cache-key
  (let* ((document (eikonal.document:make-text-document *line-break-sample*))
         (metrics (make-fixed-metrics)))
    (layout-cache-clear)
    (let ((greedy (typeset-document document metrics :width 120))
          (optimal (typeset-document document metrics :width 120
                                     :line-break :optimal)))
      (is (not (eq greedy optimal)))
      (is (equal (layout-words greedy) (layout-words optimal))
          "两种断行不应丢字"))))

(test optimal-handles-cjk
  (let* ((document (eikonal.document:make-text-document
                    "中文断行测试，这一行没有空格，只有连续的汉字，需要按字断行。"))
         (metrics (make-fixed-metrics))
         (layout (progn (layout-cache-clear)
                        (typeset-document document metrics :width 96
                                          :line-break :optimal))))
    (is (plusp (length (layout-lines layout))))
    (loop for line across (layout-lines layout)
          do (is (<= (box-width line) 96.5)))))

;;; 两端对齐（:justify T）：除段末行外，右侧拉到版心宽。

(defun layout-right-edge (line)
  (loop for box in (line-box-boxes line)
        maximize (+ (box-x box) (box-width box))))

(test justify-fills-lines
  (let* ((document (eikonal.document:make-text-document *line-break-sample*))
         (metrics (make-fixed-metrics)))
    (layout-cache-clear)
    (let* ((plain (typeset-document document metrics :width 120))
           (justified (typeset-document document metrics :width 120 :justify t))
           (lines (layout-lines justified))
           (count (length lines)))
      (is (equal (layout-words plain) (layout-words justified)))
      (loop for index below (1- count)
            for line = (aref lines index)
            do (is (< (abs (- (layout-right-edge line) 120.0)) 0.5))))))

(test justify-default-off
  (let* ((document (eikonal.document:make-text-document *line-break-sample*))
         (metrics (make-fixed-metrics)))
    (layout-cache-clear)
    (is (eq (typeset-document document metrics :width 120)
            (typeset-document document metrics :width 120 :justify nil)))))

(defun layout-text (layout)
  "把所有 text-box 的非空白文本拼起来（间距盒是空串，不影响）。"
  (with-output-to-string (out)
    (loop for line across (layout-lines layout)
          do (dolist (box (line-box-boxes line))
               (when (text-box-p box)
                 (write-string (string-trim '(#\Space #\Tab #\Newline)
                                            (text-box-string box))
                               out))))))

;;; CJK 与拉丁/数字之间的间距（:cjk-spacing T）。
(test cjk-latin-spacing
  (let* ((document (eikonal.document:make-text-document "中文abc中文"))
         (metrics (make-fixed-metrics)))
    (layout-cache-clear)
    (let* ((plain (typeset-document document metrics :width 800))
           (spaced (typeset-document document metrics :width 800 :cjk-spacing t))
           (plain-line (aref (layout-lines plain) 0))
           (spaced-line (aref (layout-lines spaced) 0)))
      (is (string= (layout-text plain) (layout-text spaced)))
      (is (= 2 (count-if (lambda (box)
                           (and (text-box-p box)
                                (zerop (length (text-box-string box)))))
                         (line-box-boxes spaced-line))))
      (is (< (box-width plain-line) (box-width spaced-line)))
      (is (= 8.0 (- (box-width spaced-line) (box-width plain-line)))))))

(test cjk-spacing-default-off
  (let* ((document (eikonal.document:make-text-document "中文abc中文"))
         (metrics (make-fixed-metrics)))
    (layout-cache-clear)
    (is (eq (typeset-document document metrics :width 800)
            (typeset-document document metrics :width 800 :cjk-spacing nil)))))

;;; D2：拆盒不能丢块内路径（CJK/拉丁边界切分、超宽词按字符切分）。
(defun layout-text-boxes (layout)
  "LAYOUT 里所有非空 text-box，按绘制顺序。"
  (let ((boxes '()))
    (eikonal.typesetting:map-box-tree
     layout
     (lambda (box x y line)
       (declare (ignore x y line))
       (when (and (text-box-p box)
                  (plusp (length (text-box-string box))))
         (push box boxes))))
    (nreverse boxes)))

(test split-boxes-keep-block-path
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-block
                                  :quote
                                  (list (eikonal.document:make-text-run
                                         "中文abc中文"))))))
         (layout (typeset-document document (make-fixed-metrics)
                                   :width 800 :cjk-spacing t))
         (boxes (layout-text-boxes layout)))
    (is (>= (length boxes) 3))
    (is (every (lambda (box)
                 (plusp (length (eikonal.typesetting:text-box-path box))))
               boxes))
    (is (every (lambda (box)
                 (equalp #(0 0) (eikonal.typesetting:text-box-path box)))
               boxes))
    ;; 路径对了，块文档的 caret 才能按路径落进这段文字。
    (multiple-value-bind (x0 y0)
        (test-caret
         layout
         (eikonal.document:make-document-position-path #(0 0) 0))
      (multiple-value-bind (x2 y2)
          (test-caret
           layout
           (eikonal.document:make-document-position-path #(0 0) 2))
        (is (realp x0))
        (is (realp y0))
        (is (realp x2))
        (is (realp y2))
        (is (< x0 x2))))))

(test wide-split-boxes-keep-block-path
  (let* ((text "abcdefghijklmnopqrstuvwxyz")
         (document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-block
                                  :quote
                                  (list (eikonal.document:make-text-run
                                         text))))))
         (layout (typeset-document document (make-fixed-metrics) :width 10))
         (boxes (layout-text-boxes layout)))
    (is (>= (length boxes) 2))
    (is (every (lambda (box)
                 (equalp #(0 0) (eikonal.typesetting:text-box-path box)))
               boxes))
    ;; 按字符拆出来的碎片仍要覆盖原来的文档字符区间；以前每一行都从 0 重新
    ;; 开始，窄列里的续行光标/命中会落到错误位置。
    (is (zerop (text-box-start (first boxes))))
    (is (= (length text) (text-box-end (car (last boxes)))))
    (is (every (lambda (box)
                 (string= (text-box-string box)
                          (subseq text
                                  (text-box-start box)
                                  (text-box-end box))))
               boxes))
    (is (loop for (first second) on boxes
              while second
              always (= (text-box-end first) (text-box-start second))))))

(test list-item-marker-budgeted-into-width
  "列表项的行（含行首圆点）不超过可用宽。

  圆点是插在第一行文字**前面**的盒：内层可用宽必须先让出它，否则文字按「可用宽 −
  indent」排满、圆点再挤在前面，右沿就冲出可用宽（实测 1090 的版面上列表项到 1102，
  用户 2026-12-08 报「一个长行换行的时候，字符显示可能超出边界」）。"
  (let* ((long (make-string 200 :initial-element #\a))
         (item (eikonal.document:make-block
                :list-item
                (list (eikonal.document:make-text-run long))
                :attributes (list :marker "-")))
         (document (eikonal.document:make-simple-document :nodes (list item)))
         (width 200)
         (layout (typeset-document document (make-fixed-metrics) :width width))
         (lines (layout-lines layout)))
    (is (plusp (length lines)))
    (is (every (lambda (line)
                 (let* ((first (first (line-box-boxes line)))
                        (right (and first (+ (box-x first) (box-width line)))))
                   (and right (<= right (+ width 0.5)))))
               lines))))

(test card-padding-budgeted-into-width
  "卡片行（含两侧内边距）不超过可用宽。

  行先右移 PADDING、块宽再加回两侧 PADDING，所以内层可用宽必须扣掉两侧；不扣的话
  文字能排到「可用宽 + PADDING」，卡的右沿再溢出 2×PADDING。"
  (let* ((long (make-string 200 :initial-element #\a))
         (card (eikonal.document:make-block
                :card
                (list (eikonal.document:make-text-run long))
                :attributes (list :padding 8)))
         (document (eikonal.document:make-simple-document :nodes (list card)))
         (width 200)
         (layout (typeset-document document (make-fixed-metrics) :width width))
         (line (aref (layout-lines layout) 0))
         (box (first (line-box-boxes line))))
    (is (not (null line)))
    (is (<= (+ (box-x box) (box-width box)) (+ width 0.5)))))

(test wrapped-rows-tighter-than-paragraph-gap
  "折行的两行比「另起一段」更紧：段内只吃 *INTRA-PARAGRAPH-LEADING-SCALE* 那一档。

  行距吃满同一档时，长文的每个折行看上去都和换段一样松，读者分不出「这句话没说完」
  和「换段」（用户 2026-12-08 报「折行的行间距比正常行的行间距还大」）。"
  (let* ((document
           (eikonal.document:make-text-document
            (format nil "~a~%~a~%"
                    (make-string 120 :initial-element #\a)
                    (make-string 10 :initial-element #\b))))
         (width 200)
         (layout (typeset-document document (make-fixed-metrics) :width width))
         (lines (layout-lines layout))
         (distances (loop for i from 1 below (length lines)
                          collect (round (- (eikonal.typesetting:line-box-y (aref lines i))
                                            (eikonal.typesetting:line-box-y (aref lines (1- i))))))))
    ;; 第一段折成多行；段内续行吃小数档，最后一行到第二段才吃整档。
    (is (>= (length distances) 2))
    (is (< (first distances) (car (last distances)))
        "段内的折行间距要小于段与段之间的间距")
    (is (= 16 (first distances)) "行高 14 + 行距 4 × 0.4（取整 2）")
    (is (= 18 (car (last distances))) "段间：行高 14 + 行距 4")))
