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
