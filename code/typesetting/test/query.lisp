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

(test object-box-carries-node-index
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-text-run "a")
                                 (eikonal.document:make-inline-object 42)
                                 (eikonal.document:make-text-run "b"))))
         (layout (typeset-document document (make-fixed-metrics) :width 100))
         (boxes (layout-boxes-in layout 0 100))
         (object-box (find-if (lambda (box) (not (text-box-p box))) boxes)))
    (is (not (null object-box)))
    (is (= 1 (nth-value 0 (layout-position-at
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
                  :paragraph-style (lambda (nodes width)
                                     (declare (ignore nodes))
                                     (list :align :right
                                           :align-width width
                                           :group :probe))))
         (line (aref (layout-lines layout) 0))
         (box (first (line-box-boxes line))))
    (is (plusp (box-x box)))
    (multiple-value-bind (x y)
        (layout-caret layout (eikonal.document:make-document-position 0 0))
      (declare (ignore y))
      (is (= (box-x box) x)))
    ;; 行首那片空白不在任何盒里：不回答位置（由 near 版本夹到行首）。
    (is (null (nth-value 0 (layout-position-at layout 0 (line-box-y line)))))
    ;; 点在盒上：第一个字符。
    (is (= 0 (nth-value 1 (layout-position-at
                           layout (+ (box-x box) 1) (line-box-y line)))))))
