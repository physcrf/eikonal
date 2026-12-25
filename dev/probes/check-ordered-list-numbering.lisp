;;; check-ordered-list-numbering.lisp --- 有序列表的编号是现算的（真 enumerate）。
;;;
;;; 用户 2026-12-25：「需要真正的 enumerate，编号应该是自动计数」。契约：
;;;   * :ordered t 列表项不写 :marker；marker 由文档树现算（连续有序项 1,2,3…，
;;;     中间夹非列表项或无序项就重新从 1 数，同一个节点换个文档编号跟着变）。
;;;   * LaTeX 导出把连续有序项合成一个 \begin{enumerate} ... \item ... \end{enumerate}。
;;;   * 旧的显式 :marker（含 Markdown 的 :ordered t + :marker "2."）保持原样。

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

(defun item (text &rest attributes)
  (eikonal.document:make-block
   :list-item (list (eikonal.document:make-text-run text))
   :attributes attributes))

(defun doc (&rest nodes)
  (eikonal.eikon:make-eikon-document
   :style (eikonal.eikon:find-eikon-style "generic")
   :style-name "generic"
   :nodes nodes))

(defun markers (document)
  (loop for i below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document i)
        when (eq (eikonal.document:node-block-kind node) :list-item)
          collect (eikonal.eikon:eikon-list-marker-value document node)))

(defun count-occurrences (needle haystack)
  (loop with start = 0 and n = 0
        for at = (search needle haystack :start2 start)
        while at
        do (incf n) (setf start (+ at (length needle)))
        finally (return n)))

(defun export-latex (nodes)
  (let ((eikonal.eikon::*eikonal-export-document* nil))
    (eikonal.eikon::eikon-latex-blocks nodes nil :skip-first-heading nil)))

(defun doc-fn (name)
  "文档模型列表组件的函数（用 FIND-SYMBOL 取，父提交上没有就返回 NIL）。"
  (let ((symbol (find-symbol name "EIKONAL.DOCUMENT")))
    (and symbol (fboundp symbol) (symbol-function symbol))))

(defun run-checks ()
  (let* ((a (item "A" :ordered t))
         (b (item "B" :ordered t))
         (bullet (item "Bullet"))
         (c (item "C" :ordered t))
         (d (item "D" :ordered t))
         (document (doc a b bullet c d))
         (derived (markers document))
         (alone (eikonal.eikon:eikon-list-marker-value (doc c) c))
         (explicit (markers (doc (item "M" :marker "3)")
                                 (item "Md" :ordered t :marker "2."))))
         (latex-text (export-latex (list a b bullet c d)))
         (attributes (eikonal.document:node-attributes a))
         (want (format nil "\\begin{enumerate}~%\\item A~%\\item B~%\\end{enumerate}"))
         (run (doc-fn "LIST-RUN"))
         (ordinal (doc-fn "LIST-ITEM-ORDINAL")))
    (check "有序项编号由树现算" (equal derived '("1. " "2. " "• " "1. " "2. "))
           (format nil "~s" derived))
    (check "节点属性里没有预先写死的 marker"
           (and (null (getf attributes :marker)) (eq (getf attributes :ordered) t))
           (format nil "~s" attributes))
    (check "同一节点换到单元素文档里从 1 开始"
           (equal alone "1. ") (format nil "~s" alone))
    (check "显式 marker 保持原样"
           (equal explicit '("3) " "2. ")) (format nil "~s" explicit))
    (check "LaTeX 合并成 enumerate"
           (and (= (count-occurrences "\\begin{enumerate}" latex-text) 2)
                (= (count-occurrences "\\end{enumerate}" latex-text) 2)
                (= (count-occurrences "\\item " latex-text) 5)
                (= (count-occurrences "\\begin{itemize}" latex-text) 1)
                (zerop (count-occurrences "\\begin{description}" latex-text)))
           (format nil "enumerate=~d end=~d item=~d itemize=~d desc=~d"
                   (count-occurrences "\\begin{enumerate}" latex-text)
                   (count-occurrences "\\end{enumerate}" latex-text)
                   (count-occurrences "\\item " latex-text)
                   (count-occurrences "\\begin{itemize}" latex-text)
                   (count-occurrences "\\begin{description}" latex-text)))
    (check "LaTeX 第一段连续项是完整 enumerate"
           (and (search want latex-text) t) (format nil "want=~s" want))
    (check "列表段由文档模型切分（list-run）"
           (and run
                (multiple-value-bind (items rest)
                    (funcall run (list a b bullet c d))
                  (and (equal items (list a b))
                       (equal rest (list bullet c d)))))
           (format nil "run=~a" (and run t)))
    (check "列表项序号由文档模型现算（list-item-ordinal）"
           (and ordinal
                (eql (funcall ordinal document b) 2)
                (eql (funcall ordinal (doc c) c) 1)
                (null (funcall ordinal document bullet)))
           (format nil "ordinal=~a" (and ordinal t)))))

(handler-case (run-checks)
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a" (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ ORDERED-LIST-NUMBERING：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ ORDERED-LIST-NUMBERING-OK") (uiop:quit 0))
    (progn (format t "~&@@@ ORDERED-LIST-NUMBERING-FAILED") (uiop:quit 1)))
