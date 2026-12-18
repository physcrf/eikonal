;;; check-external-page-reload.lisp --- 外部改写页面文件后自动重读（工单 20261217-204838-3910）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-external-page-reload.lisp
;;;
;;; 用户 2026-12-17：用外部脚本改写 main_v2.eikon 后窗口里还是旧内容，页面 revision
;;; 一直停在 1，只有重启编辑器才看得到。修法是打开中的 tree 页面按节拍回头看盘：
;;; 盘上 write-date/字节数变了、而本页没有未保存修改，就换上新读的 session。
;;; 这里直接驱动 DOCUMENT-EXTERNAL-RELOAD-SWEEP-PANES（节拍回调与 M-x 重读共用同一
;;; 条路）：
;;;   1. 盘上没变 → 不动；
;;;   2. 外部改写、页面干净 → 窗格换成新 session，旧内容让位；
;;;   3. 再扫一遍 → 不再重读；
;;;   4. 页面有未保存修改时外部改写 → 绝不覆盖。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload '("eikonal.editor" "eikonal.eikon" "eikonal.image" "eikonal.math")
                :silent t))

(unless (fboundp 'eikonal.editor.surface::document-external-reload-sweep-panes)
  ;; 父版本没有这条自动重读路径：打开中的页面从不回头看盘，正是工单报的状态。
  (format t "~&@@@ 失败 没有 DOCUMENT-EXTERNAL-RELOAD-SWEEP-PANES（外部改写不会自动重读）~%")
  (finish-output)
  (format t "~&@@@ EXTERNAL-PAGE-RELOAD-FAILED~%")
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
  "写出一个最小 v1 页面：固定导言 + BODY。"
  (with-open-file (s path :direction :output :if-exists :supersede :if-does-not-exist :create)
    (write-line "(preamble :version 1 :requires ())" s)
    (write-string body s)
    (terpri s)))

(defun page-text (session)
  "窗格 session 的页面正文；NIL 答 \"<nil>\"，失败信息里直接看出来。"
  (let ((doc (and session (eikonal.base:session-document session))))
    (if (null doc)
        "<nil>"
        (or (eikonal.document:document-plain-text doc) ""))))

(defun run-checks (path)
  (write-page path "(document \"old text\")")
  (let* ((document (eikonal.base:tree-document-load path))
         (session (and document
                       (eikonal.base:make-document-session document :backend :tree)))
         (pane (make-instance 'eikonal.editor.surface:document-surface-pane
                              :width 400 :height 300))
         (sweep (lambda ()
                  (eikonal.editor.surface::document-external-reload-sweep-panes
                   (list pane) nil))))
    (check "起始：读到盘上旧页面"
           (and document session (search "old text" (page-text session)))
           (format nil "doc=~s text=~a" document (page-text session)))
    (eikonal.editor.surface:document-surface-set-session pane session)
    ;; 1. 盘上没变 → 一个也不重读。
    (check "盘上没变时不重读" (zerop (funcall sweep)))
    ;; 2. 外部脚本改写（等过秒级 write-date 分辨率）。
    (sleep 1.1)
    (write-page path "(document \"new text\" \"second\" \"third\")")
    (let ((n (funcall sweep))
          (fresh (eikonal.editor.surface:document-surface-session pane)))
      (check "外部改写后自动重读（计数 = 1）" (eql n 1) (format nil "n=~s" n))
      (check "窗格换成新 session"
             (and fresh (not (eq fresh session))
                  (not (eq (eikonal.base:session-document fresh) document))))
      (check "新 session 是盘上新内容"
             (and fresh (search "new text" (page-text fresh)))
             (page-text fresh))
      (check "旧 session 原样保留（undo/引用不炸）"
             (search "old text" (page-text session)))
      ;; 3. 再扫一遍 → 盘上和新读的一致，不再重读。
      (check "重读后再扫不重复重读" (zerop (funcall sweep))))
    ;; 4. 页面有未保存修改 → 外部改写不覆盖用户编辑。
    (let ((doc (eikonal.base:session-document
                (eikonal.editor.surface:document-surface-session pane))))
      (setf (eikonal.file-io::tree-document-force-modified-p doc) t)
      (sleep 1.1)
      (write-page path "(document \"third\" \"fourth\" \"fifth\" \"sixth\")")
      (check "有未保存修改时外部改写不覆盖（计数 = 0）"
             (zerop (funcall sweep)))
      (check "未保存修改的页面仍是原来那份"
             (search "new text"
                     (page-text (eikonal.editor.surface:document-surface-session pane)))))))

(let* ((dir (uiop:ensure-directory-pathname
             (format nil "/tmp/eikonal/probe-external-reload-~d/" (get-universal-time))))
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

(format t "~&@@@ EXTERNAL-PAGE-RELOAD：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ EXTERNAL-PAGE-RELOAD-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ EXTERNAL-PAGE-RELOAD-FAILED~%") (uiop:quit 1)))
