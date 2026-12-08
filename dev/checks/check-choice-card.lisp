(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))
(load (merge-pathnames "support.lisp" *load-truename*))

(let* ((rows '(("【午饭】午饭吃什么？" :title nil nil)
               ("▸ 1. 面" :option t 0)
               ("    汤面，热的" :detail nil nil)))
       (block (eikonal.editor.chat:question-choice-card-nodes rows)))
  (check "选择框是一个 :card 块"
         (and (eq (eikonal.document:node-kind block) :block)
              (eq (eikonal.document:node-block-kind block) :card)))
  (check "卡片 children 仍是 text-run + line-break"
         (= 5 (length (eikonal.document:node-children block))))
  (check "卡片 padding 跟 UI 字号走"
         (= (eikonal.editor.chat:question-choice-ui-size 0.86)
            (getf (eikonal.document:node-attributes block) :padding)))
  (check "选择框卡片带 :choice-p"
         (getf (getf (eikonal.document:node-attributes block) :decorations)
               :choice-p))
  (check "选择框记录行号 -> 选项号"
         (equal '((1 . 0))
                (getf (getf (eikonal.document:node-attributes block)
                            :decorations)
                      :choice-rows)))
  (check "标题/高亮行仍是 text-run（可复制）"
         (let ((first-child (first (eikonal.document:node-children block))))
           (eq (eikonal.document:node-kind first-child) :text)))
  (check "选项行带 choice-index（点击可选中）"
         (let ((option (third (eikonal.document:node-children block))))
           (= 0 (getf (eikonal.document:node-attributes option)
                      :choice-index)))))

;; 真的排版：card-box 带行几何，行色带可按 geometry 画。
(let* ((block (eikonal.editor.chat:question-choice-card-nodes
               '(("Q" :title nil nil) ("A" :option t 0))))
       (document (eikonal.document:make-simple-document :nodes (list block)))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics) :width 200))
       (line (aref (eikonal.typesetting:layout-lines layout) 0))
       (box (first (eikonal.typesetting:line-box-boxes line))))
  (check "选择框排版成 card-box"
         (typep box 'eikonal.typesetting:card-box))
  (check "选择框有行几何供色带使用"
         (= 2 (length (eikonal.typesetting:card-box-row-geometry box)))))
;; 空白区域按行几何命中：第 1/2 行可选，卡片外不选。
(let* ((rows '(("Q" :title nil nil)
               ("Option A" :option t 0)
               ("Option B" :option nil 1)))
       (block (eikonal.editor.chat:question-choice-card-nodes rows))
       (document (eikonal.document:make-simple-document :nodes (list block)))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics) :width 300))
       (line (aref (eikonal.typesetting:layout-lines layout) 0))
       (card (find-if (lambda (b) (typep b 'eikonal.typesetting:card-box))
                      (eikonal.typesetting:line-box-boxes line)))
       (geom (eikonal.typesetting:card-box-row-geometry card))
       (choice-rows (getf (eikonal.typesetting:card-box-decorations card)
                          :choice-rows)))
  (check "卡片记录行号到选项号的映射"
         (equal '((1 . 0) (2 . 1)) choice-rows))
  (check "空白行命中第 1 个选项"
         (= 0 (eikonal.editor.surface:document-surface-card-choice-at-pixel
               layout 20 (+ (eikonal.typesetting:line-box-y line)
                            (car (aref geom 1)) 2))))
  (check "空白行命中第 2 个选项"
         (= 1 (eikonal.editor.surface:document-surface-card-choice-at-pixel
               layout 20 (+ (eikonal.typesetting:line-box-y line)
                            (car (aref geom 2)) 2))))
  (check "卡片外不命中"
         (null (eikonal.editor.surface:document-surface-card-choice-at-pixel
                layout 20 200))))

(report-audit :label "选择框卡片")
