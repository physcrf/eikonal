;;; TR1 轨迹一（headless 切片）：replace-form → save/load → undo → 源码/image 一致。
;;;
;;;   sbcl --non-interactive --load dev/probes/tr1-source-loop.lisp
;;;
;;; 开一个 offscreen frame（命令层寻址需要窗口），但不开真实窗口、不接模型。
(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_SOURCE_WRITE") "1")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defparameter *dir* (merge-pathnames "eikonal-tr1-source/" (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)
(defparameter *path* (merge-pathnames "probe.lisp" *dir*))
(defparameter *original*
  (format nil "(in-package #:cl-user)~%(defun tr1-probe-a () 1)~%(defun tr1-probe-b () 2)~%"))
(with-open-file (out *path* :direction :output :if-exists :supersede
                          :external-format :utf-8)
  (write-string *original* out))

(defparameter *frame* nil)
(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal tr1 source"))


(defun file-text () (uiop:read-file-string *path*))

(defun probe-b-value () (funcall (intern "TR1-PROBE-B" :cl-user)))

(defun run-trace ()
  (check "离屏 frame 起来了"
         (and (wait-until (lambda () (and *frame*
                                          (eikonal.editor.api:editor-window *frame*))))
              (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
  (sleep 0.3)
  (let ((eikonal.clim:*application-frame* *frame*))
    (eikonal.editor.api:open-path (namestring *path*)))
  (sleep 0.3)
  (let* ((eikonal.clim:*application-frame* *frame*)
         (outline (eikonal.editor.platform:lisp-source-outline
                   (namestring *path*) *frame*))
         (revision (getf outline :revision))
         (form (find "TR1-PROBE-B" (getf outline :forms)
                     :key (lambda (row) (getf row :name))
                     :test #'string-equal))
         (new-text "(defun tr1-probe-b () 3)"))
    (check "outline 找到第二个顶层 form" (and form (getf form :name)))
    (let ((preview (eikonal.editor.platform:lisp-source-replace-form
                    (namestring *path*) new-text
                    :index-number (getf form :index) :revision revision
                    :dry-run t :frame *frame*)))
      (check "dry-run 给出旧文本与新文本"
             (and (search "tr1-probe-b () 2" (getf preview :old-text))
                  (string= new-text (getf preview :new-text)))
             (getf preview :old-text)))
    (let ((result (eikonal.editor.platform:lisp-source-replace-form
                   (namestring *path*) new-text
                   :index-number (getf form :index) :revision revision
                   :save t :load t :frame *frame*)))
      (check "replace-form 返回 :ok 且已保存"
             (and (eq :ok (getf result :status)) (getf result :saved)))
      (check "文件里是替换后的文本" (search "tr1-probe-b () 3" (file-text)))
      ;; :LOAD T 走的是编辑器的 eval 通道；探针在自己的镜像里再 load 一次文件，
      ;; 断言「文件里的定义」在 image 里生效（不依赖那个通道的副作用）。
      (load *path*)
      (check "load 后 image 里是替换后的定义" (= 3 (probe-b-value))))
    (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
           (session (and surface (eikonal.editor.api:document-surface-session surface)))
           (document (and session (eikonal.editor.api:session-document session))))
      (check "找得到刚编辑的缓冲区" (not (null document)))
      (when document
        (eikonal.document:document-undo document)
        (check "undo 后缓冲区回到原文本"
               (string= *original* (eikonal.document:document-plain-text document)))
        (eikonal.base:document-save document)
        (load *path*)
        (check "保存并重新 load 后 image 回原定义" (= 2 (probe-b-value)))
        (check "磁盘文件回到原文本" (string= *original* (file-text)))
        (let ((condition
                (handler-case
                    (progn
                      (eikonal.editor.platform:lisp-source-replace-form
                       (namestring *path*) "(defun broken"
                       :index-number (getf form :index)
                       :revision (eikonal.document:document-revision document)
                       :save t :load t :frame *frame*)
                      nil)
                  (error (caught) caught))))
          (check "不可读的新形式被拒绝" (typep condition 'error))
          (check "拒绝后源码没有半改" (string= *original* (file-text))))))))

(let ((ok (handler-case (progn (run-trace) t)
            (error (condition)
              (format t "~&@@@ 失败 未捕获：~a~%" condition)
              nil))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t))
  (format t "~&@@@ TR1 源码回路：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
  (uiop:quit (if (and ok (zerop *failures*)) 0 1)))
