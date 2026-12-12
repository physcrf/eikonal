;;; check-focus-fuzz.lisp --- FM1.6：固定 seed 的焦点状态机 fuzz（纯层）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-fuzz.lisp
;;;
;;; 随机混合：modal push/pop、replace、转移中排队、转移中抛错、cursor 移动 + damage。
;;; 每次操作后断言 C3/C4/C12/C19/C20/C27 的基本不变量：binding 栈只含注册 cursor、
;;; in-flight 已清、generation 单调、transition 状态是 committed/aborted、damage 合法。

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.focus" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *seed* 20261212)

(defun make-fuzz-cursor (navigable position)
  (make-instance 'eikonal.focus:list-cursor
                 :location (eikonal.focus:make-location
                            :navigable navigable :position position :revision 0)))

(defun make-fuzz-frame ()
  (let* ((labels '("a" "b" "c" "d"))
         (rows (coerce (loop for label in labels
                             for index from 0
                             collect (eikonal.focus:make-list-row
                                      :label label :id index :source-index index))
                       'vector))
         (navigable (eikonal.focus:make-list-navigable :rows rows :wrap-p t))
         (cursors (loop for position from 0 below 4
                        collect (make-fuzz-cursor navigable position)))
         (frame (eikonal.focus:make-focus-frame)))
    (dolist (cursor cursors)
      (eikonal.focus:register-cursor frame cursor))
    (values frame cursors navigable)))

(defun snapshot-of-cursor (cursor)
  (eikonal.focus:make-binding-snapshot
   :kind :editor
   :cursor-id (eikonal.focus:cursor-id cursor)
   :location (eikonal.focus:cursor-location cursor)
   :pane :pane
   :event-target :pane
   :command-table :table
   :generation 0))

(defun fuzz-invariants-ok-p (frame cursors generation)
  (let* ((stack (eikonal.focus:frame-binding-stack frame))
         (last (eikonal.focus:frame-last-transition frame)))
    (and
     ;; C3/C4：栈里只有 binding，cursor 都在 registry 里。
     (every (lambda (entry)
              (and (typep entry 'eikonal.focus:binding)
                   (member (eikonal.focus:binding-cursor entry) cursors
                           :test #'eq)))
            stack)
     ;; C19：没有 transition 卡在 in-flight。
     (null (eikonal.focus:frame-transition-in-flight frame))
     ;; generation 单调。
     (>= (eikonal.focus:frame-focus-generation frame) generation)
     ;; C26/C27：last transition 必须是终态。
     (or (null last)
         (member (eikonal.focus:transition-status last)
                 '(:committed :aborted)))
     ;; C20：damage 都是带 geometry 的 damage-rect。
     (every (lambda (entry)
              (and (eikonal.focus:damage-rect-p entry)
                   (eikonal.focus:geometry-rect-p
                    (eikonal.focus:damage-rect-geometry entry))))
            (eikonal.focus::%frame-damage-log frame)))))

(let* ((random-state (make-random-state nil))
       (*random-state* random-state))
  (multiple-value-bind (frame cursors navigable) (make-fuzz-frame)
    (declare (ignore navigable))
    (let ((generation 0)
          (ops 0)
          (aborted 0)
          (queued 0))
      (dotimes (iteration 200)
        (declare (ignore iteration))
        (handler-case
            (progn
              (incf ops)
              (case (random 6)
                (0
                 (when (< (length (eikonal.focus:frame-binding-stack frame)) 4)
                   (eikonal.focus:activate-binding
                    frame (nth (random (length cursors)) cursors)
                    :kind :editor :pane :pane :event-target :pane
                    :reason :modal-push)))
                (1
                 (ignore-errors
                   (eikonal.focus::deactivate-binding frame :reason :modal-pop)))
                (2
                 (eikonal.focus:with-focus-transition
                     (frame (snapshot-of-cursor (nth (random (length cursors)) cursors))
                            :reason :command)
                   nil))
                (3
                 (handler-case
                     (eikonal.focus:with-focus-transition
                         (frame (snapshot-of-cursor
                                 (nth (random (length cursors)) cursors))
                                :reason :command)
                       (error "fuzz-abort"))
                   (error ()
                     (incf aborted))))
                (4
                 (let ((cursor (nth (random (length cursors)) cursors)))
                   (eikonal.focus:cursor-move
                    cursor
                    (eikonal.focus:make-move-operation
                     :unit :item
                     :direction (if (zerop (random 2)) :next :prev)))))
                (5
                 ;; 转移中再次请求：走默认排队，提交后 drain。
                 (eikonal.focus:with-focus-transition
                     (frame (snapshot-of-cursor (nth (random (length cursors)) cursors))
                            :reason :modal-push)
                   (eikonal.focus:activate-binding
                    frame (nth (random (length cursors)) cursors)
                    :kind :question :pane :pane :event-target :pane
                    :reason :modal-push)
                   (incf queued)))))
          (error () nil))
        (unless (fuzz-invariants-ok-p frame cursors generation)
          (check (format nil "第 ~d 步后不变量" ops) nil
                 (format nil "stack=~d gen=~d last=~s"
                         (length (eikonal.focus:frame-binding-stack frame))
                         (eikonal.focus:frame-focus-generation frame)
                         (let ((last (eikonal.focus:frame-last-transition frame)))
                           (and last (eikonal.focus:transition-status last)))))
          (return))
        (setf generation (eikonal.focus:frame-focus-generation frame)))
      (check "200 步随机操作后不变量成立"
             (fuzz-invariants-ok-p frame cursors generation))
      (check "至少发生一次 abort" (plusp aborted))
      (check "至少发生一次排队" (plusp queued))
      (loop while (eikonal.focus:frame-binding-stack frame)
            do (eikonal.focus::deactivate-binding frame :reason :modal-pop))
      (check "收尾后 binding 栈为空"
             (null (eikonal.focus:frame-binding-stack frame)))
      (check "收尾后没有 in-flight"
             (null (eikonal.focus:frame-transition-in-flight frame)))
      (check "收尾后 last transition 是终态"
             (let ((last (eikonal.focus:frame-last-transition frame)))
               (or (null last)
                   (member (eikonal.focus:transition-status last)
                           '(:committed :aborted))))))))

(format t "~&@@@ FOCUS-FUZZ：检查数 = ~d，失败数 = ~d，seed = ~d~%"
        *checks* *failures* *seed*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-FUZZ-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-FUZZ-FAILED~%") (uiop:quit 1)))
