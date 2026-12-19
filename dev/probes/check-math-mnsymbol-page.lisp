;;; check-math-mnsymbol-page.lisp -- .eikon page round-trip for the optional
;;; MnSymbol mode.  A mode formula must persist its mode through the page form;
;;; a default CM formula must remain CM.
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.eikon.generic" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defun mode-plus-map (formula)
  (labels ((walk (node)
             (let ((type (eikonal.math.typesetting::n-type node)))
               (cond
                 ((member type '(:char :wide-char))
                  (let* ((font (eikonal.math.typesetting::n-font node)))
                    (when (and (equal (eikonal.math.typesetting::math-font-name font)
                                      "cmr")
                               (= (eikonal.math.typesetting::math-font-family font) 0)
                               (= (eikonal.math.typesetting::n-character node) 43))
                      (return-from mode-plus-map
                        (gethash 43
                                 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  font))))))
                 ((member type '(:hlist :vlist))
                  (let ((child (eikonal.math.typesetting::n-list node)))
                    (loop while child
                          do (walk child)
                             (setf child
                                   (eikonal.math.typesetting::n-link child)))))))))
    (walk (eikonal.math::formula-box formula))
    nil))

(let* ((cm (eikonal.math:math (eikonal.math:latex-string->node "a+b=c")))
       (mode (eikonal.math:math (eikonal.math:latex-string->node "a+b=c")
                                :mnsymbol-p t))
       (document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.document:make-text-run "CM ")
                               (eikonal.document:make-inline-object cm)
                               (eikonal.document:make-text-run " | Mode ")
                               (eikonal.document:make-inline-object mode))))
       (path (merge-pathnames ".scratch/mnsymbol-page-roundtrip.eikon"
                              (uiop:getcwd))))
  (eikonal.eikon:eikon-document-save document path)
  (let* ((text (uiop:read-file-string path))
         (loaded (eikonal.eikon:eikon-document-load path))
         (loaded-cm (eikonal.document:node-object
                     (eikonal.document:document-node-at loaded 1)))
         (loaded-mode (eikonal.document:node-object
                       (eikonal.document:document-node-at loaded 3))))
    (check "页面写出 mode 公式的 :mnsymbol-p t"
           (search ":mnsymbol-p t" text))
    (check "页面只有 mode 公式写出 :mnsymbol-p"
           (= 1 (loop with start = 0 and count = 0
                      for pos = (search ":mnsymbol-p" text :start2 start)
                      while pos
                      do (incf count)
                         (setf start (+ pos (length ":mnsymbol-p")))
                      finally (return count))))
    (check "CM 公式读回仍是 CM 模式"
           (and (typep loaded-cm 'eikonal.math:formula)
                (not (eikonal.math::formula-mnsymbol-p loaded-cm))))
    (check "mode 公式读回仍是 MnSymbol 模式"
           (and (typep loaded-mode 'eikonal.math:formula)
                (eikonal.math::formula-mnsymbol-p loaded-mode)))
    (check "模式公式读回后 + 仍映射到 MnSymbol"
           (equal (mode-plus-map loaded-mode) "mn10-C-20-plus"))
    (check "CM 公式读回后 + 映射为空"
           (null (mode-plus-map loaded-cm)))
    (check "页面形式往返一致"
           (equal (eikonal.eikon:eikon-document-form document)
                  (eikonal.eikon:eikon-document-form loaded)))))

(let* ((field-path (merge-pathnames ".scratch/mnsymbol-document-field.eikon"
                                         (uiop:getcwd)))
       (source
         "(preamble :version 1 :requires (\"eikonal.math\") :style :generic :mnsymbol-p t)
(document
  (math (seq \"x\"))
  (math (seq \"y\") :mnsymbol-p nil))"))
  (with-open-file (out field-path :direction :output :if-exists :supersede
                                   :if-does-not-exist :create
                                   :external-format :utf-8)
    (write-string source out))
  (let* ((document (eikonal.eikon:eikon-document-load field-path))
         (default-formula (eikonal.document:node-object
                           (eikonal.document:document-node-at document 0)))
         (explicit-cm (eikonal.document:node-object
                       (eikonal.document:document-node-at document 1))))
    (check "preamble :mnsymbol-p t 为未标注公式选择 mode"
           (and (typep default-formula 'eikonal.math:formula)
                (eikonal.math::formula-mnsymbol-p default-formula)))
    (check "公式显式 :mnsymbol-p nil 覆盖文档默认"
           (and (typep explicit-cm 'eikonal.math:formula)
                (not (eikonal.math::formula-mnsymbol-p explicit-cm))))
    (check "文档字段 mnsymbol-p 被文档读取"
           (eq (eikonal.eikon:eikon-document-field document "mnsymbol-p") t))
    (eikonal.eikon:eikon-document-save document field-path)
    (let* ((saved (uiop:read-file-string field-path))
           (reloaded (eikonal.eikon:eikon-document-load field-path))
           (default2 (eikonal.document:node-object
                      (eikonal.document:document-node-at reloaded 0)))
           (explicit2 (eikonal.document:node-object
                       (eikonal.document:document-node-at reloaded 1))))
      (check "文档默认模式公式与显式 nil 都写进页面形式"
             (search ":mnsymbol-p nil" saved))
      (check "显式 :mnsymbol-p nil 往返后仍为 CM"
             (and (typep explicit2 'eikonal.math:formula)
                  (not (eikonal.math::formula-mnsymbol-p explicit2))))
      (check "文档默认模式公式往返后仍为 mode"
             (and (typep default2 'eikonal.math:formula)
                  (eikonal.math::formula-mnsymbol-p default2))))))

(let* ((document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.document:make-text-run "abc"))))
       (session (eikonal.editor.api:make-document-session
                 document
                 :mode (eikonal.editor.api:find-mode "eikon-mode")
                 :backend :tree)))
  (setf (eikonal.eikon:eikon-document-field document "mnsymbol-p") t)
  (let ((formula (eikonal.math:insert-formula-at-caret :session session)))
    (check "文档字段驱动插入公式的默认模式"
           (and (typep formula 'eikonal.math:formula)
                (eikonal.math::formula-mnsymbol-p formula))))
  (let ((formula (eikonal.math:insert-formula-at-caret
                  :session session :mnsymbol-p nil)))
    (check "插入时显式 :mnsymbol-p nil 覆盖文档字段"
           (and (typep formula 'eikonal.math:formula)
                (not (eikonal.math::formula-mnsymbol-p formula))))))

(let* ((document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.document:make-text-run "abc"))))
       (session (eikonal.editor.api:make-document-session
                 document
                 :mode (eikonal.editor.api:find-mode "eikon-mode")
                 :backend :tree)))
  (let ((first (eikonal.math:insert-formula-at-caret :session session)))
    (check "切换前新插入公式默认 CM"
           (and (typep first 'eikonal.math:formula)
                (not (eikonal.math::formula-mnsymbol-p first))))
    (check "切换命令把文档字段设为 t"
           (eq (eikonal.math::toggle-document-mnsymbol-mode session) t))
    (check "开启时已有 CM 公式标记为显式 CM"
           (eikonal.math::formula-mnsymbol-p-explicit-p first))
    (let ((next (eikonal.math:insert-formula-at-caret :session session)))
      (check "开启后新插入公式默认 mode"
             (eikonal.math::formula-mnsymbol-p next)))
    (check "再次切换把文档字段设为 nil"
           (null (eikonal.math::toggle-document-mnsymbol-mode session)))
    (let ((next (eikonal.math:insert-formula-at-caret :session session)))
      (check "关闭后新插入公式默认 CM"
             (not (eikonal.math::formula-mnsymbol-p next))))))

(format t "~&@@@ ~d/~d checks passed~%" (- *checks* *failures*) *checks*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
