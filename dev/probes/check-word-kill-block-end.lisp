;;; check-word-kill-block-end.lisp --- M-backspace 在块尾（标题/段落末尾）要删掉前面的词。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-word-kill-block-end.lisp
;;;
;;; 用户 2026-12-25：光标在标题块文字末尾按 M-backspace 无反应（不删字、不报错）。
;;; 原因：块尾 gap 的规范写法是 (make-document-position-path #(块 子数) 0)，
;;; DOCUMENT-NODE-AT-PATH 对它答 NIL，TREE-DOCUMENT-FLAT-OFFSET 便回落到**整篇长度**；
;;; 词边界从篇末往回算，得到的区间横跨多个顶层节点，KILL-RANGE 里的
;;; DOCUMENT-FRAGMENT 抛 DOCUMENT-BOUNDARY-ERROR，命令被静默吞掉。
;;; 契约：块尾 gap 的 flat 偏移 = 该块内容的末尾；词范围落在块内最后一个词上。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t)
      (ql:quickload "eikonal.eikon" :silent t))
  (error (e)
    (format t "~&@@@ ERROR-LOAD: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1)))
(format t "~&@@@ 环境就绪~%") (finish-output)

(eikonal.base:define-mode probe-word-kill-mode
    (:description "Probe word kill at block end" :lighter "PWK"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-word-kill-mode))
  '(:text.edit :selection :copy :block.edit :block.heading :block.heading.numbered))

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
  "标题块（单子节点文字）+ line-break + 顶层正文：块尾 gap 与篇末不同位置。"
  (eikonal.eikon::make-eikon-document
   :fields '(("title" . "Doc Title"))
   :nodes (list
           (eikonal.document:make-block
            :heading
            (list (eikonal.document:make-text-run "Section Alpha"))
            :attributes (list :level 1))
           (eikonal.document:make-line-break)
           (eikonal.document:make-text-run "Tail paragraph text."))))

(defun find-block-root (document text)
  "顶层节点里纯文本等于 TEXT 的块的下标（不写死路径：页头字段会先占根层节点）。"
  (loop for i below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document i)
        when (and (eq (eikonal.document:node-kind node) :block)
                  (equal (eikonal.document:node-plain-text node) text))
          do (return i)))

(defun run ()
  (let* ((document (make-probe-document))
         (total (eikonal.file-io:tree-document-text-length document))
         (root (find-block-root document "Section Alpha"))
         (block-text-end (and root
                              (eikonal.file-io:tree-document-flat-offset
                               document
                               (eikonal.document:make-document-position-path
                                (vector root 0) 13))))
         ;; 块尾 gap 的规范写法：块只有一个子节点，末尾写成 #(块 1) 偏移 0。
         (caret (and root
                     (eikonal.document:make-document-position-path
                      (vector root 1) 0)))
         (caret-flat (and caret
                          (eikonal.file-io:tree-document-flat-offset
                           document caret))))
    (check "块尾 gap 的 flat 偏移 = 块内容末尾（不是整篇长度）"
           (and root caret (= caret-flat block-text-end) (< caret-flat total))
           (format nil "root=~s caret-flat=~s block-end=~s total=~s"
                   root caret-flat block-text-end total))
    (let* ((range (eikonal.editor.surface:document-word-range
                   document caret :backward :kind :prose))
           (text (and range
                      (eikonal.editor.surface:document-surface-range-plain-text
                       document range))))
      (check "块尾按词向后：范围是块内最后一个词"
             (equal text "Alpha")
             (format nil "range=~s text=~s" range text))
      ;; 删除路径：与 %DOCUMENT-EDITOR-KILL-RANGE 一样走 session :delete-text。
      (when range
        (let* ((session (eikonal.base:make-document-session
                         document :backend :tree :mode probe-word-kill-mode))
               (normalized (eikonal.editor.surface:%document-surface-normalize-range
                            document range))
               (err (handler-case
                        (progn (eikonal.base:session-edit
                                session :delete-text :range normalized)
                               nil)
                      (error (e) (substitute #\Space #\Newline
                                             (princ-to-string e))))))
          (let ((text (eikonal.document:document-plain-text
                       (eikonal.base:session-document session))))
            (check "块尾删词：不报错、标题末词被删、后文还在"
                   (and (null err)
                        (null (search "Alpha" text))
                        (search "Section" text)
                        (search "Tail paragraph text." text))
                   (format nil "err=~a text=~s" err text))))))))

(handler-case (run)
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ WORD-KILL-BLOCK-END：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(dolist (f (reverse *failed*))
  (let ((detail (second f)))
    (format t "~&@@@ 失败：~a | ~a~%" (first f)
            (and detail (subseq detail 0 (min 120 (length detail)))))))
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ WORD-KILL-BLOCK-END-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ WORD-KILL-BLOCK-END-FAILED~%") (uiop:quit 1)))
