;;; A6：离屏 frame 打开 20 个 knowledge 页面，确认编辑器 session 不是占位。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-wiki-pages-frame.lisp
;;;
;;; 这是 A6 的 agent 侧证据（模式读取 + tree session），不是窗口用眼验收。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defun checkout-root ()
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-parent-directory-pathname
    (uiop:pathname-directory-pathname *load-truename*))))

(defun corpus-pages ()
  (let ((root (merge-pathnames "eikonal.knowledge/eikonal.wiki/corpus/"
                               (uiop:pathname-parent-directory-pathname
                                (checkout-root)))))
    (labels ((walk (dir)
               (append (uiop:directory-files dir)
                       (mapcan #'walk (uiop:subdirectories dir)))))
      (sort (remove-if-not (lambda (path)
                             (equal "eikon" (pathname-type path)))
                           (walk root))
            #'string< :key #'namestring))))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun placeholder-count (document)
  (count-if (lambda (node)
              (typep node 'eikonal.document:placeholder-object))
            (eikonal.document:document-nodes document)))

(defvar *frame* nil)
(defvar *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal wiki frame probe"))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
       (sleep 0.3)
       (let* ((pages (corpus-pages))
              (sample (subseq pages 100 (min 120 (length pages))))
              (opened 0)
              (placeholders 0))
         (dolist (path sample)
           (let ((eikonal.clim:*application-frame* *frame*))
             (eikonal.editor.api:open-path (namestring path)))
           (let ((ok (wait-until
                      (lambda ()
                        (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
                               (session (and surface
                                             (eikonal.editor.api:document-surface-session
                                              surface)))
                               (document (and session
                                              (eikonal.editor.api:session-document session))))
                          (and document
                               (equal (namestring path)
                                      (ignore-errors
                                        (namestring
                                         (eikonal.base:session-pathname session))))))))))
             (unless ok
               (format t "~&@@@ 打不开 ~a~%" (file-namestring path)))
             (when ok
               (incf opened)
               (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
                      (session (eikonal.editor.api:document-surface-session surface))
                      (document (eikonal.editor.api:session-document session)))
                 (incf placeholders (placeholder-count document))))))
         (check "随机 20 个 knowledge 页面都能在编辑器 session 打开"
                (= opened (length sample))
                (format nil "opened=~d/~d" opened (length sample)))
         (check "打开的页面没有 placeholder"
                (zerop placeholders)
                (format nil "placeholders=~d" placeholders))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ WIKI-FRAME-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ WIKI-FRAME-FAILED~%") (uiop:quit 1)))
