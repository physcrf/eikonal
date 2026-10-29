;;; 固定度量的字符宽/CJK/行高。
(in-package #:eikonal.typesetting.tests)

(def-suite :typesetting/fixed-metrics :in :typesetting)

(in-suite :typesetting/fixed-metrics)

(test advances
  (let ((metrics (make-fixed-metrics)))
    (is (equalp (advances-for-string metrics "ab")
                #(8.0 8.0)))
    (is (equalp (advances-for-string metrics "中a")
                #(16.0 8.0)))))

(test measure
  (let ((metrics (make-fixed-metrics)))
    (multiple-value-bind (width ascent descent advances)
        (measure-run metrics nil "abc")
      (is (= width 24.0))
      (is (= ascent 11.0))
      (is (= descent 3.0))
      (is (= (length advances) 3)))))

(test style-defaults
  (let ((metrics (make-fixed-metrics)))
    (is (= 11.0 (style-ascent metrics nil)))
    (is (= 3.0 (style-descent metrics nil)))
    (is (= 14.0 (style-height metrics nil)))))
