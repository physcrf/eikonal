;;; 帮助内容拼装：先攒 chunks，再一次性写进缓冲区；以及定义来源查询。
;;; 帮助链接/命令表见 HELP.LISP，主题渲染见 HELP-TOPICS.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 帮助内容的拼装：先攒 chunks，再一次性写进缓冲区
;;; ---------------------------------------------------------------------------
;;;
;;; 不边写边加装饰：链接的起止坐标要等到字符真正落进 buffer 之后才知道，而
;;; `ADD-DECORATION` 要的是 (行, 列)。先写文字、后补装饰，坐标只算一次。

(defstruct (help-output (:constructor make-help-output ()))
  (chunks '()))

(defun help-out-text (out string)
  "往 OUT 追加一段普通文字。"
  (when (and string (plusp (length string)))
    (push (list :text string) (help-output-chunks out)))
  out)

(defun help-out-line (out &optional (string ""))
  "往 OUT 追加一行（STRING 可以为空，只剩换行）。"
  (help-out-text out string)
  (help-out-text out (string #\Newline))
  out)

(defun help-out-format (out control &rest args)
  "按 FORMAT 往 OUT 追加文字（不自动换行）。"
  (help-out-text out (apply #'format nil control args)))

(defun help-out-link (out label target)
  "往 OUT 追加一段可点文字 LABEL，目标是 TARGET 这个主题 plist。"
  (push (list :link label target) (help-output-chunks out))
  out)

(defun help-out-title (out title)
  "写一个标题：文字进 :TITLE 块（rich-text 的 help-title face），下划线是普通文字。"
  (when (and title (plusp (length title)))
    (push (list :title title) (help-output-chunks out)))
  (help-out-text out (string #\Newline))
  (help-out-line out (make-string (length title) :initial-element #\=))
  (help-out-line out "")
  out)

(defun help-out-error (out string)
  "写一段错误色文字（用 rich-text 的 :error face，不另造颜色表）。"
  (when (and string (plusp (length string)))
    (push (list :error string) (help-output-chunks out)))
  out)

(defun help-out-field (out label value)
  "写一行 `  标签：值`。"
  (help-out-format out "  ~a：~a~%" label value)
  out)

(defun help-split-lines (text)
  "按换行切分 TEXT；保留空行（末尾没有换行时最后一段也保留）。"
  (loop with start = 0
        for newline = (position #\Newline text :start start)
        collect (subseq text start newline)
        while newline
        do (setf start (1+ newline))))

(defun help-string-indent (line)
  "LINE 的前导空格/制表符数；全空行给 NIL（不参与缩进计算）。"
  (when (plusp (length (string-trim '(#\Space #\Tab) line)))
    (or (position-if-not (lambda (char)
                           (member char '(#\Space #\Tab) :test #'char=))
                         line)
        (length line))))

(defun help-dedent (text)
  "把文档字符串按公共缩进左移，再去掉首尾空行。

CL 的文档字符串通常是「第一行顶格、后面几行缩进两格」。只把后续行按公共缩进左移，
第一行原样保留；这样既不会把排版弄坏，也不会在帮助缓冲区里留下一条深沟。"
  (let* ((lines (help-split-lines text))
         (first (first lines))
         (rest-lines (rest lines))
         (indent (or (loop for line in rest-lines
                           for this = (help-string-indent line)
                           when this minimize this)
                     0))
         (stripped
           (mapcar (lambda (line)
                     (let ((trimmed (string-right-trim '(#\Space #\Tab) line)))
                       (if (and (>= (length trimmed) indent)
                                (plusp (length (string-trim '(#\Space #\Tab)
                                                            trimmed))))
                           (subseq trimmed indent)
                           (string-trim '(#\Space #\Tab) trimmed))))
                   rest-lines))
         (all (append (when (and first
                                 (plusp (length (string-trim '(#\Space #\Tab)
                                                             first))))
                        (list (string-right-trim '(#\Space #\Tab) first)))
                      stripped)))
    (let ((trimmed (reverse all)))
      (loop while (and trimmed
                       (zerop (length (string-trim '(#\Space #\Tab)
                                                   (first trimmed)))))
            do (pop trimmed))
      (nreverse trimmed))))

(defun help-out-doc (out doc &optional (empty "（没有文档字符串）"))
  "把 DOC 写成缩进两格的段落。"
  (help-out-line out "文档：")
  (let ((lines (and doc (help-dedent doc))))
    (if lines
        (dolist (line lines)
          (help-out-format out "  ~a~%" line))
        (help-out-format out "  ~a~%" empty)))
  (help-out-line out "")
  out)

(defun help-symbol-string (symbol)
  "符号在帮助文本里的写法：小写、不带包名（Emacs 的 describe-* 也这样）。"
  (if (symbolp symbol)
      (string-downcase (symbol-name symbol))
      (format nil "~a" symbol)))

(defun help-prin1 (object &key (print-length 30) (print-level 8) (max-chars 4000))
  "把 OBJECT 打印成适合帮助缓冲区的一段字（有上限，坏对象也不让帮助炸掉）。"
  (let ((*print-length* print-length)
        (*print-level* print-level)
        (*print-circle* t)
        (*print-pretty* nil)
        (*print-readably* nil))
    (handler-case
        (let ((string (prin1-to-string object)))
          (if (> (length string) max-chars)
              (concatenate 'string (subseq string 0 max-chars) "…")
              string))
      (error () (format nil "#<~a>" (type-of object))))))

;;; ---------------------------------------------------------------------------
;;; 定义来源：哪个文件的哪一行
;;; ---------------------------------------------------------------------------

#+sbcl
(defun help-line-at-character-offset (path offset)
  "PATH 里字节偏移 OFFSET 所在的行号（从 1 开始）；算不出给 NIL。

  SBCL 的 `definition-source-character-offset` 是 UTF-8 **字节**偏移（中文注释的
  文件按字符算会跑偏），所以按字节数换行，不按字符。"
  (when (and path offset (probe-file path))
    (handler-case
        (with-open-file (in path :direction :input
                            :element-type '(unsigned-byte 8))
          (let* ((data (make-array (file-length in)
                                   :element-type '(unsigned-byte 8)))
                 (n (read-sequence data in))
                 (pos (min (max 0 offset) n)))
            (1+ (count 10 data :end pos))))
      (error () nil))))

#+sbcl
(defun help-definition-line-at-offset (path offset)
  "PATH 里偏移 OFFSET 之后第一个代码行的行号；算不出给 NIL。

  SBCL 的落点常在**前一个顶层形式的末尾**（换行处）或前面的空行/注释块上，不是
  `(` 本身：跳过空白与整行 `;` 注释，落到第一个代码字节，再按字节数换行。
  `buffer-text` 的偏移按字符算会落到 177 行，这样扫才落在 137 的 `(defun` 上。"
  (when (and path offset (probe-file path))
    (handler-case
        (with-open-file (in path :direction :input
                            :element-type '(unsigned-byte 8))
          (let* ((data (make-array (file-length in)
                                   :element-type '(unsigned-byte 8)))
                 (n (read-sequence data in))
                 (pos (min (max 0 offset) n)))
            (flet ((white-p (byte)
                     (member byte '(9 10 13 32))))
              (loop
                (loop while (and (< pos n) (white-p (aref data pos)))
                      do (incf pos))
                (if (and (< pos n) (= 59 (aref data pos)))   ; `;` 注释行
                    (progn
                      (loop while (and (< pos n) (/= 10 (aref data pos)))
                            do (incf pos))
                      (when (< pos n) (incf pos)))            ; 跳过换行
                    (return))))
            (1+ (count 10 data :end pos))))
      (error () nil))))

#-sbcl
(defun help-line-at-character-offset (path offset)
  (declare (ignore path offset))
  nil)

#-sbcl
(defun help-definition-line-at-offset (path offset)
  (declare (ignore path offset))
  nil)

(defun help-definition-source (thing)
  "THING（函数、类、包）的定义来源；SBCL 之外或拿不到时给 NIL。"
  #+sbcl
  (handler-case (sb-introspect:find-definition-source thing)
    (error () nil))
  #-sbcl
  (declare (ignore thing))
  #-sbcl
  nil)

(defun help-definition-line-by-search (path symbol)
  "PATH 里 SYMBOL 的定义行：按 `(defgeneric name` / `(defun name` / `(defmethod name`
找第一处。

SBCL 对 generic function 的 DEFINITION-SOURCE 只给文件、不给 CHARACTER-OFFSET，
`HELP-DEFINITION-LINE-AT-OFFSET` 于是拿不到行号；xref 要跳定义，退一步按名字找。
"
  (when (and path symbol)
    (let ((name (string-downcase (symbol-name symbol))))
      (handler-case
          (with-open-file (in path :external-format :utf-8)
            (loop for text = (read-line in nil nil)
                  for number from 1
                  while text
                  when (and (search name (string-downcase text))
                            (or (search "(defgeneric " (string-downcase text))
                                (search "(defun " (string-downcase text))
                                (search "(defmethod " (string-downcase text))))
                    return number))
        (error () nil)))))

(defun help-source-info (thing)
  "THING 的来源：返回 (VALUES 路径 字符偏移 行号)；没有就给 NIL。

只有真的拿到了路径才算「有来源」；`SB-INTROSPECT` 对没编译调试信息的函数会给出
路径 NIL 的结构，那种不拿来骗人。"
  #+sbcl
  (let ((source (help-definition-source thing)))
    (when source
      (let ((path (with-noted-errors ()
                    (sb-introspect:definition-source-pathname source)))
            (offset (with-noted-errors ()
                      (sb-introspect:definition-source-character-offset source))))
        (when path
          (values path offset
                  (and offset (help-definition-line-at-offset path offset)))))))
  #-sbcl
  (declare (ignore thing))
  #-sbcl
  nil)

(defun help-symbol-source-info (symbol &key (kind :any))
  "SYMBOL 的来源；按 KIND 选一个「东西」去问内省。

命令优先问 COMMAND-SOURCE 注册表（顶层 DEFINE-COMMAND 的所在文件，见
HELP-COMMAND-SOURCE-LINE）；其余函数走函数对象、类/模式走类对象。"
  (let ((command-source (and (member kind '(:function :anything :any) :test #'eq)
                             (with-noted-errors () (command-source-string symbol)))))
    (cond
      (command-source
       (values command-source nil (help-command-source-line symbol)))
      (t
       (let ((thing (case kind
                      (:function (and (fboundp symbol) (symbol-function symbol)))
                      (:class (find-class symbol nil))
                      (:mode (find-class symbol nil))
                      (otherwise
                       (cond ((fboundp symbol) (symbol-function symbol))
                             ((find-class symbol nil))
                             (t nil))))))
         (when thing
           (multiple-value-bind (path offset line)
               (help-source-info thing)
             ;; generic function 有文件没偏移：按名字退回找定义行。
             (if (and path (null line))
                 (values path offset
                         (help-definition-line-by-search path symbol))
                 (values path offset line)))))))))

(defun help-out-source (out symbol &key (kind :any))
  "给 SYMBOL 写一行「定义于」；有来源就把它做成可点的链接。"
  (multiple-value-bind (path offset line)
      (help-symbol-source-info symbol :kind kind)
    (cond (path
           (help-out-text out "  定义于：")
           (help-out-link out (format nil "~a~@[:~a~]"
                                      (file-namestring path) line)
                          (list :source path offset line))
           (help-out-format out "（~a）~%" (namestring path)))
          ((and (eq kind :function) (command-source-string symbol))
           (help-out-field out "定义于" (command-source-string symbol)))
          (t
           (help-out-field out "定义于" "（SBCL 没有记录来源）"))))
  out)

#+sbcl
(defun help-function-signature (symbol)
  "SYMBOL 的 lambda list，写成可读的一行；拿不到给 NIL。"
  (when (fboundp symbol)
    (handler-case
        (let ((lambda-list (sb-introspect:function-lambda-list
                            (symbol-function symbol))))
          (format nil "~s" lambda-list))
      (error () nil))))

#-sbcl
(defun help-function-signature (symbol)
  (declare (ignore symbol))
  nil)

