;;; 审计：Markdown 块的源码区间（UD1 Stage 2.1）。
;;;
;;;   sbcl --non-interactive --load tests/check-markdown-spans.lisp
;;;
;;; 目标：`markdown-blocks` 给每个块记的 `:SOURCE-START` / `:SOURCE-END` 必须
;;;   * 落在原文边界内，按顺序不重叠；
;;;   * `(subseq text start end)` 恰好等于块的 `:SOURCE`（raw 保真的基础）；
;;;   * 端点对齐行边界（不会切在行中间）；
;;;   * CRLF / BOM 不参与块文本，但偏移要跳过它们。
;;;
;;; 这一层不做最小重写（Stage 2.3 才做）；这里只保证「编辑能定位到块」。
(cl:in-package #:cl-user)

(load (merge-pathnames "../../eikonal/dev/bootstrap.lisp" *load-truename*))

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *repo-directory*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(defparameter *workspace*
  (uiop:pathname-parent-directory-pathname *repo-directory*))

(asdf:initialize-source-registry
 `(:source-registry
   (:tree ,*workspace*)
   :inherit-configuration))
(asdf:load-asd (merge-pathnames "eikonal.markdown.asd" *repo-directory*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.markdown" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

;;; ---------------------------------------------------------------------------
;;; fixtures
;;; ---------------------------------------------------------------------------

(defparameter *fixtures*
  `(("段落+空行" . ,(format nil "第一段~%~%第二段~%"))
    ("标题/列表/引用" . ,(format nil "# 标题~%- 一~%  - 二~%> 引用~%"))
    ("表格" . ,(format nil "| a | b |~%| --- | --- |~%| 1 | 2 |~%"))
    ("围栏" . ,(format nil "```lisp~%(foo)~%```~%~%after~%"))
    ("缩进代码" . ,(format nil "    foo~%    bar~%~%"))
    ("行内公式/链接" . ,(format nil "a $x$ b [l](u) [r][ref]~%[ref]: https://x~%"))
    ("CRLF" . ,(format nil "一~c~%二~c~%" #\Return #\Return))
    ("BOM" . ,(concatenate 'string (string (code-char #xFEFF))
                           "# 带 BOM" (string #\Newline)))
    ("HTML" . ,(format nil "<div>~%x~%</div>~%~%para~%"))
    ("只有空白" . ,(format nil "~%~%"))))

(defun line-starts (text)
  "每一行在 TEXT 里的起点下标（行尾换行/CR 之前）。"
  (let ((starts (list 0))
        (length (length text)))
    (loop for i below length
          when (char= (char text i) #\Newline)
            do (push (1+ i) starts))
    (nreverse starts)))

(defun fence-delimiter-line-p (line)
  "行首（去空白后）是 ``` 或 ~~~：围栏的开/闭行，不算正文块。"
  (let ((trimmed (string-trim '(#\Space #\Tab) line)))
    (or (and (>= (length trimmed) 3)
             (every (lambda (character) (char= character #\`))
                    (subseq trimmed 0 3)))
        (and (>= (length trimmed) 3)
             (every (lambda (character) (char= character #\~))
                    (subseq trimmed 0 3))))))

(defun bom-prefix-length (text)
  "TEXT 开头的 UTF-8 BOM 占几个字符（0 或 1）。"
  (if (and (plusp (length text))
           (char= (code-char #xFEFF) (char text 0)))
      1
      0))

(defun line-boundary-p (text offset)
  "OFFSET 是不是行边界：BOM 之后、0、文本末尾、换行之后、或行尾（换行/CR 之前）。"
  (or (zerop offset)
      (= offset (bom-prefix-length text))
      (= offset (length text))
      (char= (char text offset) #\Newline)
      (and (plusp offset) (char= (char text (1- offset)) #\Newline))
      ;; 行尾带 CR 时，end 落在 CR 之前；CR 之后紧跟换行。
      (and (plusp offset) (char= (char text (1- offset)) #\Return))
      (and (< offset (length text)) (char= (char text offset) #\Return))))

;;; ---------------------------------------------------------------------------
;;; 区间本身
;;; ---------------------------------------------------------------------------

(dolist (fixture *fixtures*)
  (let* ((name (car fixture))
         (text (cdr fixture))
         (blocks (eikonal.markdown:markdown-blocks text)))
    (check (format nil "~a：解析出块" name) (plusp (length blocks)))
    (let ((previous-end 0))
      (dolist (block blocks)
        (let ((start (getf block :source-start))
              (end (getf block :source-end))
              (source (getf block :source)))
          (check (format nil "~a：~a 块带区间" name (getf block :kind))
                 (and (integerp start) (integerp end))
                 (format nil "~s..~s" start end))
          (when (and (integerp start) (integerp end))
            (check (format nil "~a：~a 区间在原文内且有序"
                           name (getf block :kind))
                   (and (<= 0 start) (<= start end) (<= end (length text))
                        (>= start previous-end))
                   (format nil "~s..~s previous=~s" start end previous-end))
            (check (format nil "~a：~a 区间切出来就是 :SOURCE"
                           name (getf block :kind))
                   (and source (string= source (subseq text start end)))
                   (format nil "~s vs ~s" (and source (subseq text start end))
                           source))
            (check (format nil "~a：~a 端点对齐行边界"
                           name (getf block :kind))
                   (and (line-boundary-p text start)
                        (line-boundary-p text end))
                   (format nil "~s..~s" start end))
            (setf previous-end end)))))
    ;; 非空块必须覆盖除围栏闭合行之外的正文：用「行首非空且不是闭合围栏」的行
    ;; 落到某个块区间里来近似。
    (let ((starts (line-starts text))
          (spans (loop for block in blocks
                       collect (cons (getf block :source-start)
                                     (getf block :source-end)))))
      (loop for start in starts
            for line = (subseq text start
                               (or (position #\Newline text :start start)
                                   (length text)))
            ;; BOM 不算正文：第一行的起始偏移和文本都从它后面比。
            for bom = (if (zerop start) (bom-prefix-length text) 0)
            for trimmed = (string-trim '(#\Space #\Tab #\Return)
                                       (subseq line bom))
            unless (or (zerop (length trimmed))
                       (fence-delimiter-line-p trimmed))
              do (check (format nil "~a：行 ~s 被某个块覆盖" name trimmed)
                        (loop for (span-start . span-end) in spans
                              thereis (and span-start span-end
                                           (<= span-start (+ start bom))
                                           (>= span-end (+ start bom))))))
      ;; 空块（:BLANK）允许零长度区间；但它们的区间必须落在行首。
      (dolist (block blocks)
        (when (eq (getf block :kind) :blank)
          (check (format nil "~a：空块的零长度区间在行边界" name)
                 (line-boundary-p text (getf block :source-start))
                 (format nil "~s" (getf block :source-start))))))))

;;; ---------------------------------------------------------------------------
;;; BOM / CRLF 的偏移
;;; ---------------------------------------------------------------------------
;;;
;;; BOM 和行尾 CR 属于文件字节，不属于渲染内容；现在的做法是让它们留在第一块的 raw
;;; 里（BOM）或落在块的区间之外（CR）。两种都能在未编辑时逐字节往返 —— 这里检查
;;; 「BOM 不丢、CR 不混进块文本、偏移不因此错位」。

(let* ((text (concatenate 'string (string (code-char #xFEFF))
                          "# t" (string #\Newline)))
       (block (first (eikonal.markdown:markdown-blocks text))))
  (check "BOM：第一块从 1 开始（BOM 不算正文）"
         (eql 1 (getf block :source-start))
         (format nil "start=~s" (getf block :source-start)))
  (check "BOM：块 raw 不带 BOM"
         (not (search (string (code-char #xFEFF)) (getf block :source))))
  (check "BOM：整篇未编辑往返仍逐字节相同"
         (string= text
                  (eikonal.document:document-serialize
                   (eikonal.document:document-parse text :markdown) :markdown))))

(let* ((text (format nil "a~c~%b~c~%" #\Return #\Return))
       (blocks (eikonal.markdown:markdown-blocks text)))
  (check "CRLF：两行正文 + 末尾空行"
         (eql 3 (length blocks))
         (format nil "~d" (length blocks)))
  (check "CRLF：第一块区间不含 CR"
         (and (eql 0 (getf (first blocks) :source-start))
              (eql 1 (getf (first blocks) :source-end))))
  (check "CRLF：第二块起点跳过 CRLF"
         (eql 3 (getf (second blocks) :source-start))
         (format nil "~s" (getf (second blocks) :source-start))))

;;; ---------------------------------------------------------------------------
;;; 报告
;;; ---------------------------------------------------------------------------

(format t "~&@@@ 源码区间检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ MARKDOWN-SPANS ~d 项，失败 ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
