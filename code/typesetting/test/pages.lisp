;;; 分页：P6 的「页面构建」验收（write/read 都不改编辑滚动语义）。
(in-package #:eikonal.typesetting.tests)

(def-suite :typesetting/pages :in :typesetting)

(in-suite :typesetting/pages)

(defun page-test-layout (heights)
  "按 HEIGHTS 造一个行盒 layout；Y 依次累加。"
  (make-layout
   :lines (coerce
           (loop for height in heights
                 for y = 0.0 then (+ y previous)
                 for previous = height
                 collect (make-line-box :height height :y y))
           'vector)))

(test page-splits-by-height
  (let* ((layout (page-test-layout '(4 4 4 4)))
         (pages (paginate layout 10)))
    (is (= 2 (length pages)))
    (is (= 0 (page-start-line (first pages))))
    (is (= 2 (page-end-line (first pages))))
    (is (= 2 (page-start-line (second pages))))
    (is (= 4 (page-end-line (second pages))))))

(test pages-cover-every-line-once
  (let* ((layout (page-test-layout '(3 3 3 3 3 3)))
         (pages (paginate layout 7)))
    (is (= (length (layout-lines layout))
           (reduce #'+ pages :key (lambda (page)
                                    (- (page-end-line page)
                                       (page-start-line page)))))
    (loop for (a b) on pages
          while b
          do (is (= (page-end-line a) (page-start-line b)))))))

(test tall-line-owns-a-page
  (let* ((layout (page-test-layout '(2 20 2)))
         (pages (paginate layout 10)))
    (is (= 3 (length pages)))
    (is (= 1 (page-start-line (second pages))))
    (is (= 2 (page-end-line (second pages))))))

(test empty-layout-still-has-one-page
  (let ((pages (paginate (page-test-layout '()) 10)))
    (is (= 1 (length pages)))
    (is (= 0 (page-start-line (first pages))))
    (is (= 0 (page-end-line (first pages))))))

(test page-lookup
  (let* ((layout (page-test-layout '(4 4 4 4)))
         (pages (paginate layout 10)))
    (is (eq (first pages) (layout-page-at-line pages 0)))
    (is (eq (second pages) (layout-page-at-line pages 3)))
    (is (eq (first pages) (layout-page-at-y pages 1.0)))
    (is (eq (second pages) (layout-page-at-y pages 9.0)))))
