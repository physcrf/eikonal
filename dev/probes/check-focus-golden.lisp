;;; check-focus-golden.lisp --- FM1.6：同一焦点状态的像素 golden / 幂等。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-focus-golden.lisp
;;;
;;; 打开同一个问题框两次，截图应逐像素相同；取消后应回到打开前；移动选中行应不同。
;;; 这是离屏渲染的确定性/幂等检查，不是跨机器 golden 图片库。比较排除底部
;;; 16px 状态条（y>=880，时钟/位置每帧在变），只比正文/浮层区域。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-focus-golden :command-table global-table) ()
  (setf cl-user::*result* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (port (eikonal.clim:port frame)))
        (set-editor-visible frame t :refresh-panes nil)
        (eikonal.clim:layout-frame frame 1120 910)
        (relayout-frame frame)
        (eikonal.clim:redisplay-frame-panes frame :force-p t)
        (eikonal.clim.backend:port-force-output port)
        (sleep 0.2)
        (flet ((snapshot ()
                 (eikonal.clim:redisplay-frame-panes frame :force-p t)
                 (eikonal.clim.backend:port-force-output port)
                 (sleep 0.1)
                 (eikonal.editor.platform::%copy-frame-mirror frame))
               (open-question ()
                 (let* ((request '(:questions #((:question "Golden?"
                                                 :options #((:label "A")
                                                            (:label "B"))))))
                        (pending (eikonal.editor.chat::%make-pending-question request nil))
                        (question (aref (getf request :questions) 0)))
                   (eikonal.editor.chat::%open-question-overlay
                    frame pending question '("A" "B")))))
          (let* ((baseline (snapshot))
                 (state-a (open-question))
                 (shot-a (snapshot)))
            (eikonal.editor.chat::%question-overlay-cancel state-a)
            (let ((shot-closed (snapshot)))
              (let* ((state-b (open-question))
                     (shot-b (snapshot)))
                (eikonal.editor.chat::%question-overlay-move state-b 1)
                (let ((shot-moved (snapshot)))
                  (eikonal.editor.chat::%question-overlay-cancel state-b)
                  (setf cl-user::*result*
                        (list :baseline baseline
                              :shot-a shot-a
                              :shot-closed shot-closed
                              :shot-b shot-b
                              :shot-moved shot-moved
                              :done t))))))))
    (error (condition)
      (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(defun pixels (snapshot)
  (getf snapshot :pixels))

(defun pixel-diff-bbox (a b &key (y-limit (array-dimension (pixels a) 0)))
  (let ((pa (pixels a)) (pb (pixels b))
        (min-x most-positive-fixnum) (min-y most-positive-fixnum)
        (max-x -1) (max-y -1))
    (dotimes (y (min y-limit (array-dimension pa 0)))
      (dotimes (x (array-dimension pa 1))
        (unless (= (aref pa y x) (aref pb y x))
          (setf min-x (min min-x x) min-y (min min-y y)
                max-x (max max-x x) max-y (max max-y y)))))
    (and (>= max-x 0) (list min-x min-y max-x max-y))))

(defun pixel-diff-count (a b &key (y-limit (array-dimension (pixels a) 0)))
  (let ((pa (pixels a))
        (pb (pixels b)))
    (unless (and pa pb (= (array-total-size pa) (array-total-size pb)))
      (return-from pixel-diff-count most-positive-fixnum))
    (let ((count 0))
      (dotimes (y (min y-limit (array-dimension pa 0)))
        (dotimes (x (array-dimension pa 1))
          (unless (= (aref pa y x) (aref pb y x))
            (incf count))))
      count)))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "focus-golden probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-focus-golden))
       (wait-until (lambda () (or *error* (and *result* (getf *result* :done)))))
       (if *error*
           (check "焦点 golden 探针没报错" nil (princ-to-string *error*))
           (let* ((result *result*)
                  (open-diff (pixel-diff-count (getf result :shot-a)
                                               (getf result :shot-b)
                                               :y-limit 880))
                  (close-diff (pixel-diff-count (getf result :baseline)
                                                (getf result :shot-closed)
                                                :y-limit 880))
                  (moved-diff (pixel-diff-count (getf result :shot-b)
                                                (getf result :shot-moved)
                                                :y-limit 880))
                  (open-from-baseline (pixel-diff-count (getf result :baseline)
                                                        (getf result :shot-a)
                                                        :y-limit 880))
                  (open-bbox (pixel-diff-bbox (getf result :shot-a)
                                              (getf result :shot-b)
                                              :y-limit 880))
                  (closed-bbox (pixel-diff-bbox (getf result :baseline)
                                                (getf result :shot-closed)
                                                :y-limit 880)))
             (format t "~&@@@ diff-bbox open=~s closed=~s~%" open-bbox closed-bbox)
             (check "同一问题框两次打开像素一致" (zerop open-diff)
                    (format nil "diff=~d bbox=~s" open-diff open-bbox))
             (check "取消后回到打开前像素" (zerop close-diff)
                    (format nil "diff=~d bbox=~s" close-diff closed-bbox))
             (check "移动选中行会改变像素" (plusp moved-diff)
                    (format nil "diff=~d" moved-diff))
             (check "打开问题框确实改变像素" (plusp open-from-baseline)
                    (format nil "diff=~d" open-from-baseline)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ FOCUS-GOLDEN：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-GOLDEN-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-GOLDEN-FAILED~%") (uiop:quit 1)))
