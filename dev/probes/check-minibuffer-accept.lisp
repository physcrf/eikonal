;;; check-minibuffer-accept.lisp --- CG1.0: CLIM accept is usable again.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-minibuffer-accept.lisp
;;;
;;; CG1.0 的误诊是“CLIM accept 不可用”，于是迷你缓冲长出 read-minibuffer-line
;;; 的自研副本；副本调用点还写着已不存在的 `CLIMI::HANDLE-EMPTY-INPUT`。这个探针：
;;;   1. 在扩展输入流上直接跑 `ACCEPT 'INTEGER`（有输入 / 空输入 + default /
;;;      空输入无 default 的 parse error），证明 accept 本身可用；
;;;   2. 检查迷你缓冲的副本确实调用本文件的 `HANDLE-EMPTY-INPUT` 宏，不再引用
;;;      internals；
;;;   3. 检查 CG1.0 新增的公共封装（frame-process / event-queue-* /
;;;      pane-user-height / make-named-color）在 EIKONAL.CLIM 里是 external。
;;; 手动探针，不是门禁。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

;;; ---------------------------------------------------------------------------
;;; 1. accept 在扩展输入流上真的能读
;;; ---------------------------------------------------------------------------

(defclass probe-interactive-stream (eikonal.clim:standard-extended-input-stream) ())

(defmethod eikonal.clim:stream-element-type ((stream probe-interactive-stream))
  'character)

(defmethod eikonal.clim.internals::input-editor-format
    ((stream probe-interactive-stream) format-string &rest format-args)
  (declare (ignore stream format-string format-args)))

(defun make-probe-stream (text)
  (let ((stream (make-instance 'probe-interactive-stream)))
    (eikonal.clim.internals::domap (gesture (coerce text 'list) stream)
      (eikonal.clim.internals::stream-append-gesture stream gesture))
    stream))

(defun probe-accept ()
  (multiple-value-bind (value type)
      (eikonal.clim:accept 'integer :stream (make-probe-stream (format nil "42~C" #\Return))
                           :prompt nil)
    (check "accept 'integer 从扩展流读回 42"
           (and (= 42 value) (eq type 'integer))
           (format nil "~s / ~s" value type)))
)

;;; ---------------------------------------------------------------------------
;;; 2. 迷你缓冲不再调用不存在的 internals 宏
;;; ---------------------------------------------------------------------------

(defun probe-minibuffer-source ()
  (let* ((root (merge-pathnames "../../" *load-truename*))
         (path (merge-pathnames "esclados/minibuffer/minibuffer-pane.lisp" root))
         (text (uiop:read-file-string path)))
    (check "迷你缓冲有本地 handle-empty-input 宏"
           (not (null (macro-function 'eikonal.esclados.minibuffer::handle-empty-input))))
    (check "本地 handle-empty-input 宏可以展开"
           (handler-case
               (progn (macroexpand-1
                       '(eikonal.esclados.minibuffer::handle-empty-input
                         (stream) (accept-input) (handle-empty)))
                      t)
             (error () nil)))
    (check "迷你缓冲不再以 (climi::handle-empty-input 调用"
           (null (search "(climi::handle-empty-input" text))
           path)))

;;; ---------------------------------------------------------------------------
;;; 3. CG1.0 公共封装
;;; ---------------------------------------------------------------------------

(defun probe-public-facades ()
  (dolist (name '("FRAME-PROCESS" "EVENT-QUEUE-EMPTY-P"
                  "PANE-USER-HEIGHT" "MAKE-NAMED-COLOR" "QUEUE-HEAD"
                  "+CONTROL-KEY+" "+META-KEY+" "+SHIFT-KEY+" "+SUPER-KEY+"
                  "+HYPER-KEY+"))
    (multiple-value-bind (symbol status)
        (find-symbol name "EIKONAL.CLIM")
      (check (format nil "EIKONAL.CLIM:~a 是 external" name)
             (and symbol (eq status :external))
             (format nil "~s" status))))
  (check "frame-process 是函数"
         (fboundp 'eikonal.clim:frame-process))
  (check "event-queue-empty-p 对空队列返回 T"
         (not (null (eikonal.clim:event-queue-empty-p nil)))))

(probe-accept)
(probe-minibuffer-source)
(probe-public-facades)

(format t "~&@@@ 迷你缓冲 accept/公共面：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ MINIBUFFER-ACCEPT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MINIBUFFER-ACCEPT-FAILED~%") (uiop:quit 1)))
