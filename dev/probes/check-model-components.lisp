;;; check-model-components.lisp --- 文档语义收归模型/显示层（审计项 1–5）。
;;;
;;; 契约：
;;;   1. 列表项是不是「显式自定义 marker」由模型谓词 LIST-ITEM-EXPLICIT-MARKER-P 决定
;;;      （无序别名 `-` `*` `+`、任务项、自动编号项都不算）；LaTeX 导出不再比较渲染文字。
;;;   2. 公式标签与脚注 marker 的默认显示文字由显示层函数给出
;;;      （EIKON-EQUATION-DEFAULT-LABEL / EIKON-FOOTNOTE-DEFAULT-MARKER）。
;;;   3. 文献条目的 `cite/<key>` 约定收在一组 accessor 里
;;;      （CITATION-ENTRY-LABEL / CITATION-KEY-FROM-LABEL / CROSS-REFERENCE-ENTRY-CITATION-KEY）。
;;;   4. 附录切换（:appendix t）与「第一个附录标题」由模型给出
;;;      （HEADING-APPENDIX-P / DOCUMENT-APPENDIX-START-HEADING）；编号、显示、结构与导出共用。
;;;   5. 表格形状/表头/题注由模型给出（TABLE-COLUMN-COUNT / TABLE-HEADER-ROWS /
;;;      BLOCK-CAPTION-NODE / TABLE-ROW-CELLS），导出器不重算、不内部 :: 访问。
;;;
;;; 新符号都用 FIND-SYMBOL 取：父提交上没有这些导出时探针干净失败，而不是读错误。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t)
      (ql:quickload "eikonal.eikon" :silent t)
      (ql:quickload "eikonal.eikon.generic" :silent t)
      (ql:quickload "eikonal.export/latex" :silent t))
  (error (e)
    (format t "~&@@@ ERROR-LOAD: ~a" (substitute #\Space #\Newline (princ-to-string e)))
    (finish-output)
    (uiop:quit 1)))
(format t "~&@@@ 环境就绪") (finish-output)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]" ok name detail)
  (finish-output)
  ok)

(defun ext-fn (name package)
  "已导出的函数；父提交上没有（或未导出）时给 NIL。"
  (multiple-value-bind (symbol status) (find-symbol name package)
    (and symbol (eq status :external) (fboundp symbol) (symbol-function symbol))))

(defun item (text &rest attributes)
  (eikonal.document:make-block
   :list-item (list (eikonal.document:make-text-run text))
   :attributes attributes))

(defun heading (text &rest attributes)
  (eikonal.document:make-block
   :heading (list (eikonal.document:make-text-run text))
   :attributes attributes))

(defun cell (text)
  (eikonal.document:make-block
   :table-cell (list (eikonal.document:make-text-run text))))

(defun row (&rest texts)
  (eikonal.document:make-block :table-row (mapcar #'cell texts)))

(defun doc (&rest nodes)
  (eikonal.eikon:make-eikon-document
   :style (eikonal.eikon:find-eikon-style "generic")
   :style-name "generic"
   :nodes nodes))

(defun export-latex (nodes document)
  (let ((eikonal.eikon::*eikonal-export-document* document))
    (eikonal.eikon::eikon-latex-blocks nodes nil :skip-first-heading nil)))

(defun count-occurrences (needle haystack)
  (loop with start = 0 and n = 0
        for at = (search needle haystack :start2 start)
        while at
        do (incf n) (setf start (+ at (length needle)))
        finally (return n)))

(defun run-checks ()
  (let* ((explicit-p (ext-fn "LIST-ITEM-EXPLICIT-MARKER-P" "EIKONAL.DOCUMENT"))
         (equation-default (ext-fn "EIKON-EQUATION-DEFAULT-LABEL" "EIKONAL.EIKON"))
         (footnote-default (ext-fn "EIKON-FOOTNOTE-DEFAULT-MARKER" "EIKONAL.EIKON"))
         (cite-label (ext-fn "CITATION-ENTRY-LABEL" "EIKONAL.EIKON"))
         (cite-key (ext-fn "CITATION-KEY-FROM-LABEL" "EIKONAL.EIKON"))
         (entry-key (ext-fn "CROSS-REFERENCE-ENTRY-CITATION-KEY" "EIKONAL.EIKON"))
         (appendix-p (ext-fn "HEADING-APPENDIX-P" "EIKONAL.DOCUMENT"))
         (appendix-start (ext-fn "DOCUMENT-APPENDIX-START-HEADING" "EIKONAL.DOCUMENT"))
         (column-count (ext-fn "TABLE-COLUMN-COUNT" "EIKONAL.DOCUMENT"))
         (header-rows (ext-fn "TABLE-HEADER-ROWS" "EIKONAL.DOCUMENT"))
         (caption-node (ext-fn "BLOCK-CAPTION-NODE" "EIKONAL.DOCUMENT"))
         (row-cells (ext-fn "TABLE-ROW-CELLS" "EIKONAL.DOCUMENT")))
    ;; 1. 列表项分类
    (let* ((custom (item "自定义" :marker "3)"))
           (md (item "Markdown" :ordered t :marker "2."))
           (dash (item "破折号" :marker "-"))
           (star (item "星号" :marker "*"))
           (plus (item "加号" :marker "+"))
           (task (item "任务" :checked t))
           (auto (item "自动" :ordered t))
           (plain (item "普通"))
           (items (list custom md dash star plus task auto plain))
           (list-doc (doc custom md dash star plus task auto plain))
           (latex (export-latex items list-doc)))
      (check "模型：LIST-ITEM-EXPLICIT-MARKER-P 已导出" (and explicit-p t))
      (check "模型：自定义 marker 判为显式，无序别名/任务/自动编号/普通项都不算"
             (and explicit-p
                  (funcall explicit-p custom)
                  (funcall explicit-p md)
                  (not (funcall explicit-p dash))
                  (not (funcall explicit-p star))
                  (not (funcall explicit-p plus))
                  (not (funcall explicit-p task))
                  (not (funcall explicit-p auto))
                  (not (funcall explicit-p plain)))
             (format nil "custom=~a md=~a dash=~a task=~a auto=~a"
                     (and explicit-p (funcall explicit-p custom))
                     (and explicit-p (funcall explicit-p md))
                     (and explicit-p (funcall explicit-p dash))
                     (and explicit-p (funcall explicit-p task))
                     (and explicit-p (funcall explicit-p auto))))
      (check "LaTeX：只有显式自定义 marker 用 description，其余进 itemize/enumerate"
             (and (= (count-occurrences "\\begin{description}" latex) 2)
                  (search "\\item[3)] " latex)
                  (search "\\item[2.] " latex)
                  (= (count-occurrences "\\begin{itemize}" latex) 5)
                  (= (count-occurrences "\\begin{enumerate}" latex) 1))
             (format nil "description=~d itemize=~d enumerate=~d"
                     (count-occurrences "\\begin{description}" latex)
                     (count-occurrences "\\begin{itemize}" latex)
                     (count-occurrences "\\begin{enumerate}" latex))))

    ;; 2. 公式/脚注默认文字
    (check "显示层：EIKON-EQUATION-DEFAULT-LABEL / EIKON-FOOTNOTE-DEFAULT-MARKER 给出默认格式"
           (and equation-default footnote-default
                (equal (funcall equation-default "3") "(3)")
                (equal (funcall equation-default nil) "")
                (equal (funcall footnote-default 3) "3")
                (equal (funcall footnote-default 3 :text) "[3]"))
           (format nil "eq=~s fn=~s fn-text=~s"
                   (and equation-default (funcall equation-default "3"))
                   (and footnote-default (funcall footnote-default 3))
                   (and footnote-default (funcall footnote-default 3 :text))))

    ;; 3. 文献键 accessor
    (let* ((ctor-symbol (find-symbol "%MAKE-CROSS-REFERENCE-ENTRY" "EIKONAL.EIKON"))
           (ctor (and ctor-symbol (fboundp ctor-symbol) (symbol-function ctor-symbol)))
           (entry (and ctor cite-label
                       (funcall ctor :kind :citation :number "1"
                                :label (funcall cite-label "knuth84")
                                :object nil :node nil :path nil
                                :caption "Knuth 1984" :level nil)))
           (figure-entry (and ctor
                              (funcall ctor :kind :figure :number "1" :label "fig/x"
                                       :object nil :node nil :path nil
                                       :caption nil :level nil))))
      (check "引用键：CITATION-ENTRY-LABEL / CITATION-KEY-FROM-LABEL / CROSS-REFERENCE-ENTRY-CITATION-KEY 已导出"
             (and cite-label cite-key entry-key t))
      (check "引用键：entry label ↔ key 往返，非文献条目与 nil 给 NIL"
             (and cite-label cite-key entry-key
                  (equal (funcall cite-label "knuth84") "cite/knuth84")
                  (equal (funcall cite-key "cite/knuth84") "knuth84")
                  (null (funcall cite-key "fig/x"))
                  (null (funcall cite-key nil))
                  (equal (funcall entry-key entry) "knuth84")
                  (null (funcall entry-key figure-entry))
                  (null (funcall entry-key nil)))
             (format nil "label=~s key=~s entry=~s"
                     (and cite-label (funcall cite-label "knuth84"))
                     (and cite-key (funcall cite-key "cite/knuth84"))
                     (and entry-key (funcall entry-key entry)))))

    ;; 4. 附录切换
    (let* ((intro (heading "引言" :level 1))
           (ap1 (heading "附录甲" :level 1 :appendix t))
           (middle (heading "中间一节" :level 1))
           (ap2 (heading "附录乙" :level 1 :appendix t))
           (paragraph (eikonal.document:make-block
                       :paragraph (list (eikonal.document:make-text-run "不是标题"))
                       :attributes '(:appendix t)))
           (appendix-doc (doc intro ap1 middle ap2))
           (latex (export-latex (list intro ap1 middle ap2) appendix-doc))
           (numbering (eikonal.typesetting:document-numbering appendix-doc)))
      (check "模型：HEADING-APPENDIX-P / DOCUMENT-APPENDIX-START-HEADING 已导出"
             (and appendix-p appendix-start t))
      (check "模型：附录谓词只认标题块的 :appendix t，起始标题是文档序第一个"
             (and appendix-p appendix-start
                  (funcall appendix-p ap1)
                  (funcall appendix-p ap2)
                  (not (funcall appendix-p intro))
                  (not (funcall appendix-p paragraph))
                  (eq (funcall appendix-start appendix-doc) ap1)
                  (null (funcall appendix-start (doc intro middle))))
             (format nil "start=~a"
                     (and appendix-start
                          (eikonal.document:node-plain-text
                           (funcall appendix-start appendix-doc)))))
      (check "LaTeX：多处附录标记只写一次 \\appendix，正文只有一个"
             (and (= (count-occurrences "\\appendix" latex) 1)
                  (equal (gethash ap1 (eikonal.typesetting:document-numbering-headings
                                       numbering))
                         "A")
                  (equal (gethash middle (eikonal.typesetting:document-numbering-headings
                                          numbering))
                         "B")
                  (equal (gethash ap2 (eikonal.typesetting:document-numbering-headings
                                       numbering))
                         "C"))
             (format nil "appendix=~d ap1=~s ap2=~s"
                     (count-occurrences "\\appendix" latex)
                     (gethash ap1 (eikonal.typesetting:document-numbering-headings
                                   numbering))
                     (gethash ap2 (eikonal.typesetting:document-numbering-headings
                                   numbering)))))

    ;; 5. 表格形状/表头/题注
    (let* ((caption (eikonal.document:make-block
                     :caption (list (eikonal.document:make-text-run "表题"))))
           (table (eikonal.document:make-block
                   :table (list (row "A" "B" "C") (row "D" "E") caption)
                   :attributes '(:header-rows 1)))
           (empty-table (eikonal.document:make-block :table nil))
           (latex (export-latex (list table) (doc table))))
      (check "模型：TABLE-COLUMN-COUNT / TABLE-HEADER-ROWS / BLOCK-CAPTION-NODE / TABLE-ROW-CELLS 已导出"
             (and column-count header-rows caption-node row-cells t))
      (check "模型：列数按最宽行（至少 1）、表头行数、题注块"
             (and column-count header-rows caption-node
                  (eql (funcall column-count table) 3)
                  (eql (funcall column-count empty-table) 1)
                  (eql (funcall header-rows table) 1)
                  (eq (funcall caption-node table) caption)
                  (null (funcall caption-node empty-table)))
             (format nil "cols=~s empty-cols=~s header=~s caption=~s"
                     (and column-count (funcall column-count table))
                     (and column-count (funcall column-count empty-table))
                     (and header-rows (funcall header-rows table))
                     (and caption-node (eq (funcall caption-node table) caption))))
      (check "LaTeX：表格按最宽行列数、题注走题注块、表头后一条横线"
             (and (search "\\begin{tabular}{lll}" latex)
                  (search "\\caption*{表题}" latex)
                  (search "A & B & C \\\\" latex)
                  (search "D & E \\\\" latex)
                  (= (count-occurrences "\\hline" latex) 1))
             (format nil "tabular=~a caption=~a hline=~d"
                     (and (search "\\begin{tabular}{lll}" latex) t)
                     (and (search "\\caption*{表题}" latex) t)
                     (count-occurrences "\\hline" latex))))))

(handler-case (run-checks)
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a" (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ MODEL-COMPONENTS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ MODEL-COMPONENTS-OK") (uiop:quit 0))
    (progn (format t "~&@@@ MODEL-COMPONENTS-FAILED") (uiop:quit 1)))
