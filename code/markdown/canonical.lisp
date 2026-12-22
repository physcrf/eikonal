;;; G6：整文档 canonical writer + 语义 shape。
;;;
;;; 这里只提供“影子”入口，不切换写路径：源码 → blocks → canonical Markdown；
;;; SHAPE 比较时忽略源码偏移/原文切片、行尾空块与 bullet 标记这类纯写法差异。
(cl:in-package #:eikonal.markdown)

(defparameter *markdown-block-profile*
  '((:blank . :supported)
    (:rule . :supported)
    (:heading . :supported)
    (:text . :supported)
    (:quote . :supported)
    (:bullet . :supported)
    (:numbered . :supported)
    (:task . :supported)
    (:table . :supported)
    (:code . :supported)
    (:indented-code . :supported)
    (:math-block . :supported)
    (:html . :preserve)
    (:link-definition . :preserve)
    (:unknown . :preserve))
  "块 kind → :SUPPORTED / :PRESERVE / :REJECT。

:PRESERVE 的块可以打开/规范写回，但 document 模式不提供“造这种节点”的命令；
:REJECT 的 kind 目前不存在，留给扩展 profile。")

(defun markdown-block-profile (kind)
  (or (cdr (assoc kind *markdown-block-profile*)) :reject))

(defun markdown-block-supported-p (kind)
  (eq (markdown-block-profile kind) :supported))

(defun markdown-block-preserved-p (kind)
  (eq (markdown-block-profile kind) :preserve))

(defun markdown-block-editable-p (kind)
  "Document 模式里能不能新建/结构编辑这种块；未知构造只能原样保留。"
  (markdown-block-supported-p kind))

(defun markdown-check-block-representable (block)
  "三层执行的统一检查：REJECT 的块立刻报错，不静默写丢。"
  (let ((kind (getf block :kind)))
    (when (eq (markdown-block-profile kind) :reject)
      (error "Markdown profile 不接受块 ~s。" kind))
    block))

(defparameter +canonical-shape-ignored-keys+
  '(:source :source-start :source-end :source-wrappers :raw :plain
    :fence-start :fence-end :block-start :block-end
    :fence-open-source :fence-close-source)
  "语义 shape 忽略的源码/位置键。")

(defun canonical-shape-value (value)
  (cond
    ((and (listp value) (keywordp (first value)))
     (canonical-shape-plist value))
    ((and (listp value) (listp (first value)))
     (mapcar #'canonical-shape-value value))
    (t value)))

(defun canonical-shape-plist (plist)
  (let ((result '()))
    (loop for (key value) on plist by #'cddr
          unless (member key +canonical-shape-ignored-keys+)
            do (setf result
                     (append result
                             (list key (canonical-shape-value value)))))
    result))

(defun canonical-unescape-table-text (text)
  "表格行列的纯文本比较时去掉 Markdown 反斜杠转义（`\*` 与 `*` 同义）。"
  (with-output-to-string (out)
    (loop with index = 0
          while (< index (length text))
          for character = (char text index)
          do (if (and (char= character #\\) 
                      (< (1+ index) (length text))
                      (member (char text (1+ index))
                              '(#\* #\_ #\` #\| #\[ #\] #\# #\+ #\- #\. #\! #\> #\< #\&)))
                 (progn (write-char (char text (1+ index)) out)
                        (incf index 2))
                 (progn (write-char character out)
                        (incf index))))))

(defun canonical-shape-block (block)
  (let ((shape (canonical-shape-plist block)))
    ;; bullet 的 +/*/- 只是写法；规范 writer 统一成 -。
    (when (eq (getf shape :kind) :bullet)
      (setf (getf shape :marker) "-"))
    ;; 表格行列是转义后的纯文本；`\*` 与 `*` 语义相同。
    (when (eq (getf shape :kind) :table)
      (setf (getf shape :header)
            (mapcar #'canonical-unescape-table-text (getf shape :header))
            (getf shape :rows)
            (mapcar (lambda (row)
                      (mapcar #'canonical-unescape-table-text row))
                    (getf shape :rows))))
    ;; 文件末尾的空代码行会被 canonical 输出裁掉。
    (when (and (eq (getf shape :kind) :indented-code)
               (listp (getf shape :text)))
      (let ((lines (copy-list (getf shape :text))))
        (loop while (and lines (string= (car (last lines)) ""))
              do (setf lines (butlast lines)))
        (setf (getf shape :text) lines)))
    shape))

(defun markdown-block-shape (blocks)
  "BLOCKS 的语义形状：去掉源码位置/原文，按块序列保留结构/文本/样式。"
  (let ((shapes (mapcar #'canonical-shape-block blocks)))
    ;; 文件末尾的空行不是内容；canonical 输出会去掉它。
    (loop while (and shapes (eq (getf (car (last shapes)) :kind) :blank))
          do (setf shapes (butlast shapes)))
    shapes))

(defun markdown-canonical-serialize (text)
  "TEXT → canonical Markdown（不经过 tree/document，G6a 的影子 writer）。"
  (markdown-serialize-blocks (markdown-blocks text) :prefer-source nil))

(defun markdown-canonical-shape (text)
  (markdown-block-shape (markdown-blocks text)))

(defun markdown-canonical-fixed-point-p (text)
  (let ((canonical (markdown-canonical-serialize text)))
    (and (string= canonical
                  (markdown-canonical-serialize canonical))
         (equal (markdown-canonical-shape text)
                (markdown-canonical-shape canonical)))))
