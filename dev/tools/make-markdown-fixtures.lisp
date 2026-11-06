;;; 生成 UD1 的 Markdown fixture 清单（Stage 0.5）。
;;;
;;;   sbcl --non-interactive --load dev/tools/make-markdown-fixtures.lisp
;;;
;;; 输出到 dev/fixtures/markdown/*.md（.gitignore 里，不入库）+ manifest.sexp。
;;; 每个 fixture 都是**逐字节**写出的（CRLF、BOM 都用真实字符），保证
;;; parse→serialize 的往返判据（UD1 G1）能拿它们当证据：
;;;
;;;   * 表格：对齐、转义竖线、空单元格、首尾竖线
;;;   * 围栏：语言标注、围栏里的反引号、嵌套缩进
;;;   * 行内：粗体/斜体/行内代码/行内公式/图片
;;;   * HTML：块级与行内原样（不认识的语法要落 :raw，不能丢字节）
;;;   * 引用式链接：定义行 + 两处引用
;;;   * CRLF / BOM：不归一化，原样保留
;;;   * 嵌套列表：有序/无序/任务、缩进层级
;;;   * 混合：一段里同时出现标题、引用、表格、围栏
;;;
;;; manifest.sexp 记 name/description/bytes/fnv（FNV-1a 64，够做「生成过没有、
;;; 有没有被手改」的机械对照；不是加密摘要）。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *out-dir*
  (merge-pathnames "fixtures/markdown/"
                   (uiop:pathname-parent-directory-pathname
                    (uiop:pathname-directory-pathname *load-truename*)))
  "dev/fixtures/markdown/；整个 dev/fixtures/ 在 .gitignore 里。")

(defun line (text)
  "TEXT 后面补一个换行（fixture 里行尾一律显式写，避免和 CRLF 用例混淆）。"
  (format nil "~a~%" text))

(defparameter *fixtures*
  (list
   (list "table.md"
         "表格：对齐、转义竖线、空单元格、首尾竖线"
         (with-output-to-string (s)
           (write-string "| 左 | 中 | 右 | 空 |
" s)
           (write-string "| :--- | :---: | ---: | --- |
" s)
           (write-string "| a \\| b | `c` | 1 |  |
" s)
           (write-string "|  | **d** | 22 | x |
" s)))
   (list "fence.md"
         "围栏：语言标注、围栏内的反引号、缩进"
         (with-output-to-string (s)
           (write-string "```lisp
(defun f (x)
  `(a ,x))
```
" s)
           (write-string "
~~~text
~~~
~~~
" s)))
   (list "inline.md"
         "行内：粗体/斜体/行内代码/行内公式/图片"
         (line "**粗** 与 *斜* 与 `code` 与 $x^2$ 与 ![alt](img.png) 与 [链接](https://example.com)。"))
   (list "html.md"
         "HTML：块级与行内原样保留"
         (with-output-to-string (s)
           (write-string "<div class=\"x\">
" s)
           (write-string "行内 <b>粗</b> 与 <!-- 注释 --> 原样。
" s)
           (write-string "</div>
" s)))
   (list "reference-links.md"
         "引用式链接：定义行 + 两处引用"
         (with-output-to-string (s)
           (write-string "见 [一][a] 与 [二][b]。
" s)
           (write-string "
" s)
           (write-string "[a]: https://example.com/a
" s)
           (write-string "[b]: https://example.com/b \"标题\"
" s)))
   (list "crlf.md"
         "CRLF 行尾：不归一化"
         (format nil "第一行~c~%第二行~c~%第三行~c~%"
                 #\Return #\Return #\Return))
   (list "bom.md"
         "UTF-8 BOM：原样保留"
         (concatenate 'string (string (code-char #xFEFF))
                      "# 带 BOM 的标题" (string #\Newline)))
   (list "nested-list.md"
         "嵌套列表：有序/无序/任务"
         (with-output-to-string (s)
           (write-string "- 一
" s)
           (write-string "  - 一甲
" s)
           (write-string "    - 一甲一
" s)
           (write-string "- [ ] 待办
" s)
           (write-string "- [x] 已办
" s)
           (write-string "1. 有序
" s)
           (write-string "   1. 有序甲
" s)))
   (list "mixed.md"
         "混合：标题、引用、表格、围栏同篇"
         (with-output-to-string (s)
           (write-string "# 标题
" s)
           (write-string "
" s)
           (write-string "> 引用一行
" s)
           (write-string "
" s)
           (write-string "| a | b |
" s)
           (write-string "| --- | --- |
" s)
           (write-string "| 1 | 2 |
" s)
           (write-string "
" s)
           (write-string "```
(foo)
```
" s)))))

(defun fnv1a-64 (string)
  "字符串的 FNV-1a 64 位（按字符码，够做变更对照）。"
  (let ((hash #xCBF29CE484222325))
    (loop for character across string
          do (setf hash (logand (* hash #x100000001B3) #xFFFFFFFFFFFFFFFF))
             (setf hash (logxor hash (char-code character)))
             (setf hash (logand (* hash #x100000001B3) #xFFFFFFFFFFFFFFFF)))
    (format nil "~16,'0x" hash)))

(ensure-directories-exist (merge-pathnames "manifest.sexp" *out-dir*))

(let ((manifest '()))
  (dolist (fixture *fixtures*)
    (destructuring-bind (name description content) fixture
      (let ((path (merge-pathnames name *out-dir*)))
        (with-open-file (out path :direction :output :if-exists :supersede
                                  :if-does-not-exist :create
                                  :external-format :utf-8)
          (write-string content out))
        (push (list :name name
                    :description description
                    :bytes (length content)
                    :fnv (fnv1a-64 content))
              manifest))))
  (setf manifest (nreverse manifest))
  (let ((path (merge-pathnames "manifest.sexp" *out-dir*)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :if-does-not-exist :create
                              :external-format :utf-8)
      (let ((*print-pretty* t) (*print-case* :downcase))
        (prin1 (list :format 1 :count (length manifest) :files manifest) out)
        (terpri out))))
  (format t "~&@@@ 已生成 ~d 个 Markdown fixture → ~a~%" (length *fixtures*) *out-dir*)
  (format t "~&@@@ 清单：~{~a~^, ~}~%" (mapcar #'first *fixtures*))
  (finish-output))
