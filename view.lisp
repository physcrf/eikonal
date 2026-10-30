;;; Markdown 视图：行级分类 + 行级 text style。
;;;
;;; 这是 MVP：标题、引用、列表项、围栏、分隔线各有自己的行样式；行内标记
;;; （粗体/斜体/行内代码/链接）留给下一遍 decoration。围栏内部的行暂按普通行画，
;;; 因为那需要跨行状态；先把“模式 + 文件类型 + 视图”这条插件路跑通。
(cl:in-package #:eikonal.markdown)

(defun markdown-heading-level (text)
  "TEXT 是 ATX 标题时返回 1..6，否则 NIL。"
  (let* ((trimmed (string-left-trim '(#\Space #\Tab) text))
         (length (length trimmed)))
    (when (plusp length)
      (let ((level 0))
        (loop for index below length
              while (char= (char trimmed index) #\#)
              do (incf level))
        (when (and (<= 1 level 6)
                   (or (= level length)
                       (member (char trimmed level) '(#\Space #\Tab)
                               :test #'char=)))
          level)))))

(defun markdown-code-fence-p (text)
  "TEXT 是不是一条围栏（``` 或 ~~~，允许前导空白）。"
  (let ((trimmed (string-left-trim '(#\Space #\Tab) text)))
    (or (and (>= (length trimmed) 3)
             (string= trimmed "```" :end1 3 :end2 3))
        (and (>= (length trimmed) 3)
             (string= trimmed "~~~" :end1 3 :end2 3)))))

(defun markdown-blockquote-p (text)
  (let ((trimmed (string-left-trim '(#\Space #\Tab) text)))
    (and (plusp (length trimmed))
         (char= (char trimmed 0) #\>))))

(defun markdown-list-item-p (text)
  "无序列表（-/*/+ 后跟空白）或有序列表（数字 + . 或 ) 后跟空白）。"
  (let ((trimmed (string-left-trim '(#\Space #\Tab) text)))
    (and (>= (length trimmed) 2)
         (let ((first (char trimmed 0)))
           (cond ((member first '(#\- #\* #\+) :test #'char=)
                  (member (char trimmed 1) '(#\Space #\Tab) :test #'char=))
                 ((digit-char-p first)
                  (let ((index 1))
                    (loop while (and (< index (length trimmed))
                                     (digit-char-p (char trimmed index)))
                          do (incf index))
                    (and (< (1+ index) (length trimmed))
                         (member (char trimmed index) '(#\. #\))
                                 :test #'char=)
                         (member (char trimmed (1+ index))
                                 '(#\Space #\Tab)
                                 :test #'char=))))
                 (t nil))))))

(defun markdown-horizontal-rule-p (text)
  "三个以上相同的 -、* 或 _，中间允许空白。"
  (let* ((trimmed (string-trim '(#\Space #\Tab) text))
         (length (length trimmed)))
    (when (>= length 3)
      (let ((char (char trimmed 0)))
        (and (member char '(#\- #\* #\_) :test #'char=)
             (every (lambda (one)
                      (or (char= one char)
                          (member one '(#\Space #\Tab) :test #'char=)))
                    trimmed))))))

(defun markdown-line-kind (text)
  "把一行 Markdown 归成 :HEADING / :CODE-FENCE / :BLOCKQUOTE / :LIST /
:RULE / :BODY。界面和审计都读这一份分类。"
  (cond ((markdown-heading-level text) :heading)
        ((markdown-code-fence-p text) :code-fence)
        ((markdown-blockquote-p text) :blockquote)
        ((markdown-list-item-p text) :list)
        ((markdown-horizontal-rule-p text) :rule)
        (t :body)))

(defun markdown-line-text-style (line-number contents)
  "给 LINE-NUMBER 这一行选 text style；CONTENTS 是 cluffer 的 item 向量。

字体不再写死在这里，而是查 markdown-* face：主题可以只换颜色，也可以换字体/字号。"
  (declare (ignore line-number))
  (let* ((text (with-output-to-string (out)
                 (map nil (lambda (item)
                            (write-char (if (characterp item) item #\Space)
                                        out))
                      contents)))
         (kind (markdown-line-kind text))
         (face (ecase kind
                 (:heading :markdown-heading)
                 (:code-fence :markdown-code)
                 (:blockquote :markdown-blockquote)
                 ((:list :rule :body) :markdown-body))))
    (theme-face-text-style face
                           (eikonal.clim:make-text-style :fix :roman :normal))))

(defclass markdown-syntax-view (line-cache-view)
  ()
  (:documentation "Markdown 的语法视图；CLIM 视图由下面的 MAKE-EIKONAL.CLIM.VIEW 造。"))

(defclass markdown-view (fundamental-view)
  ()
  (:documentation "给 Markdown 行选字体的 fundamental 视图。"))

(defmethod make-eikonal.clim.view ((view markdown-syntax-view))
  (make-instance 'markdown-view
                 :output-history (analyzer view)
                 :eikonal.view view
                 :text-style-function #'markdown-line-text-style))
