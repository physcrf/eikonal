;;; 临时探针：长会话 + 滚动之后，你自己那条消息的浅蓝框到底在不在**可视区**里。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-blue-box-scroll.lisp
;;;
;;; 背景：probe-chat-panel 第 12 节验浅蓝框时，那条用户消息落在输出历史的最顶上
;;; （外接矩形 y≈-1..91），也就是**没滚动**；而用户真机上是几百条的会话、面板滚在
;;; 底部。这里合成一条长会话，把最新那条用户消息的画法（整段重放与增量续画两条路）
;;; 都量一遍：镜像里数浅蓝像素、并打印框记录与用户正文记录的外接矩形，看它们相对
;;; 可视区在哪。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-blue-box-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.render" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)
(defparameter *probe-stdout* *standard-output*)
(defun probe-print (fmt &rest args)
  (apply #'format *probe-stdout* fmt args)
  (finish-output *probe-stdout*))
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (probe-print "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun wait-until (predicate &key (seconds 40))
  (loop repeat (round (* seconds 20)) until (funcall predicate) do (sleep 0.05))
  (funcall predicate))

(defun mirror-image (frame)
  (let ((mirror (eikonal.clim:sheet-direct-mirror
                 (eikonal.clim:frame-top-level-sheet frame))))
    (and mirror (eikonal.clim.render:image-mirror-image mirror))))

(defun blue-pixels (frame)
  "整幅镜像里浅蓝框那一档像素的个数（与 probe-chat-panel 同一套判据）。"
  (let* ((image (mirror-image frame))
         (array (and image (climi::pattern-array image)))
         (iw (and image (climi::pattern-width image)))
         (ih (and image (climi::pattern-height image)))
         (count 0))
    (when (and array iw ih)
      (dotimes (y ih)
        (dotimes (x iw)
          (let* ((pixel (aref array y x))
                 (r (ldb (byte 8 16) pixel))
                 (g (ldb (byte 8 8) pixel))
                 (b (ldb (byte 8 0) pixel)))
            (when (and (<= 175 r 215) (<= 210 g 235) (<= 242 b 252)
                       (>= (- g r) 8))
              (incf count))))))
    (values count iw ih)))

(defparameter *session*
  (let ((session (eikonal.chat:make-chat-session
                  :anchor (uiop:ensure-directory-pathname
                           "/tmp/eikonal-blue-box-probe/proj/"))))
    (dotimes (i 60)
      (eikonal.chat:chat-append-message session :assistant
                                        (format nil "第 ~d 段回答：这是一句正文。" i))
      (dotimes (j 4)
        (eikonal.chat:chat-append-message session :assistant
                                          (format nil "思考 ~d-~d：想一下这件事。" i j)
                                          :kind :reasoning)
        (eikonal.chat:chat-append-message session :assistant
                                          (format nil "工具结果 ~d-~d：跑完了。" i j)
                                          :kind :tool-result)))
    (eikonal.chat:register-chat-session session)
    session))

(defparameter *eikonal* nil)
(defparameter *frame* nil)
(defparameter *done* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "blue box scroll probe")
(check "编辑器窗口起来了"
       (wait-until (lambda () (typep *eikonal* 'eikonal.clim:application-frame)) :seconds 40))
(sleep 3)

(defun find-text-record (needle)
  "含 NEEDLE 的那条文本输出记录（递归找），返回记录本身。"
  (let ((found nil))
    (labels ((walk (record)
               (when (and (not found)
                          (eikonal.clim:text-displayed-output-record-p record)
                          (search needle (eikonal.clim:text-displayed-output-record-string
                                          record)))
                 (setf found record))
               (map nil #'walk (eikonal.clim:output-record-children record))))
      (walk (eikonal.clim:stream-output-history
             (eikonal.editor.base::frame-chat-transcript *frame*))))
    found))

(defun records-with (needle)
  "对话区最近一帧里的文本记录 ((字符串 x1 y1 x2 y2) …)，只留含 NEEDLE 的。"
  (let ((records '()))
    (labels ((walk (record)
               (when (eikonal.clim:text-displayed-output-record-p record)
                 (multiple-value-bind (x1 y1 x2 y2)
                     (eikonal.clim:bounding-rectangle* record)
                   (push (list (eikonal.clim:text-displayed-output-record-string record)
                               x1 y1 x2 y2)
                         records)))
               (map nil #'walk (eikonal.clim:output-record-children record))))
      (walk (eikonal.clim:stream-output-history
             (eikonal.editor.base::frame-chat-transcript *frame*))))
    (remove-if-not (lambda (r) (search needle (first r))) (nreverse records))))

(eikonal.clim:define-command (com-blue-box-probe :name "blue box probe"
                                                 :command-table eikonal.editor.base::global-table) ()
  (handler-case
      (let ((frame eikonal.clim:*application-frame*)
            (session *session*))
        (probe-print "~&@@@ [命令开始]~%")
        (setf *frame* frame)
        (eikonal.editor.base::show-chat-session frame session)
        (sleep 0.5)
        ;; 长会话先整段重放一次，再在末尾追加一条**你自己**的消息。
        (eikonal.editor.base::refresh-chat-transcript frame)
        (sleep 0.5)
        (let* ((stamp (encode-universal-time 0 45 9 1 1 2024))
               (mine "长会话末尾我发的一条"))
          (eikonal.chat:chat-append
           session (eikonal.chat:make-chat-message :user mine :timestamp stamp))
          (let ((message (car (last (eikonal.chat:chat-session-messages session)))))
            ;; 走用户真机那条路：只续画这一条。
            (eikonal.editor.base::append-chat-transcript-message frame message)
            (sleep 0.5)
            (multiple-value-bind (count iw ih) (blue-pixels frame)
              (let* ((pane (eikonal.editor.base::frame-chat-transcript frame))
                     (recs (records-with mine)))
                (probe-print "~&@@@ 增量续画后：浅蓝像素 ~a（镜像 ~a x ~a）~%" count iw ih)
                (dolist (r recs)
                  (probe-print "~&@@@   我那条的文本记录 ~s~%" r))
                (probe-print "~&@@@   窗格 region ~s，visible-region ~s~%"
                             (multiple-value-list
                              (eikonal.clim:bounding-rectangle* pane))
                             (multiple-value-list
                              (eikonal.clim:bounding-rectangle*
                               (climi::sheet-visible-region pane))))
                (check "增量续画：长会话末尾的浅蓝框在**可视区**里数得到（≥50 像素）"
                       (>= count 50)
                       (format nil "浅蓝像素 ~a" count)))))
          ;; 再整段重放一次，同样数。
          (eikonal.editor.base::refresh-chat-transcript frame)
          (sleep 0.5)
          (multiple-value-bind (count iw ih) (blue-pixels frame)
            (probe-print "~&@@@ 整段重放后：浅蓝像素 ~a（镜像 ~a x ~a）~%" count iw ih)
            (let* ((pane (eikonal.editor.base::frame-chat-transcript frame))
                   (history (eikonal.clim:stream-output-history pane))
                   (top (coerce (eikonal.clim:output-record-children history) 'list))
                   (mine-record (find-text-record mine))
                   (boxes (remove-if (lambda (r)
                                       (eikonal.clim:text-displayed-output-record-p r))
                                     top)))
              (probe-print "~&@@@   顶层子记录 ~a 条~%" (length top))
              (probe-print "~&@@@   我那条文本记录在顶层里的下标 ~s；父记录 ~s~%"
                           (position mine-record top)
                           (and mine-record
                                (class-name (class-of
                                             (eikonal.clim:output-record-parent
                                              mine-record)))))
              (probe-print "~&@@@   非文本顶层记录 ~a 条~%" (length boxes))
              (dolist (b (last boxes 8))
                (probe-print "~&@@@     ~s ~s~%"
                             (class-name (class-of b))
                             (multiple-value-list
                              (eikonal.clim:bounding-rectangle* b)))))
            (check "整段重放：长会话末尾的浅蓝框在**可视区**里数得到（≥50 像素）"
                   (>= count 50)
                   (format nil "浅蓝像素 ~a" count)))))
    (error (c)
      (probe-print "~&@@@ [命令出错] ~a~%" c)))
  (setf *done* t))

(eikonal.clim:execute-frame-command *eikonal* '(com-blue-box-probe))
(check "探针跑完" (wait-until (lambda () *done*) :seconds 180))
(sleep 2)
(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
