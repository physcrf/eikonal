;;; 书 → LaTeX 的结构导出（BK1 P4 第一片）。
;;;
;;; 目标不是完整排版保真，而是 P4 的「book 类 + \include 结构」：每个外置章写一个
;;; .tex，主文件 \include 它们；内联章/节按 heading level 写 \chapter/\section。
;;; 公式用 eikonal.math 的 FORMULA->LATEX，链接用 \href；图片/表格等未覆盖的形式
;;; 写成注释，不静默丢内容。
(cl:in-package #:eikonal.eikon)

(defvar *eikon-export-document* nil)
(defvar *eikon-export-index* nil)

(defparameter *eikon-latex-engine* "xelatex"
  "LaTeX engine used by EIKON-EXPORT-PDF.

XeLaTeX is the default because styles emit Chinese cross-reference/caption text
(``图 1``/``式 (1)``); pdfLaTeX cannot compile those without extra CJK setup.
Set this to \"pdflatex\" for an ASCII-only document if XeLaTeX is unavailable.")

(defvar *eikon-latex-citations* :hyperlink
  "引用通道：:HYPERLINK（XR1 默认，字面号 + \\hyperlink）或 :CITE（\\cite）。

只有显式给 :CITE 时才换写法；默认路径保持 XR1 的字节级输出。")

(defvar *eikon-latex-chapter-p* nil
  "当前正在写外置章文件（\\include 的目标）时为 T。")

(defvar *eikon-latex-bibliography-skipped-p* nil
  ":CITE 模式下章文件里的文献表被推迟到主文件的标记。")

(defvar *eikon-latex-assets* nil
  "IMG-R5：EQ 哈希表，图像对象 → IMAGE-OBJECT-LATEX-ASSET 返回的 plist。

导出前先统一生成/复制 assets，再写 .tex；缺文件或转换失败就中止，不留半坏 .tex。")

(defvar *eikon-latex-appendix-emitted-p* nil
  "本份导出是否已经写过 \\appendix；整份文档只写一次。")

(defun eikon-latex-image-objects (document)
  "DOCUMENT 里的 figure 与裸 image-object，按文档顺序去重。"
  (let ((seen '())
        (result '()))
    (dolist (object (append (eikonal.document:document-objects
                             document :type 'figure-object)
                            (eikonal.document:document-objects
                             document :type 'eikonal.image:image-object)))
      (let ((image (if (typep object 'figure-object)
                       (figure-image object)
                       object)))
        (unless (member image seen :test #'eq)
          (push image seen)
          (push image result))))
    (nreverse result)))

(defun eikon-latex-prepare-assets (document directory)
  "为 DOCUMENT 里的所有图像生成 assets；返回 EQ 哈希（image-object → plist）。"
  (let ((assets (make-hash-table :test #'eq)))
    (dolist (image (eikon-latex-image-objects document))
      (setf (gethash image assets)
            (eikonal.image:image-object-latex-asset image directory)))
    assets))

(defun eikon-latex-image-asset (object)
  (and *eikon-latex-assets* (gethash object *eikon-latex-assets*)))

(defun eikon-latex-includegraphics-options (object &key default-width)
  "OPTIONS 字符串（page=N / width=...）；没有给 NIL。"
  (let* ((asset (eikon-latex-image-asset object))
         (page (getf asset :page))
         (width (or (eikonal.image:image-object-width object) default-width))
         (parts '()))
    (when page
      (push (format nil "page=~d" page) parts))
    (when width
      (push (format nil "width=~a"
                    (if (and (numberp width) (<= width 1))
                        (format nil "~a\\linewidth" width)
                        (if (numberp width)
                            (format nil "~dbp" width)
                            width)))
            parts))
    (when parts
      (format nil "~{~a~^,~}" (nreverse parts)))))

(defun eikon-latex-image-path (object)
  (let ((asset (eikon-latex-image-asset object)))
    (or (getf asset :path)
        (let ((source (eikonal.image:image-object-source object)))
          (if (stringp source) source "")))))

(defun eikon-latex-engine-keyword (engine)
  "ENGINE（字符串/关键字）-> :XELATEX / :PDFLATEX；未知引擎报错。"
  (let ((name (string-downcase (string engine))))
    (cond
      ((member name '("pdflatex" "pdftex") :test #'string=) :pdflatex)
      ((member name '("xelatex" "xetex") :test #'string=) :xelatex)
      (t (error "未知 LaTeX 引擎 ~s；支持 pdflatex 与 xelatex。" engine)))))

(defun eikon-latex-preamble (engine class)
  "按引擎写前导：:PDFLATEX 走 T1/inputenc/lmodern，:XELATEX 保持 ctex 路径。

XeLaTeX 分支的字节与 EX1 完全一致；pdflatex 分支不加载 ctex。"
  (with-output-to-string (out)
    (format out "\\documentclass{~a}~%" class)
    (ecase (eikon-latex-engine-keyword engine)
      (:xelatex
       (format out "\\usepackage{iftex}~%")
       (format out "\\ifXeTeX~%\\usepackage{ctex}~%\\fi~%")
       (format out "\\usepackage{amsmath}~%")
       (format out "\\usepackage{caption}~%")
       (format out "\\usepackage{hyperref}~%\\usepackage{graphicx}~%"))
      (:pdflatex
       (format out "\\usepackage[T1]{fontenc}~%")
       (format out "\\usepackage[utf8]{inputenc}~%")
       (format out "\\usepackage{lmodern}~%")
       (format out "\\usepackage{amsmath}~%")
       (format out "\\usepackage{amssymb}~%")
       (format out "\\usepackage[margin=1in]{geometry}~%")
       (format out "\\usepackage{microtype}~%")
       (format out "\\usepackage{caption}~%")
       (format out "\\usepackage{hyperref}~%\\usepackage{graphicx}~%")))))

(defun eikon-latex-cjk-character-p (character)
  "CHARACTER 是否是中日韩文字/全角标点（:PDFLATEX 的硬边界）。"
  (let ((code (char-code character)))
    (or (<= #x2E80 code #x9FFF)
        (<= #x3000 code #x303F)
        (<= #xFF00 code #xFFEF)
        (<= #x20000 code #x2FA1F))))

(defun eikon-latex-text-has-cjk-p (text)
  (and text (some #'eikon-latex-cjk-character-p text)))

(defun eikon-latex-check-engine (engine &rest texts)
  "PDFLATEX 遇到中文就明确拒绝；XeLaTeX 不受限。"
  (when (and (eq engine :pdflatex) (some #'eikon-latex-text-has-cjk-p texts))
    (error ":pdflatex 不能编译含中文的标题/caption/正文；请改用 :xelatex（ctex），或把中文改成英文。")))

(defun eikon-export-entry-for-node (node)
  (and *eikon-export-index* (cross-reference-entry-by-node *eikon-export-index* node)))

(defun eikon-export-target-label (entry)
  "A stable ASCII LaTeX label for an entry: xr:<kind>-<sanitized handle>.

XeLaTeX could carry Unicode labels, but the same .tex should also survive a
pdflatex fallback; non-ASCII characters become U<hex> so Chinese style prefixes
(图) do not turn into a TeX error inside \\label.
"
  (when entry
    (let* ((raw (or (cross-reference-entry-label entry)
                    (cross-reference-entry-number entry)))
           (clean (and raw
                       (with-output-to-string (out)
                         (loop for char across raw
                               for code = (char-code char)
                               do (cond
                                    ((or (and (< code 128) (alphanumericp char))
                                         (member char '(#\- #\/ #\. #\:)))
                                     (write-char char out))
                                    ((>= code 128)
                                     (format out "u~(~x~)" code))))))))
      (and clean (plusp (length clean))
           (format nil "xr:~a~@[-~a~]"
                   (string-downcase (symbol-name (cross-reference-entry-kind entry)))
                   clean)))))

(defun eikon-export-citation-keys (object)
  "Citation keys via the runtime ebib.page protocol (no static dependency)."
  (when (and object
             ; swallow-ok: LaTeX 导出的 citation/style/path 探测回落；导出继续使用默认或降级文本
             (ignore-errors
               (eq (eikonal.document:document-object-kind object) :citation)))
    (let ((symbol (and (find-package "EIKONAL.EBIB.PAGE")
                       (find-symbol "CITATION-KEYS" "EIKONAL.EBIB.PAGE"))))
      (when (and symbol (fboundp symbol))
        (funcall (symbol-function symbol) object)))))

(defun eikon-export-citation-text (object keys)
  ; swallow-ok: LaTeX 导出的 citation/style/path 探测回落；导出继续使用默认或降级文本
  (or (ignore-errors
        (let ((symbol (and (find-package "EIKONAL.EBIB.PAGE")
                           (find-symbol "CITATION-DISPLAY-TEXT"
                                        "EIKONAL.EBIB.PAGE"))))
          (and symbol (fboundp symbol)
               (funcall (symbol-function symbol) object))))
      (format nil "[~{~a~^, ~}]" keys)))

(defun eikon-export-entry-label (node)
  (eikon-export-target-label (eikon-export-entry-for-node node)))

(defun eikon-latex-escape (string)
  "转义 LaTeX 特殊字符；实现只有 eikonal.math 的一份。"
  (eikonal.math:latex-escape string))

(defun eikon-latex-level-command (level book-p)
  (let ((commands (if book-p
                      #("chapter" "section" "subsection" "subsubsection"
                        "paragraph" "subparagraph")
                      #("section" "subsection" "subsubsection"
                        "paragraph" "subparagraph" "subparagraph"))))
    (aref commands (max 0 (min 5 (1- (or level 1)))))))

(defun eikon-latex-caption-text (entry caption)
  "CAPTION prefixed with the derived caption label (图 1 / FIG. 1. / TABLE I.), or just CAPTION."
  (let* ((style (and *eikon-export-document*
                     ; swallow-ok: LaTeX 导出的 citation/style/path 探测回落；导出继续使用默认或降级文本
                     (ignore-errors
                       (eikon-document-style *eikon-export-document*))))
         (number (or (and entry *eikon-export-document*
                          (fboundp 'eikon-caption-prefix-for-entry)
                          (eikon-caption-prefix-for-entry
                           *eikon-export-document* entry))
                     (and entry (cross-reference-caption-label entry style))))
         (caption (and caption (plusp (length caption)) caption)))
    (cond
      ((and number caption) (format nil "~a  ~a" number caption))
      (number number)
      (t caption))))

(defun eikon-latex-inline-text (node)
  "文本 run / 行内对象的 LaTeX 片段。"
  (case (eikonal.document:node-kind node)
    (:text
     (let* ((text (eikon-latex-escape (eikonal.document:node-text node)))
            (attributes (eikonal.document:node-attributes node))
            (link (getf attributes :link))
            (body (case (getf attributes :script)
                    (:super (format nil "\\textsuperscript{~a}" text))
                    (:sub (format nil "\\textsubscript{~a}" text))
                    (otherwise text))))
       (if link
           (format nil "\\href{~a}{~a}" (eikon-latex-escape link) body)
           body)))
    (:line-break "\\\\")
    (:inline-object
     (let ((object (eikonal.document:node-object node)))
       (cond
         ((or (null object) (stringp object))
          ;; 页面里的裸字符串有时以 inline-object 节点 + 无对象出现：按纯文本处理。
          (eikon-latex-escape (or object (eikonal.document:node-rendered-text node))))
         ((eikon-export-citation-keys object)
          (let* ((keys (eikon-export-citation-keys object))
                 (text (eikon-export-citation-text object keys)))
            (cond
              ((eq *eikon-latex-citations* :cite)
               ;; 键序仍是引用索引给的首次引用序；\\cite 只换显示通道。
               (if keys
                   (format nil "\\cite{~{~a~^,~}}"
                           (mapcar #'eikon-latex-escape keys))
                   (eikon-latex-escape text)))
              ((first keys)
               ;; \hyperlink matches \hypertarget in the bibliography;
               ;; \hyperref[bib:...] has no \label and is always undefined.
               (format nil "\\hyperlink{bib:~a}{~a}"
                       (eikon-latex-escape (first keys))
                       (eikon-latex-escape text)))
              (t (eikon-latex-escape text)))))
         ((typep object 'cross-reference)
          (let* ((entry (cross-reference-index-entry object :index *eikon-export-index*))
                 (text (concatenate
                        'string
                        (cross-reference-display-text
                         object :document *eikon-export-document*
                         :index *eikon-export-index*)
                        (or (cross-reference-suffix object) "")))
                 (label (eikon-export-target-label entry))
                 (citation-key (cross-reference-entry-citation-key entry))
                 (rendered
                   (cond
                     ;; A citation entry points at the bibliography entry, whose anchor is
                     ;; the hypertarget, not an xr: label.
                     (citation-key
                      (if (eq *eikon-latex-citations* :cite)
                          (format nil "\\cite{~a}" (eikon-latex-escape citation-key))
                          (format nil "\\hyperlink{bib:~a}{~a}"
                                  (eikon-latex-escape citation-key)
                                  (eikon-latex-escape text))))
                     (label
                      (format nil "\\hyperref[~a]{~a}" label
                              (eikon-latex-escape text)))
                     (t
                      (format nil "%% [undefined cross-reference ~a] ~a"
                              (cross-reference-label object) (eikon-latex-escape text))))))
            (if (cross-reference-superscript object)
                (format nil "\\textsuperscript{~a}" rendered)
                rendered)))
         ((typep object 'eikonal.hyperlink:hyperlink-object)
          (format nil "\\href{~a}{~a}"
                  (eikon-latex-escape (eikonal.hyperlink:hyperlink-url object))
                  (eikon-latex-escape (eikonal.hyperlink:hyperlink-label object))))
         ((typep object 'eikonal.eikon:footnote-object)
          ;; 默认用 LaTeX 的 \footnote：它按文档顺序在页脚编号，正文内容
          ;; 仍走同一套块导出（注文内公式/链接等）。自定义 reference marker
          ;; 在局部把 \thefootnote 换成标记文字；组结束后计数器仍已递增，后续
          ;; 脚注编号保持正确。
          (let* ((number (footnote-number object))
                 (marker (%footnote-marker-render-text object))
                 (body (eikon-latex-footnote-body object)))
            (unless (integerp number)
              (error "LaTeX 导出需要脚注编号：脚注 ~a 没有派生编号。"
                     number))
            (if (string= marker (eikon-footnote-default-marker number))
                (format nil "\\footnote{~a}" body)
                (format nil "{\\renewcommand{\\thefootnote}{~a}\\footnote{~a}}"
                        (eikon-latex-escape
                         (string-trim '(#\Space #\Tab #\Newline) marker))
                        body))))
         ((typep object 'eikonal.math:formula)
          (let* ((entry (eikon-export-entry-for-node node))
                 (number (and entry (cross-reference-entry-number entry)))
                 (label (eikon-export-target-label entry))
                 (fragment (eikon-latex-apply-page-commands
                            (eikonal.math:formula->latex object)))
                 (effective
                   (and number
                        *eikon-export-document*
                        (typep *eikon-export-document* 'eikon-document)
                        (eikon-heading-label-string
                         (eikon-equation-slot-value
                          *eikon-export-document* node :equation-label)))))
            (if (eikonal.typesetting:typeset-display-object-p object)
                (if (and effective
                         (not (string= effective
                                       (eikon-equation-default-label number))))
                    (format nil "\\begin{equation*}~@[\\tag*{~a}~]~@[\\label{~a}~]~a\\end{equation*}"
                            (eikon-latex-escape effective)
                            label fragment)
                    (format nil "\\begin{equation*}~@[\\tag{~a}~]~@[\\label{~a}~]~a\\end{equation*}"
                            number label fragment))
                (format nil "\\(~a\\)" fragment))))
         ((typep object 'figure-object)
          (let* ((entry (eikon-export-entry-for-node node))
                 (label (eikon-export-target-label entry))
                 (image (figure-image object))
                 (options (eikon-latex-includegraphics-options image
                                                               :default-width 0.8))
                 (caption (eikon-latex-caption-text
                           entry (figure-caption object))))
            (format nil "\\begin{figure}[htbp]~%\\centering~%\\includegraphics~@[[~a]~]{~a}~@[\\caption*{~a}~]~@[\\label{~a}~]~%\\end{figure}"
                    options
                    (eikon-latex-escape (eikon-latex-image-path image))
                    caption
                    label)))
         ((typep object 'eikonal.image:image-object)
          (let ((asset (eikon-latex-image-asset object)))
            (if asset
                (format nil "\\includegraphics~@[[~a]~]{~a}"
                        (eikon-latex-includegraphics-options object)
                        (eikon-latex-escape (getf asset :path)))
                ;; 没有 assets（例如旧路径直接调用内层函数）：保留原来的安全回退。
                (let ((source (eikonal.image:image-object-source object)))
                  (if (stringp source)
                      (format nil "\\includegraphics{~a}"
                              (eikon-latex-escape source))
                      (format nil "\\texttt{~a}"
                              (eikon-latex-escape
                               (or (eikonal.image:image-object-alt object)
                                   "[image]"))))))))
         (t
          (let* ((kind (eikonal.document:document-object-kind object))
                 (exporter (find-eikon-inline-object-exporter :latex kind)))
            (if exporter
                (funcall exporter object)
                ;; 注释必须在本行结束：它出现在行内时，吞掉行尾的 \end{itemize}
                ;; 之类的环境结束符，LaTeX 会报环境未闭合。
                (format nil "%% [object ~a]~%" kind)))))))
    (t "")))

(defun eikon-latex-squash-whitespace (text)
  "把 TEXT 里的换行/制表/连续空格压成单个空格，并去掉两端空白。

.bib 的 title 字段常带源码换行；直接写进 \\bibitem 会在条目之间留下空行，
LaTeX 会把文献表拆成多个段落（EX4.4）。"
  (with-output-to-string (out)
    (let ((pending-space nil)
          (started nil))
      (loop for character across (or text "")
            do (if (member character '(#\Space #\Tab #\Newline #\Return))
                   (when started (setf pending-space t))
                   (progn
                     (when (and pending-space started)
                       (write-char #\Space out))
                     (setf pending-space nil
                           started t)
                     (write-char character out)))))))

(defun %eikon-latex-blocks-text (blocks)
  (with-output-to-string (out)
    (dolist (block blocks)
      (write-string (eikonal.document:node-rendered-text block) out))))

(defun eikon-latex-bibliography (out)
  "Write the :bibliography projection from the same index as the citations.

:CITE 模式下外置章里的文献表推迟到主文件，否则拆章后的 \\cite 会指向章内
的条目；\hypertarget 始终保留，\\hyperlink 仍可混用。"
  (when (and (eq *eikon-latex-citations* :cite)
             *eikon-latex-chapter-p*)
    (setf *eikon-latex-bibliography-skipped-p* t)
    (return-from eikon-latex-bibliography nil))
  (let ((keys (and *eikon-export-index*
                   (cross-reference-index-citation-order
                    *eikon-export-index*))))
    (when keys
      (let* ((document *eikon-export-document*)
             (database (and document
                            (typep document 'eikon-document)
                            (eikon-document-bibliography-database document)))
             (numeric (and document (eikon-citation-numeric-p document))))
        (format out "\\begin{thebibliography}{99}~%")
        (dolist (key keys)
          (let* ((record (document-citation-record *eikon-export-index* key))
                 (label (getf record :label))
                 (number (getf record :number))
                 (title (eikon-citation-title key database))
                 (effective (and document
                                 (fboundp 'eikon-bibliography-entry-value)
                                 (eikon-bibliography-entry-value
                                  document key record database numeric)))
                 (effective-text (and effective
                                      (%eikon-latex-blocks-text effective)))
                 (default (%eikon-bibliography-line
                           key record database numeric)))
            (format out "\\bibitem[~a]{~a}\\hypertarget{bib:~a}{}~a~%"
                    (if number (format nil "[~a]" number) (or label key))
                    (eikon-latex-escape key)
                    (eikon-latex-escape key)
                    (if (and effective
                             (not (string= effective-text default)))
                        (eikon-latex-blocks effective nil)
                        (eikon-latex-escape
                         (eikon-latex-squash-whitespace (or title key)))))))
        (format out "\\end{thebibliography}~%~%")))))

(defun eikon-latex-cross-reference-list (out kind node book-p)
  "Write :LIST-OF-FIGURES / :LIST-OF-TABLES / :LABEL-INDEX from the index.

The generated block's children are a display cache; the export must not trust
them because they may be stale.  Every row is a literal label plus a hyperref
to the target's anchor."
  (let* ((entries (and *eikon-export-index*
                       (cross-reference-index-entries *eikon-export-index*)))
         (entries (case kind
                    (:list-of-figures
                     (remove-if-not (lambda (entry)
                                      (eq (cross-reference-entry-kind entry) :figure))
                                    entries))
                    (:list-of-tables
                     (remove-if-not (lambda (entry)
                                      (eq (cross-reference-entry-kind entry) :table))
                                    entries))
                    (t entries)))
         (title (or (getf (eikonal.document:node-attributes node) :title)
                    (case kind
                      (:list-of-figures "List of Figures")
                      (:list-of-tables "List of Tables")
                      (t "Cross-reference Index")))))
    (format out "\\~a*{~a}~%"
            (if book-p "chapter" "section")
            (eikon-latex-escape title))
    (format out "\\begin{itemize}~%")
    (dolist (entry entries)
      (let ((text (eikon-latex-escape
                   (cross-reference-display-label
                    entry (and *eikon-export-document*
                               (eikon-document-style *eikon-export-document*))
                    *eikon-export-document*)))
            (label (eikon-export-target-label entry)))
        (cond
          ((eq (cross-reference-entry-kind entry) :citation)
           (let ((key (cross-reference-entry-citation-key entry)))
             (when key
               (if (eq *eikon-latex-citations* :cite)
                   (format out "\\item \\cite{~a}~%" (eikon-latex-escape key))
                   (format out "\\item \\hyperlink{bib:~a}{~a}~%"
                           (eikon-latex-escape key) text)))))
          (label
           (format out "\\item \\hyperref[~a]{~a}~%"
                   label text)))))
    (format out "\\end{itemize}~%~%")))

(defun eikon-document-has-block-p (document kind)
  (some (lambda (node)
          (and (typep node 'eikonal.document:block)
               (eq (eikonal.document:node-block-kind node) kind)))
        (coerce (eikonal.document:document-nodes document) 'list)))

(defun eikon-latex-code-content (node)
  "Code block body without its editable :CAPTION child."
  (apply #'concatenate 'string
         (loop for child in (eikonal.document:node-children node)
               unless (and (typep child 'eikonal.document:block)
                           (eikonal.document:caption-block-p child))
                 collect (eikonal.document:node-rendered-text child))))

(defun eikon-latex-list-depth (node)
  "列表项 NODE 的缩进深度：`:indent` 为正数时取它，否则 0。"
  (let ((indent (getf (eikonal.document:node-attributes node) :indent)))
    (if (and (integerp indent) (plusp indent)) indent 0)))

(defun eikon-latex-enumerate (out items book-p)
  "把自动编号列表段 ITEMS 渲染成（可嵌套的）enumerate。

ITEMS 里缩进更深的项是前一项的子列表（EIKONAL.DOCUMENT:LIST-RUN 已把它们
接在所属项后面），这里按缩进递归成嵌套的 \\begin{enumerate}。"
  (let ((base (eikon-latex-list-depth (first items))))
    (format out "\\begin{enumerate}~%")
    (loop while items
          do (let ((item (pop items))
                   (children '()))
               (loop while (and items
                                (> (eikon-latex-list-depth (first items)) base))
                     do (push (pop items) children))
               (format out "\\item ~a~%"
                       (eikon-latex-blocks
                        (coerce (eikonal.document:node-children item) 'list)
                        book-p))
               (when children
                 (eikon-latex-enumerate out (nreverse children) book-p))))
    (format out "\\end{enumerate}~%~%")))

(defun eikon-latex-blocks (nodes book-p &key (skip-first-heading nil))
  "渲染节点列表；SKIP-FIRST-HEADING 用于外置章（章标题已写 \\chapter）。

列表段由文档模型的列表组件切分（EIKONAL.DOCUMENT:LIST-RUN）：连续的自动编号
列表项投影成一个 \\begin{enumerate}，编号由 LaTeX 自己数。这里不定义列表
语义，只把切好的段渲染成 TeX。
"
  (with-output-to-string (out)
    (let ((first-heading-skipped nil)
          (emitted nil)
          (rest (coerce nodes 'list)))
      (loop while rest
            do (multiple-value-bind (items remaining)
                   (eikonal.document:list-run rest)
                 (if items
                     (progn
                       (setf rest remaining)
                       (eikon-latex-enumerate out items book-p))
                     (let ((node (pop rest)))
                       (case (eikonal.document:node-kind node)
                         (:text
                          (write-string (eikon-latex-inline-text node) out)
                          (setf emitted t))
                         (:line-break
                          ;; 行首/段首没有行可断：LaTeX 在垂直模式遇到 \\ 报
                          ;; "There's no line here to end."（顶层单独一个
                          ;; line-break 节点就是这样）。
                          (when emitted
                            (write-string "\\\\" out) (terpri out)))
                         (:inline-object
                          ;; 不在这里换行：公式后紧跟的标点/文字必须留在同一行，否则
                          ;; TeX 会在公式与逗号之间找断点，出现「, …」单独起行（EX4.4）。
                          (write-string (eikon-latex-inline-text node) out)
                          (setf emitted t))
                         (:block
                          ;; 块（尤其以 % 注释开头的退化块）必须从新行开始，避免被
                          ;; 前一行的注释吃掉；inline object 之后的文本仍保持紧贴。
                          (terpri out)
                          (setf emitted nil)
                          (eikon-latex-block
                           out node book-p
                           (lambda () (and skip-first-heading
                                           (not first-heading-skipped)
                                           (setf first-heading-skipped t)))))
                         (t nil)))))))))

(defun eikon-latex-footnote-body (object)
  "Render a footnote object's content document as LaTeX blocks."
  (eikon-latex-blocks
   (coerce (eikonal.document:document-nodes (footnote-body object)) 'list)
   nil))

(defun eikon-heading-level (node)
  "NODE 的标题级别，1–6，缺省 1。

两种键都在外面：`:level` 是插入标题命令写的、编号也优先读的那个，
`:heading-level` 是旧页面与部分 style 带的那一个。导出只认后者会把所有标题
都写成同一级，所以读键顺序与 DOCUMENT-NUMBERING 的 %HEADING-LEVEL 保持一致。"
  (let ((raw (or (getf (eikonal.document:node-attributes node) :level)
                 (getf (eikonal.document:node-attributes node) :heading-level))))
    (if (and (integerp raw) (<= 1 raw 6)) raw 1)))

(defun eikon-latex-inline-nodes (nodes)
  "Render a block's children inline (used for the editable figure caption)."
  (with-output-to-string (out)
    (dolist (node nodes)
      (case (eikonal.document:node-kind node)
        (:text (write-string (eikon-latex-inline-text node) out))
        (:line-break (write-string "\\\\ " out))
        (:inline-object (write-string (eikon-latex-inline-text node) out))
        (:block (write-string (eikon-latex-blocks (list node) nil) out))
        (t (write-string (eikon-latex-inline-text node) out))))))

(defun eikon-latex-figure-image (node)
  "The image child of a figure block, or NIL."
  (dolist (child (eikonal.document:node-children node))
    (when (eq (eikonal.document:node-kind child) :inline-object)
      (let ((object (eikonal.document:node-object child)))
        (cond
          ((typep object 'figure-object) (return (figure-image object)))
          ((typep object 'eikonal.image:image-object) (return object)))))))

(defun eikon-latex-caption-block (entry caption-block)
  "Generated caption label + the caption block's inline LaTeX content."
  (let* ((style (and *eikon-export-document*
                     ; swallow-ok: LaTeX 导出的 citation/style/path 探测回落；导出继续使用默认或降级文本
                     (ignore-errors
                       (eikon-document-style *eikon-export-document*))))
         (label (or (and entry *eikon-export-document*
                         (fboundp 'eikon-caption-prefix-for-entry)
                         (eikon-caption-prefix-for-entry
                          *eikon-export-document* entry))
                    (and entry (cross-reference-caption-label entry style))))
         (caption (and caption-block
                       (eikon-latex-inline-nodes
                        (coerce (eikonal.document:node-children caption-block)
                                'list)))))
    (cond
      ((and label caption (plusp (length caption)))
       (format nil "~a  ~a" label caption))
      (label label)
      (caption caption)
      (t nil))))

(defun eikon-latex-emit-appendix (out node)
  "Write \\appendix before NODE when it starts the appendix.

Only the first marked heading switches LaTeX into appendix numbering; later
headings (and duplicate markers) stay inside the same appendix sequence."
  (when (and (eikonal.document:heading-appendix-p node)
             (or (null *eikon-export-document*)
                 (eq node (eikonal.document:document-appendix-start-heading
                           *eikon-export-document*)))
             (not *eikon-latex-appendix-emitted-p*))
    (format out "\\appendix~%~%")
    (setf *eikon-latex-appendix-emitted-p* t)))

(defun eikon-latex-block (out node book-p skip-first-p)
  "Render one block to *STANDARD-OUTPUT*; SKIP-FIRST-P is called before a
level-1 heading and may return true to suppress it (external chapter title)."
  (let ((kind (eikonal.document:node-block-kind node)))
    (case kind
      (:heading
       (let ((level (eikon-heading-level node)))
         (if (and (= level 1) (funcall skip-first-p))
             nil
             (progn
               (eikon-latex-emit-appendix out node)
               (let ((label (eikon-export-entry-label node)))
                 (format out "\\~a{~a}~@[\\label{~a}~]~%~%"
                         (eikon-latex-level-command level book-p)
                         (eikon-latex-escape (eikonal.document:node-rendered-text node))
                         label))))))
      (:keywords
       (let* ((label-value
                (if (and *eikon-export-document*
                         (fboundp 'eikon-front-matter-label-value))
                    (eikon-front-matter-label-value
                     *eikon-export-document* :keywords)
                    (eikonal.eikon::eikon-front-matter-label :keywords)))
              (label (and label-value
                          (eikon-heading-label-string label-value)))
              (label (and label (plusp (length label)) label)))
         (format out "\\noindent~@[\\textbf{~a}~]~a~%~%"
                 label
                 (eikon-latex-inline-nodes
                  (coerce (eikonal.document:node-children node) 'list)))))
      (:paragraph
       (write-string
        (eikon-latex-blocks (coerce (eikonal.document:node-children node) 'list)
                            book-p)
        out)
       (terpri out) (terpri out))
      (:quote
       (format out "\\begin{quote}~%~a~%\\end{quote}~%~%"
               (eikon-latex-blocks
                (coerce (eikonal.document:node-children node) 'list) book-p)))
      ((:code :code-block)
       (let ((entry (eikon-export-entry-for-node node)))
         (when (and entry (cross-reference-entry-caption entry))
           (format out "%% ~a~%" (cross-reference-entry-caption entry)))
         (format out "\\begin{verbatim}~%~a~%\\end{verbatim}~%~%"
                 (eikon-latex-code-content node))))
      (:list-item
       ;; 文档模型决定项是不是显式自定义 marker；是就用 description 项，
       ;; 其余（无序、任务、自动编号）保持轻量的 itemize 近似。
       (let* ((items (coerce (eikonal.document:node-children node) 'list))
              (marker (and *eikon-export-document*
                           (eikon-list-marker-value
                            *eikon-export-document* node)))
              (text (or (and marker (eikon-heading-label-string marker))
                        (let ((raw (getf (eikonal.document:node-attributes node)
                                         :marker)))
                          (and (stringp raw) raw)))))
         (if (eikonal.document:list-item-explicit-marker-p node)
             (format out "\\begin{description}~%\\item[~a] ~a~%\\end{description}~%"
                     (eikon-latex-escape
                      (string-trim '(#\Space #\Tab #\Newline) (or text "")))
                     (eikon-latex-blocks items book-p))
             (format out "\\begin{itemize}\\item ~a\\end{itemize}~%"
                     (eikon-latex-blocks items book-p)))))
      (:figure
       (let* ((entry (eikon-export-entry-for-node node))
              (image (eikon-latex-figure-image node))
              (caption (eikon-latex-caption-block
                        entry (figure-block-caption-node node)))
              (label (eikon-export-target-label entry)))
         (if image
             (format out "\\begin{figure}[htbp]~%\\centering~%\\includegraphics~@[[~a]~]{~a}~@[\\caption*{~a}~]~@[\\label{~a}~]~%\\end{figure}~%~%"
                     (eikon-latex-includegraphics-options
                      image :default-width 0.8)
                     (eikon-latex-escape (eikon-latex-image-path image))
                     caption
                     label)
             (format out "%% [figure without image]~%~a~%~%"
                     (eikon-latex-blocks
                      (coerce (eikonal.document:node-children node) 'list)
                      book-p)))))
      (:table
       (eikon-latex-table out node book-p))
      (:bibliography
       (eikon-latex-bibliography out))
      (:list-of-figures
       (eikon-latex-cross-reference-list out :list-of-figures node book-p))
      (:list-of-tables
       (eikon-latex-cross-reference-list out :list-of-tables node book-p))
      (:label-index
       (eikon-latex-cross-reference-list out :label-index node book-p))
      (:toc (format out "\\tableofcontents~%~%"))
      (:title-page nil)
      (:include nil)
      (t
       (let ((exporter (find-eikon-block-exporter :latex kind)))
         (if exporter
             (funcall exporter out node book-p)
             (format out "%% [block ~a]~%~a~%~%" kind
                     (eikon-latex-blocks
                      (coerce (eikonal.document:node-children node) 'list)
                      book-p))))))))

(defun eikon-latex-table-rule-kinds (rules)
  "Expand a :TABLE block's :RULES value into individual rule kinds."
  (case rules
    ((nil :none) '())
    (:rows '(:between-rows))
    (:columns '(:between-columns))
    (:all '(:top :bottom :between-rows :between-columns))
    (t (if (listp rules) rules '()))))

(defun eikon-latex-tabular-spec (columns aligns rules)
  "LaTeX column spec for a :TABLE: per-column alignment plus the rule bars.

COLUMNS is the column count, ALIGNS the block's :aligns (missing columns are
:left, markdown's default), RULES the block's :rules.  :columns puts a bar
between columns, :all also boxes the table."
  (let* ((kinds (eikon-latex-table-rule-kinds rules))
         (between-p (or (eq rules :columns)
                        (member :between-columns kinds)))
         (outer-p (eq rules :all)))
    (with-output-to-string (out)
      (when outer-p (write-char #\| out))
      (dotimes (index columns)
        (when (and (plusp index) between-p)
          (write-char #\| out))
        (write-char (case (and aligns (nth index aligns))
                      (:right #\r)
                      (:center #\c)
                      (t #\l))
                    out))
      (when outer-p (write-char #\| out)))))

(defun eikon-latex-table (out node book-p)
  "Render a :TABLE block with its caption/label as a table environment."
  (declare (ignore book-p))
  (let* ((attributes (eikonal.document:node-attributes node))
         (rows (eikonal.document:table-block-rows node))
         (columns (eikonal.document:table-column-count node))
         (aligns (getf attributes :aligns))
         (rules (getf attributes :rules :none))
         (kinds (eikon-latex-table-rule-kinds rules))
         (spec (eikon-latex-tabular-spec columns aligns rules))
         (header-rows (eikonal.document:table-header-rows node))
         (top-p (or (eq rules :all) (member :top kinds)))
         (bottom-p (or (eq rules :all) (member :bottom kinds)))
         (between-rows-p (or (eq rules :rows)
                             (eq rules :all)
                             (member :between-rows kinds)))
         (entry (eikon-export-entry-for-node node)))
    (format out "\\begin{table}[htbp]~%\\centering~%")
    (let ((caption (eikon-latex-caption-block
                    entry (eikonal.document:block-caption-node node))))
      (when caption
        (format out "\\caption*{~a}~%" caption)))
    (when (eikon-export-target-label entry)
      (format out "\\label{~a}~%" (eikon-export-target-label entry)))
    (format out "\\begin{tabular}{~a}~%" spec)
    (when top-p (format out "\\hline~%"))
    (loop for row in rows
          for row-index from 0
          do (let ((cells (eikonal.document:table-row-cells row)))
               (loop for cell in cells
                     for firstp = t then nil
                     do (unless firstp (write-string " & " out))
                        (write-string
                         (string-trim '(#\Space #\Newline #\Tab)
                                      (eikon-latex-blocks
                                       (coerce (eikonal.document:node-children cell)
                                               'list)
                                       nil))
                         out))
               (write-string " \\\\" out)
               (terpri out)
               ;; The rule under the semantic header block (:HEADER-ROWS)
               ;; follows the same boundary as the display header rule;
               ;; :ROWS/:ALL still put a rule between every pair of rows.
               (when (and (< row-index (1- (length rows)))
                          (or between-rows-p
                              (and (plusp header-rows)
                                   (= row-index (1- header-rows)))))
                 (format out "\\hline~%"))))
    (when bottom-p (format out "\\hline~%"))
    (format out "\\end{tabular}~%\\end{table}~%~%")))

;;; 页面导言 :COMMANDS 的投影：导出后仍保留用户自己的 \hop / \himp 等命令。
;;; 页面求值会把命令就地展开（formula 里只剩展开后的节点），所以这里从文档的
;;; :COMMANDS 字段重建 \newcommand 定义，并把正文里展开后的片段换回命令名。

(defvar *eikon-latex-page-commands* nil
  "本次导出的页面命令表；元素是 (NAME LATEX)。")

(defun eikon-latex-page-command-body-latex (body)
  "把页面命令体 BODY（读入后的页面形式）渲染成 LaTeX；失败返回 NIL。"
  (handler-case
      (let ((eikonal.math:*latex-ascii-symbol-warnings* '()))
        (eikonal.math:formula->latex
         (eikonal.math:make-math-formula (eval body))))
    (error () nil)))

(defun eikon-latex-page-command-name-p (name)
  "NAME 能否当 LaTeX 控制字（只允许 ASCII 字母）。"
  (and (plusp (length name))
       (every (lambda (char) (or (char<= #\a char #\z) (char<= #\A char #\Z)))
              name)))

(defun eikon-latex-page-command-table (document)
  "页面上 :COMMANDS 的 (NAME LATEX) 列表；带参或渲染不出的命令跳过。"
  (let* ((raw (and document
                   (ignore-errors (eikon-document-field document "commands"))))
         (commands (and raw
                        (ignore-errors (eikonal.page:parse-page-commands raw)))))
    (loop for command in commands
          for name = (string-downcase
                      (symbol-name (eikonal.page:page-command-name command)))
          for latex = (and (null (eikonal.page:page-command-parameters command))
                           (eikon-latex-page-command-body-latex
                            (eikonal.page:page-command-body command)))
          when (and latex (eikon-latex-page-command-name-p name))
            collect (list name latex))))

(defun eikon-latex-page-command-definitions (commands)
  "把命令表写成导言区的 \\newcommand 定义。"
  (with-output-to-string (out)
    (when commands
      (format out "~%% 页面导言 :commands 定义~%")
      (dolist (entry commands)
        (format out "\\newcommand{\\~a}{~a}~%" (first entry) (second entry))))))

(defun eikon-latex-page-command-boundary-p (text start end)
  "TEXT 的 [START,END) 是不是独立片段，而不是别的控制序列/词的一部分。"
  (and (or (zerop start)
           (let ((before (char text (1- start))))
             (and (not (alphanumericp before))
                  (not (member before '(#\\ #\@ #\_ #\^))))))
       (or (= end (length text))
           (not (alphanumericp (char text end))))))

(defun eikon-latex-apply-page-commands (text)
  "把 TEXT 里展开后的命令体换回 \\name{}，让导出正文用页面自己的命令。"
  (if (or (null text) (null *eikon-latex-page-commands*))
      text
      (let ((table (stable-sort (copy-list *eikon-latex-page-commands*)
                                #'> :key (lambda (entry) (length (second entry))))))
        (dolist (entry table text)
          (let ((body (second entry))
                (replacement (format nil "\\~a{}" (first entry)))
                (from 0))
            (when (>= (length body) 2)
              (loop
                (let ((start (search body text :start2 from)))
                  (unless start (return))
                  (if (eikon-latex-page-command-boundary-p
                       text start (+ start (length body)))
                      (progn
                        (setf text (concatenate 'string
                                                (subseq text 0 start)
                                                replacement
                                                (subseq text (+ start (length body)))))
                        (setf from (+ start (length replacement))))
                      (setf from (1+ start)))))))))))

(defun eikon-latex-style-class (document)
  (let* ((style (eikon-document-style document))
         (export (and style (assoc :latex (eikon-style-exports style)))))
    (or (getf (rest export) :class) "article")))

(defun eikon-export-latex (document directory &key (basename "book")
                                            (engine *eikon-latex-engine*)
                                            (citations :hyperlink))
  "把 DOCUMENT 导成 LaTeX 到 DIRECTORY；返回写出的路径列表。

外置章（已加载 include）写 `basename-chNN.tex` 并由主文件 `\\include`；内联内容
写进主文件。只做结构（book/article、章/节、公式/链接、代码/引用），表格/图片等
未覆盖形式留注释。

ENGINE 是 :XELATEX（默认，含 ctex）或 :PDFLATEX（T1/inputenc/lmodern，数学走
ASCII 通道）。CITATIONS 是 :HYPERLINK（XR1 默认）或 :CITE。
"
  (unless (member citations '(:hyperlink :cite) :test #'eq)
    (error ":citations 要是 :hyperlink 或 :cite，得到 ~s。" citations))
  ;; Number/display caches before the export index and content are built.
  (eikonal.document:document-prepare-display document)
  ;; Page-level heading display overrides cannot be reconciled with LaTeX's
  ;; automatic sectioning; reject explicitly rather than emit a second layout.
  (when (and (or (and (fboundp 'eikon-heading-display-overridden-p)
                      (eikon-heading-display-overridden-p document))
                 ; swallow-ok: LaTeX 导出的 citation/style/path 探测回落；导出继续使用默认或降级文本
                 (let ((style (ignore-errors
                               (eikonal.eikon:eikon-document-style document))))
                   (or (and (fboundp 'eikon-style-heading-display-overridden-p)
                            (eikon-style-heading-display-overridden-p style))
                       (and (fboundp 'eikon-style-heading-levels-overridden-p)
                            (eikon-style-heading-levels-overridden-p style)))))
             (eikonal.typesetting:document-numbering-heading-order
              (eikonal.typesetting:document-numbering
               document :sections t :equations nil)))
    (error "LaTeX 导出暂不支持页面或 style 覆盖的标题显示/层级标签（:heading-number/:heading-name/:heading-label/:levels）。"))
  (let* ((*eikon-export-document* document)
         (*eikon-export-index* (eikon-cross-reference-index document))
         (*eikon-latex-appendix-emitted-p* nil)
         (class (eikon-latex-style-class document))
         (book-p (string-equal class "book"))
         (engine (eikon-latex-engine-keyword engine))
         (directory (uiop:ensure-directory-pathname directory))
         (*eikon-latex-citations* citations)
         (*eikon-latex-chapter-p* nil)
         (*eikon-latex-bibliography-skipped-p* nil)
         (*eikon-latex-assets* nil)
         (eikonal.math:*latex-symbol-style*
           (if (eq engine :pdflatex) :ascii :unicode))
         (eikonal.math:*latex-ascii-symbol-warnings* '())
         (*eikon-latex-page-commands* (eikon-latex-page-command-table document))
         (written '())
         (parts '()))
    (ensure-directories-exist directory)
    ;; IMG-R5：先把所有图片资源写进 assets/；失败就在这里中止，不写半坏 .tex。
    (setf *eikon-latex-assets* (eikon-latex-prepare-assets document directory))
    (let ((run '()))
      (flet ((flush-run ()
               ;; 连续普通节点一次渲染：列表段（LIST-RUN）与 itemize/enumerate 的
               ;; 开合依赖相邻节点；逐个渲染会切碎列表并留下未闭合的环境。
               (when run
                 (push (eikon-latex-blocks (nreverse run) book-p) parts)
                 (setf run '()))))
        (loop for node in (coerce (eikonal.document:document-nodes document) 'list)
              for index from 0
              do (if (and (eikon-include-block-p node)
                          (eq (eikon-include-status node) :loaded))
                     (progn
                       (flush-run)
                       (let* ((children (coerce (eikonal.document:node-children node) 'list))
                        (chapter (format nil "~a-ch~2,'0d" basename (1+ index)))
                        (path (merge-pathnames (format nil "~a.tex" chapter) directory))
                        (first-heading
                          (find-if (lambda (child)
                                     (and (typep child 'eikonal.document:block)
                                          (eq (eikonal.document:node-block-kind child)
                                              :heading)
                                          (= 1 (eikon-heading-level child))))
                                   children))
                        (title (or (and first-heading
                                        (eikonal.document:node-rendered-text first-heading))
                                   (getf (eikonal.document:node-attributes node) :title)
                                   (eikon-include-path node)))
                        (first-label (and first-heading
                                          (eikon-export-entry-label first-heading))))
                   (let ((*eikon-latex-chapter-p* t))
                     (with-open-file (out path :direction :output :if-exists :supersede
                                               :external-format :utf-8)
                       ;; SKIP-FIRST-HEADING suppresses the heading node, so its
                       ;; label has to be emitted on the manual \\chapter here.
                       (when (and first-heading
                                  (eikonal.document:heading-appendix-p first-heading)
                                  (not *eikonal-latex-appendix-emitted-p*))
                         (format out "\\appendix~%~%")
                         (setf *eikon-latex-appendix-emitted-p* t))
                       (format out "\\chapter{~a}~@[\\label{~a}~]~%~%"
                               (eikon-latex-escape title)
                               first-label)
                       (write-string (eikon-latex-blocks children book-p
                                                         :skip-first-heading t)
                                     out)))
                    (push path written)
                       (push (format nil "\\include{~a}~%" chapter) parts)))
                   (push node run)))
        (flush-run)))
    (let* ((main (merge-pathnames (format nil "~a.tex" basename) directory))
           (title (or (eikon-document-field document "eikonal-title")
                      basename))
           (author (eikon-document-field document "eikonal-author"))
           (content (format nil "~{~a~}" (nreverse parts))))
      (eikon-latex-check-engine engine title author content)
      (with-open-file (out main :direction :output :if-exists :supersede
                                :external-format :utf-8)
        (write-string (eikon-latex-preamble engine class) out)
        (write-string (eikon-latex-page-command-definitions
                       *eikon-latex-page-commands*)
                      out)
        (format out "\\title{~a}~%" (eikon-latex-escape title))
        (format out "\\author{~a}~%" (eikon-latex-escape (or author "")))
        (format out "\\date{}~%\\begin{document}~%\\maketitle~%")
        ;; 保持文档顺序：内联节点与 \\include 混排时不能把内联内容全挪到最后。
        (write-string content out)
        ;; XR1 X5：引用/文献的字面投影。号由索引给出，不依赖 LaTeX 计数器。
        (dolist (entry (cross-reference-index-unresolved *eikon-export-index*))
          (format out "%% [undefined citation ~a: ~a]~%"
                  (getf entry :key) (getf entry :reason)))
        (dolist (object (eikonal.document:document-objects
                         document :type 'cross-reference))
          (unless (cross-reference-index-entry object :index *eikon-export-index*)
            (format out "%% [undefined cross-reference ~a]~%"
                    (or (cross-reference-label object) "?"))))
        ;; A :bibliography block is projected in place by EIKON-LATEX-BLOCK.
        ;; Only synthesize one at the end when the document has no such block,
        ;; or when :CITE moved a chapter's bibliography here (EX4.3).
        (when (or (not (eikon-document-has-block-p document :bibliography))
                  (and (eq citations :cite)
                       *eikon-latex-bibliography-skipped-p*))
          (eikon-latex-bibliography out))
        ;; :ASCII 通道没能映射的符号不静默：留在 .tex 里给审计看。
        (dolist (name (reverse eikonal.math:*latex-ascii-symbol-warnings*))
          (format out "%% [latex ascii: no command for ~a]~%" name))
        (format out "~%\\end{document}~%"))
      (push main written))
    (nreverse written)))

(defun eikon-export-pdf (document directory &key (basename "book")
                                            (engine *eikon-latex-engine*)
                                            (citations :hyperlink))
  "先做 LaTeX 结构导出，再跑两遍 ENGINE（默认 *EIKON-LATEX-ENGINE*），返回 PDF 路径。

导出的 .tex 与直接出 PDF 共用 EIKON-EXPORT-LATEX 的同一份前导，避免两边漂移。"
  (let* ((engine-name (string-downcase (string engine)))
         (directory (uiop:ensure-directory-pathname directory))
         (main (find-if (lambda (path)
                          (string= (file-namestring path)
                                   (format nil "~a.tex" basename)))
                        (eikon-export-latex document directory
                                            :basename basename
                                            :engine engine
                                            :citations citations))))
    (unless main
      (error "没有生成主文件 ~a.tex。" basename))
    (loop repeat 2
      do (uiop:run-program
       (list engine-name "-interaction=nonstopmode" "-halt-on-error"
             (file-namestring main))
       :directory (namestring directory)
       :output *standard-output*
       :error-output *error-output*
       :ignore-error-status nil))
    (let ((pdf (merge-pathnames (format nil "~a.pdf" basename) directory)))
      (unless (probe-file pdf)
        (error "~a 跑完但没有 ~a。" engine-name
               (file-namestring pdf)))
      pdf)))

(defun eikon-export-latex-via-export-layer (document directory basename
                                            &key (engine *eikon-latex-engine*)
                                              (citations :hyperlink))
  "有 `eikonal.export` 时走导出层（EX1.4 的唯一入口）；否则退回本文件的实现。

用符号查找而不是直接引用：eikonal.eikon 不依赖 eikonal.export（导出层是可选
运行时），但加载了导出层时命令壳必须调用它。ENGINE/CITATIONS 透传给语义投影。"
  (let* ((package (find-package "EIKONAL.EXPORT"))
         (symbol (and package (find-symbol "EXPORT-DOCUMENT" package))))
    (if (and symbol (fboundp symbol))
        (funcall symbol document directory :format :latex :basename basename
                 :engine engine :citations citations)
        (eikon-export-latex document directory :basename basename
                            :engine engine :citations citations))))

(api:define-user-command (eikon-export-book-latex
                          :name "Export LaTeX"
                          :command-table api:global-table) ()
  "把当前书导出成 LaTeX 结构（book 类 + \\include 每章）。"
  (handler-case
      (let* ((document (eikon-document))
             ; swallow-ok: LaTeX 导出的 citation/style/path 探测回落；导出继续使用默认或降级文本
             (default (or (ignore-errors (eikonal.document:document-pathname document))
                          *default-pathname-defaults*))
             (directory (eikon-read-line
                         "Export directory"
                         (namestring (uiop:pathname-directory-pathname default))))
             (basename (eikon-read-line "Base name" "book")))
        (let ((paths (eikon-export-latex-via-export-layer
                      document directory basename)))
          (mini:display-message "导出 ~d 个文件到 ~a" (length paths) directory)))
    (error (condition)
      (mini:display-message "导出失败：~a" condition))))
