;;; check-cross-block-edit-repaint.lisp --- 跨行/跨块删除后的局部重画必须和整块刷新
;;; 逐像素一致，不能把旧版面的行留在屏幕下方（2026-12-25 用户截图）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-cross-block-edit-repaint.lisp
;;;
;;; 场景：段落 P、标题 H、显示公式 F。逐字删掉 H 前先做一次小编辑，让局部重画路径
;;; 真正接管（编辑后的首帧会先整块可见区重画，之后屏幕才只更新变了的行带）。再把
;;; 从 H 开头到 F 开头的整段删掉：新版只剩 P 和 F；旧版的 F 在更低的位置。若行带
;;; 只看新版末尾，旧 F 会留在新屏幕下方——用户截图里跨过章节和公式之后的错位/重影。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-cross-block-edit-repaint/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.eikon.generic" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)
(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)
(defvar *error* nil)
(defvar *page-path* nil)
(defvar *before* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push (list name detail) *failed*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-cb-snapshot ()
  (let* ((top (eikonal.clim:frame-top-level-sheet eikonal.clim:*application-frame*))
         (mirror (or (eikonal.clim:sheet-direct-mirror top)
                     (eikonal.clim:sheet-mirrored-ancestor top)))
         (image (and mirror (eikonal.clim.render:image-mirror-image mirror)))
         (array (and image (eikonal.clim.extensions:pattern-array image)))
         (width (and array (array-dimension array 1)))
         (height (and array (array-dimension array 0))))
    (when array
      (let ((copy (make-array (list height width))))
        (dotimes (y height)
          (dotimes (x width)
            (setf (aref copy y x) (aref array y x))))
        (list :width width :height height :pixels copy)))))

(defun probe-cb-diff (a-snap b-snap)
  (let ((a (getf a-snap :pixels))
        (b (getf b-snap :pixels))
        (width (getf a-snap :width))
        (height (getf a-snap :height))
        (count 0) (x0 nil) (y0 nil) (x1 nil) (y1 nil))
    (dotimes (y height)
      (dotimes (x width)
        (unless (= (logand (aref a y x) #xffffff)
                   (logand (aref b y x) #xffffff))
          (incf count)
          (setf x0 (if x0 (min x0 x) x) x1 (if x1 (max x1 x) x)
                y0 (if y0 (min y0 y) y) y1 (if y1 (max y1 y) y)))))
    (list :count count :bbox (and x0 (list x0 y0 x1 y1)))))

(defun probe-cb-find-top (document needle)
  (loop for i below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document i)
        when (search needle (eikonal.document:node-plain-text node))
          do (return i)))

(defun probe-cb-next-inline-object (document from)
  (loop for i from (1+ from) below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document i)
        when (eq (eikonal.document:node-kind node) :inline-object)
          do (return i)))

(define-internal-command (com-probe-cross-block-edit-repaint :command-table global-table) ()
  (setf cl-user::*result* nil cl-user::*error* nil cl-user::*before* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*))
        (open-path (namestring cl-user::*page-path*))
        (sleep 1.0)
        (let* ((pane (eikonal.editor.api:editor-window frame))
               (session (eikonal.editor.surface:document-surface-session pane))
               (document (and session (eikonal.base:session-document session))))
          (if (null (and pane session document))
              (setf cl-user::*result* (list :no-document))
              (progn
                ;; 先把保留页录好；第一次编辑会走整块可见区重画并记下 painted scroll。
                (eikonal.editor.surface::document-surface-refresh pane)
                (sleep 0.1)
                (let* ((keep (probe-cb-find-top document "Keep this paragraph"))
                       (keep-node (and keep (eikonal.document:document-node-at document keep))))
                  (unless (and keep (eq (eikonal.document:node-kind keep-node) :text))
                    (error "探针文档找不到可编辑的保留段落"))
                  (let* ((keep-end (length (eikonal.document:node-text keep-node)))
                         (char-start (eikonal.document:document-position-from-path
                                      document (vector keep) (1- keep-end)))
                         (char-end (eikonal.document:document-position-from-path
                                    document (vector keep) keep-end)))
                    ;; 第一次编辑：删掉保留段落最后一个字符，仅用来把局部重画准备好。
                    (base:session-edit session :delete-text
                                       :range (eikonal.document:make-document-range
                                               char-start char-end))
                    (eikonal.editor.surface:document-surface-apply-caret pane char-start :prefix nil)
                    (eikonal.editor.surface::%document-editor-after-edit pane)
                    (sleep 0.1)
                    (let* ((h (probe-cb-find-top document "Gone heading"))
                           (formula (and h (probe-cb-next-inline-object document h))))
                      (unless (and h formula)
                        (error "探针文档找不到标题后的显示公式"))
                      (let* ((h-start (eikonal.document:document-position-from-path
                                       document (vector h) 0))
                             (f-start (eikonal.document:document-position-from-path
                                       document (vector formula) 0))
                             (nodes-before (eikonal.document:document-node-count document))
                             (text-before (eikonal.document:document-plain-text document))
                             (scroll (eikonal.editor.surface::document-surface-scroll-value pane))
                             (painted (gethash pane
                                               eikonal.editor.surface::*document-surface-painted-scroll*)))
                        ;; 光标摆在旧版面的公式行：用户正是从这里往回删。
                        (eikonal.editor.surface:document-surface-apply-caret
                         pane f-start :prefix nil)
                        (sleep 0.05)
                        (setf cl-user::*before*
                              (list :painted painted :scroll scroll
                                    :h h :formula formula))
                        (eikonal.editor.surface::%document-editor-kill-range
                         pane session
                         (eikonal.document:make-document-range h-start f-start))
                        (let* ((imm (probe-cb-snapshot))
                               (doc2 (eikonal.base:session-document session))
                               (nodes-after (eikonal.document:document-node-count doc2))
                               (text-after (eikonal.document:document-plain-text doc2)))
                          (eikonal.editor.surface::document-surface-refresh pane)
                          (sleep 0.15)
                          (let ((full (probe-cb-snapshot)))
                            (setf cl-user::*result*
                                  (list :nodes-before nodes-before
                                        :nodes-after nodes-after
                                        :removed-heading-p
                                        (and (search "Gone heading" text-before)
                                             (not (search "Gone heading" text-after)))
                                        :formula-kept-p (search "After the formula" text-after)
                                        :scroll-scroll
                                        (list scroll
                                              (eikonal.editor.surface::document-surface-scroll-value pane))
                                        :painted painted
                                        :diff-imm-full (probe-cb-diff imm full)
                                        :diff-before-full
                                        (probe-cb-diff (probe-cb-snapshot) full)))))))))))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(defun probe-cb-write-page (path)
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string
     (format nil
             "(preamble :version 1 :requires (\"eikonal.math\") :style :generic :title \"Cross-block edit\")~%(document~%(block :heading (list \"Header one\") :attributes (quote (:level 1)))~%\"Keep this paragraph before the removed heading.\"~%:line~%(block :heading (list \"Gone heading\") :attributes (quote (:level 1)))~%:line~%(math (seq (frac #\\a #\\b) #\\= (frac #\\c #\\d)) :scale nil :ink nil :label nil :number nil :style :display)~%\"After the formula.\"~%)~%")
     out))
  path)

(unwind-protect
     (progn
       (setf *page-path*
             (probe-cb-write-page
              (merge-pathnames ".scratch/cross-block-edit-repaint.eikon"
                               (uiop:getcwd))))
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "cross-block edit repaint probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-cross-block-edit-repaint))
       (wait-until (lambda () (or *result* *error*)))
       (cond
         (*error*
          (check "探针执行不报错" nil (princ-to-string *error*)))
         ((null *result*)
          (check "探针拿到结果" nil "timeout"))
         (t
          (let* ((result *result*)
                 (diff (getf result :diff-imm-full))
                 (scroll-pair (getf result :scroll-scroll)))
            (format t "~&@@@ 结果=~s~%" result)
            (check "局部重画已接管（第一次编辑记下了 painted scroll）"
                   (and (getf result :painted)
                        (eql (first scroll-pair) (second scroll-pair)))
                   (format nil "painted=~s scroll=~s"
                           (getf result :painted) scroll-pair))
            (check "跨块删除真的删掉了标题，公式和段落保留"
                   (and (getf result :removed-heading-p)
                        (getf result :formula-kept-p)
                        (< (getf result :nodes-after)
                           (getf result :nodes-before)))
                   (format nil "nodes ~s -> ~s removed-heading-p=~s formula-kept-p=~s"
                           (getf result :nodes-before) (getf result :nodes-after)
                           (getf result :removed-heading-p)
                           (getf result :formula-kept-p)))
            (check "跨块删除后的局部重画像素 == 整块刷新"
                   (zerop (or (getf diff :count) 1))
                   (format nil "diff=~s" diff))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ CROSS-BLOCK-EDIT-REPAINT：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(dolist (failure (reverse *failed*))
  (format t "~&@@@ 失败：~a | ~a~%" (first failure) (second failure)))
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CROSS-BLOCK-EDIT-REPAINT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CROSS-BLOCK-EDIT-REPAINT-FAILED~%") (uiop:quit 1)))
