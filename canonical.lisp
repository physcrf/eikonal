;;; G6：整文档 canonical writer + 语义 shape。
;;;
;;; 这里只提供“影子”入口，不切换写路径：源码 → blocks → canonical Markdown；
;;; SHAPE 比较时忽略源码偏移/原文切片、行尾空块与 bullet 标记这类纯写法差异。
(cl:in-package #:eikonal.markdown)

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

(defun canonical-shape-block (block)
  (let ((shape (canonical-shape-plist block)))
    ;; bullet 的 +/*/- 只是写法；规范 writer 统一成 -。
    (when (eq (getf shape :kind) :bullet)
      (setf (getf shape :marker) "-"))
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
