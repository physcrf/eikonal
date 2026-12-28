;;; check-external-page-reload-caret.lisp --- 外部改写自动重读后光标/滚动不该跳回文件开头。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-external-page-reload-caret.lisp
;;;
;;; 用户 2026-12-28：用外部脚本改页面文件后自动重读，光标每次都跳到文件开头，
;;; 得重新往后拉才能看内容。DOCUMENT-SURFACE-RELOAD-FROM-DISK 以前把窗格换到新
;;; session 时既不带 caret 也不带 scroll，于是 DOUMENT-SURFACE-SET-SESSION 把
;;; 光标放回 (0,0)、滚动归零。这里直接驱动 DOCUMENT-EXTERNAL-RELOAD-SWEEP-PANES：
;;;   1. 页面干净、光标停在第 4 个节点、滚动 120 → 外部改写后自动重读；
;;;   2. 重读后光标仍在同一节点（不在 (0,0)），滚动仍是 120；
;;;   3. 新 session 确实是盘上新内容。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload '("eikonal.editor" "eikonal.eikon" "eikonal.image" "eikonal.math")
                :silent t))

(unless (fboundp 'eikonal.editor.surface::document-external-reload-sweep-panes)
  (format t "~&@@@ 失败 没有 DOCUMENT-EXTERNAL-RELOAD-SWEEP-PANES（外部改写不会自动重读）~%")
  (finish-output)
  (format t "~&@@@ EXTERNAL-PAGE-RELOAD-CARET-FAILED~%")
  (uiop:quit 1))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun write-page (path body)
  (with-open-file (s path :direction :output :if-exists :supersede :if-does-not-exist :create)
    (write-line "(preamble :version 1 :requires ())" s)
    (write-string body s)
    (terpri s)))

(defun page-text (session)
  (let ((doc (and session (eikonal.base:session-document session))))
    (if (null doc) "<nil>" (or (eikonal.document:document-plain-text doc) ""))))

(defun caret-index (session)
  (let* ((state (and session (eikonal.base:session-view-state session)))
         (position (and state (eikonal.base:view-state-caret state))))
    (and position (eikonal.document:document-position-index position))))

(defun run-checks (path)
  (write-page path "(document \"one\" \"two\" \"three\" \"four\" \"five\" \"six\")")
  (let* ((document (eikonal.base:tree-document-load path))
         (session (and document
                       (eikonal.base:make-document-session document :backend :tree)))
         (pane (make-instance 'eikonal.editor.surface:document-surface-pane
                              :width 400 :height 300))
         (sweep (lambda ()
                  (eikonal.editor.surface::document-external-reload-sweep-panes
                   (list pane) nil))))
    (eikonal.editor.surface:document-surface-set-session pane session)
    ;; 把读者放到文档中间：第 4 个节点、滚动 120。
    (let ((state (eikonal.base:session-view-state session)))
      (setf (eikonal.base:view-state-caret state)
            (eikonal.editor.surface:canonical-document-position
             document (eikonal.document:make-document-position 4 0)))
      (setf (eikonal.base:view-state-scroll state) 120))
    (check "起始：光标在第 4 个节点" (eql 4 (caret-index session))
           (format nil "caret=~s" (caret-index session)))
    (sleep 1.1)
    (write-page path "(document \"one\" \"two\" \"three\" \"four\" \"five\" \"six\" \"seven\")")
    (let* ((n (funcall sweep))
           (fresh (eikonal.editor.surface:document-surface-session pane))
           (state (and fresh (eikonal.base:session-view-state fresh))))
      (check "外部改写后自动重读（计数 = 1）" (eql n 1) (format nil "n=~s" n))
      (check "新 session 是盘上新内容"
             (and fresh (search "seven" (page-text fresh)))
             (page-text fresh))
      (check "重读后光标不在文件开头" (not (eql 0 (caret-index fresh)))
             (format nil "caret=~s" (caret-index fresh)))
      (check "重读后光标仍在第 4 个节点" (eql 4 (caret-index fresh))
             (format nil "caret=~s" (caret-index fresh)))
      (check "重读后滚动位置保持（120）"
             (and state (= 120 (eikonal.base:view-state-scroll state)))
             (format nil "scroll=~s" (and state (eikonal.base:view-state-scroll state)))))))

(let* ((dir (uiop:ensure-directory-pathname
             (format nil "/tmp/eikonal/probe-reload-caret-~d/" (get-universal-time))))
       (path (merge-pathnames "page.eikon" dir)))
  (ensure-directories-exist path)
  (unwind-protect
       (handler-case (run-checks path)
         (error (condition)
           (incf *failures*)
           (format t "~&@@@ 失败 探针抛错：~a~%"
                   (substitute #\space #\newline (format nil "~a" condition)))
           (finish-output)))
    (ignore-errors (uiop:delete-directory-tree dir :validate t))))

(format t "~&@@@ EXTERNAL-PAGE-RELOAD-CARET：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ EXTERNAL-PAGE-RELOAD-CARET-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ EXTERNAL-PAGE-RELOAD-CARET-FAILED~%") (uiop:quit 1)))
