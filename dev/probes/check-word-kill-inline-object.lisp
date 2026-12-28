;;; check-word-kill-inline-object.lisp --- 删词范围跨过行内公式时不能报「只支持文字节点」。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-word-kill-inline-object.lisp
;;;
;;; 用户 2026-12-27：光标在公式后按 M-BS 提示「只支持文字节点」。
;;; 原因：词运动把行内对象当成词的一部分，DOCUMENT-WORD-RANGE 给出的区间横跨
;;; text / inline-object / text 三个子节点，%TREE-BLOCK-EDIT-SPAN 以「整段必须是
;;; text / line-break」拒掉。契约：纯删除允许被删段跨过行内对象（对象一起删掉），
;;; 端点仍须是文字；插入/替换的检查不变。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t)
      (ql:quickload "eikonal.eikon" :silent t)
      (ql:quickload "eikonal.math" :silent t))
  (error (e)
    (format t "~&@@@ ERROR-LOAD: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1)))
(format t "~&@@@ 环境就绪~%") (finish-output)

(eikonal.base:define-mode probe-word-kill-inline-mode
    (:description "Probe word kill across inline object" :lighter "PWI"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-word-kill-inline-mode))
  '(:text.edit :selection :copy :block.edit :inline.object))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push (list name detail) *failed*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%"
          ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun make-probe-document ()
  "段落块：文字 + 行内公式 + 文字（和用户页「Discretization」那一段同形）。"
  (let ((formula (eikonal.math:make-math-formula
                  (eikonal.math:seq #\z #\i) :style :inline)))
    (eikonal.eikon::make-eikon-document
     :fields '(("title" . "Doc Title"))
     :nodes (list
             (eikonal.document:make-block
              :paragraph
              (list (eikonal.document:make-text-run "real); contour branch labels ")
                    (eikonal.document:make-inline-object formula)
                    (eikonal.document:make-text-run "; cell indices")))))))

(defun find-block-root (document)
  "含行内对象那个段落块的下标（页头字段会先占根层节点，不写死）。"
  (loop for i below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document i)
        when (and (eq (eikonal.document:node-kind node) :block)
                  (search "contour branch labels"
                          (or (eikonal.document:node-plain-text node) "")))
          do (return i)))

(defun child-kinds (document root)
  (mapcar #'eikonal.document:node-kind
          (eikonal.document:node-children
           (eikonal.document:document-node-at document root))))

(defun span-children (range)
  "RANGE 端点的子节点下标 (s . e)。"
  (let ((sp (eikonal.document:document-position-path
             (eikonal.document:document-range-start range)))
        (ep (eikonal.document:document-position-path
             (eikonal.document:document-range-end range))))
    (cons (aref sp (1- (length sp))) (aref ep (1- (length ep))))))

(defun try-delete (document range)
  "与 %DOCUMENT-EDITOR-KILL-RANGE 一样走 session :delete-text；返回 (values err session)。"
  (let* ((session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-word-kill-inline-mode))
         (normalized (eikonal.editor.surface:%document-surface-normalize-range
                      document range))
         (err (handler-case
                  (progn (eikonal.base:session-edit
                          session :delete-text :range normalized)
                         nil)
                (error (e) (substitute #\Space #\Newline
                                       (princ-to-string e))))))
    (values err session)))

(defun run ()
  ;; 向后：光标落在公式后那段文字的开头几格，向后词范围横跨行内对象。
  (let* ((document (make-probe-document))
         (root (find-block-root document))
         (kids (and root (child-kinds document root)))
         (caret (and root
                     (loop for off from 0 to 3
                           for pos = (eikonal.document:make-document-position-path
                                      (vector root 2) off)
                           for range = (eikonal.editor.surface:document-word-range
                                        document pos :backward :kind :prose)
                           when (and range
                                     (/= (car (span-children range))
                                         (cdr (span-children range))))
                             return (cons pos range))))
         (pos (car caret))
         (range (cdr caret)))
    (check "段落块是 text / inline-object / text"
           (equal kids '(:text :inline-object :text))
           (format nil "kids=~s" kids))
    (check "公式后按词向后：范围跨过行内对象"
           (and range)
           (format nil "pos=~s range=~s" pos range))
    (when range
      (multiple-value-bind (err session) (try-delete document range)
        (let* ((text (eikonal.document:document-plain-text
                      (eikonal.base:session-document session)))
               (kinds (child-kinds (eikonal.base:session-document session) root)))
          (check "向后删词不报「只支持文字节点」"
                 (null err)
                 (format nil "err=~a" err))
          (check "跨对象删词：行内公式一起删掉，前后文字还在"
                 (and (null err)
                      (not (member :inline-object kinds))
                      (search "real); contour branch" text)
                      (search "cell indices" text))
                 (format nil "kinds=~s text=~s" kinds text))))))

  ;; 向前（M-d）：光标在前一段文字里，向前词范围同样横跨行内对象。
  (let* ((document (make-probe-document))
         (root (find-block-root document))
         (caret (loop for off from 0 to 27
                      for pos = (eikonal.document:make-document-position-path
                                 (vector root 0) off)
                      for range = (eikonal.editor.surface:document-word-range
                                   document pos :forward :kind :prose)
                      when (and range
                                (/= (car (span-children range))
                                    (cdr (span-children range))))
                        return (cons pos range)))
         (range (cdr caret)))
    (when range
      (multiple-value-bind (err session) (try-delete document range)
        (let* ((text (eikonal.document:document-plain-text
                      (eikonal.base:session-document session)))
               (kinds (child-kinds (eikonal.base:session-document session) root)))
          (check "向前删词不报「只支持文字节点」，公式一起删掉"
                 (and (null err)
                      (not (member :inline-object kinds))
                      (search "real); contour" text))
                 (format nil "err=~a kinds=~s text=~s" err kinds text)))))))

(handler-case (run)
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ WORD-KILL-INLINE-OBJECT：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(dolist (f (reverse *failed*))
  (let ((detail (second f)))
    (format t "~&@@@ 失败：~a | ~a~%" (first f)
            (and detail (subseq detail 0 (min 160 (length detail)))))))
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ WORD-KILL-INLINE-OBJECT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ WORD-KILL-INLINE-OBJECT-FAILED~%") (uiop:quit 1)))
