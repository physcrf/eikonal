;;; check-title-block.lisp --- 页头 :title 是文档树里的标题块（光标进得去、不编号、写回页头）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-title-block.lisp
;;;
;;; 用户 2026-12-24：「标题本质上应该是和 sec 类似的一个块，光标应该能进去，目前进不去」。
;;;
;;; 契约：
;;;   * 页头 `:title' 在载入时物化成第一个顶层节点：带 `:title t' 的 :heading 块
;;;     （和章节标题同一套块/光标/样式），所以光标进得去、能改字。
;;;   * 标题块不参与章节计数（没有「1 」编号，后面的章节标题仍是「1 」），也不画
;;;     只读标题带（不重复）。
;;;   * 字段 `title' 以节点正文为准；写盘时标题块收回导言 `:title'，正文里没有它，
;;;     读回后结构不变（往返幂等）。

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

(eikonal.base:define-mode probe-title-mode
    (:description "Probe title block" :lighter "PTB"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-title-mode))
  '(:text.edit :selection :copy :block.heading :block.heading.numbered))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push (list name detail) *failed*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (ensure-directories-exist "/tmp/eikonal/")
  (with-open-file (out "/tmp/eikonal/title-block.log"
                       :direction :output :if-exists :append
                       :if-does-not-exist :create)
    (format out "~:[FAIL~;ok  ~] ~a~@[ | ~a~]~%" ok name detail))
  (finish-output)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun title-block-p (node)
  (and node
       (eq (eikonal.document:node-kind node) :block)
       (eq (eikonal.document:node-block-kind node) :heading)
       (getf (eikonal.document:node-attributes node) :title)))

(defun heading-blocks (document)
  (loop for i below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document i)
        when (and (eq (eikonal.document:node-kind node) :block)
                  (eq (eikonal.document:node-block-kind node) :heading))
          collect (list (getf (eikonal.document:node-attributes node) :level)
                        (and (title-block-p node) :title)
                        (eikonal.document:node-plain-text node))))

(defun run ()
  (let* ((document (eikonal.eikon::make-eikon-document
                    :fields '(("title" . "My Title"))
                    :nodes (list (eikonal.document:make-block
                                  :heading
                                  (list (eikonal.document:make-text-run "Sec"))
                                  :attributes (list :level 1))
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "Body."))))
         (n0 (eikonal.document:document-node-at document 0)))
    (check "页头 :title 物化成第一个顶层标题块（带 :title t）"
           (and (title-block-p n0)
                (string= (eikonal.document:node-plain-text n0) "My Title"))
           (format nil "~s" (heading-blocks document)))
    (check "字段 title 以节点正文为准"
           (string= (eikonal.eikon::eikon-document-field document "title") "My Title"))
    (check "标题带不再重复画（display-title 被抑制）"
           (null (eikonal.document:document-display-title document)))
    (let* ((numbering (eikonal.typesetting:document-numbering document))
           (headings (eikonal.typesetting::document-numbering-headings numbering)))
      (check "标题块不计数：标题没有编号，后面的章节标题仍是 1"
             (and (null (gethash n0 headings))
                  (member "1"
                          (loop for i below (eikonal.document:document-node-count document)
                                for n = (eikonal.document:document-node-at document i)
                                unless (title-block-p n)
                                  collect (gethash n headings))
                          :test #'equal))
             (format nil "title=~s others=~s"
                     (gethash n0 headings)
                     (loop for i below (eikonal.document:document-node-count document)
                           for n = (eikonal.document:document-node-at document i)
                           unless (title-block-p n)
                             collect (gethash n headings)))))
    ;; 光标进得去：开一个 offscreen frame，把光标放到标题块第一个文字位置，看版面首行。
    (let* ((session (eikonal.base:make-document-session
                     document :backend :tree :mode probe-title-mode))
           (frame (eikonal.editor.surface:open-document-session
                   session :title "title block probe")))
      (unwind-protect
           (let ((ok (wait-until
                      (lambda ()
                        (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
                          (and pane
                               (eikonal.editor.surface:document-surface-session pane)
                               (eikonal.editor.surface:document-surface-layout pane)))))))
             (check "frame/session 就绪" ok)
             (when ok
               (let* ((pane (eikonal.editor.base::document-editor-editor-pane frame))
                      (position (eikonal.document:document-position-from-path
                                 document (vector 0 0) 0)))
                 (eikonal.editor.surface:document-surface-apply-caret
                  pane position :prefix nil)
                 (eikonal.editor.surface:document-surface-invalidate-layout pane)
                 (eikonal.editor.surface:document-surface-request-refresh pane)
                 (sleep 0.1)
                 (let* ((caret (eikonal.editor.surface:document-surface-caret pane))
                        (layout (eikonal.editor.surface:document-surface-layout pane))
                        (lines (eikonal.typesetting:layout-content-lines layout))
                        (line0 (and (plusp (length lines)) (aref lines 0)))
                        (boxes (and line0
                                    (eikonal.typesetting::content-line-boxes line0)))
                        (hit (and line0
                                  (eikonal.editor.surface::document-surface-position-at-pixel-position
                                   document layout
                                   (+ (eikonal.typesetting::content-line-x line0) 2.0)
                                   (+ (eikonal.typesetting::content-line-y line0) 4.0)))))
                   (check "光标能进标题块：apply-caret 落在第 0 个节点"
                          (and caret
                               (equalp (eikonal.document:document-position-path caret)
                                       #(0 0))
                               (= 0 (eikonal.document:document-position-index caret)))
                          (format nil "caret-path=~s index=~s"
                                  (and caret (eikonal.document:document-position-path caret))
                                  (and caret (eikonal.document:document-position-index caret))))
                   (check "标题行有点击盒、没有生成编号前缀"
                          (and line0 (plusp (length boxes))
                               (null (eikonal.typesetting:content-line-prefix line0)))
                          (format nil "boxes=~d prefix=~s"
                                  (length boxes)
                                  (and line0 (eikonal.typesetting:content-line-prefix line0))))
                   (check "点标题行命中第 0 个节点（标题块）"
                          (and hit
                               (= 0 (eikonal.document:document-position-index hit)))
                          (format nil "hit=~s"
                                  (and hit (eikonal.document:document-position-index hit))))))))
        (ignore-errors (eikonal.clim:frame-exit frame))))
    ;; 写盘往返：标题回到导言，正文没有标题块；读回后结构一致。
    (let* ((text (with-output-to-string (out)
                   (eikonal.eikon::write-eikon-document-to-stream document out)))
           (path (merge-pathnames "eikonal-title-probe/probe-title.eikon"
                                  (uiop:ensure-directory-pathname "/tmp/"))))
      (ensure-directories-exist path)
      (with-open-file (out path :direction :output :if-exists :supersede
                                :if-does-not-exist :create :external-format :utf-8)
        (write-string text out))
      (check "写盘：标题回到导言 :title，正文里没有标题块"
             (and (search ":title \"My Title\"" text)
                  (null (search ":title t" text)))
             (subseq text 0 (min 160 (length text))))
      (let ((reloaded (eikonal.eikon::eikon-document-load path)))
        (check "往返：读回后标题块 + 章节标题各一个，正文没有多写一个标题块"
               (equal (heading-blocks reloaded)
                      '((1 :title "My Title") (1 nil "Sec")))
               (format nil "~s" (heading-blocks reloaded)))
        (check "往返：读回后字段 title 仍是 My Title"
               (string= (eikonal.eikon::eikon-document-field reloaded "title")
                        "My Title"))))))

(handler-case (run)
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (ignore-errors (sb-debug:print-backtrace :count 18))))

(format t "~&@@@ 失败项：~s~%" (reverse *failed*))
(format t "~&@@@ TITLE-BLOCK：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ TITLE-BLOCK-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TITLE-BLOCK-FAILED~%") (uiop:quit 1)))
