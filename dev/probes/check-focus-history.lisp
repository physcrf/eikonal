;;; check-focus-history.lisp --- FM2 窗口/pane history 探针（S0）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-history.lisp
;;;
;;; 纯层。检查：history 有界、连续 activate 去重、back/forward 只走 history、
;;; 回到过去后新 activate 截断 forward、modal 不进 history、modal 打开时
;;; back/forward 不抢 Esc、恢复的是各 pane 自己的位置。

(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.focus" :silent t))

(defpackage #:focus-history-probe
  (:use #:common-lisp)
  (:shadowing-import-from #:eikonal.focus #:space))
(in-package #:focus-history-probe)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

(defclass probe-nav ()
  ((length :initarg :length :accessor probe-nav-length)
   (revision :initform 0 :accessor probe-nav-revision)))

(defun make-probe-nav (length)
  (make-instance 'probe-nav :length length))

(defmethod eikonal.focus:navigable-next ((n probe-nav) position (unit (eql :item)))
  (when (< position (1- (probe-nav-length n))) (1+ position)))
(defmethod eikonal.focus:navigable-prev ((n probe-nav) position (unit (eql :item)))
  (when (plusp position) (1- position)))
(defmethod eikonal.focus:navigable-revision ((n probe-nav)) (probe-nav-revision n))
(defmethod eikonal.focus:navigable-clamp-position ((n probe-nav) position)
  (if (zerop (probe-nav-length n))
      0
      (max 0 (min position (1- (probe-nav-length n))))))

(defun make-fixture (&key (history-limit 8))
  (let* ((navigables (loop for index below 4
                           collect (make-probe-nav (+ 5 index))))
         (cursors (loop for navigable in navigables
                        collect (make-instance 'eikonal.focus:text-cursor
                                               :location
                                               (eikonal.focus:make-location
                                                :navigable navigable
                                                :position 0 :revision 0))))
         (table (make-hash-table :test #'eq))
         (manager (eikonal.focus:make-focus-manager
                   :history-limit history-limit
                   :cursor-resolver (lambda (id) (gethash id table)))))
    (loop for cursor in cursors
          do (setf (gethash (eikonal.focus:cursor-id cursor) table) cursor))
    (eikonal.focus:focus-register-context
     manager (eikonal.focus:make-focus-context :id :root :kind :frame))
    (loop for index below 4
          for id = (intern (format nil "P~d" index) :keyword)
          for cursor in cursors
          for navigable in navigables
          do (eikonal.focus:focus-register-context
              manager
              (eikonal.focus:make-focus-context
               :id id :kind :pane :parent-id :root
               :cursor-id (eikonal.focus:cursor-id cursor)
               :location (eikonal.focus:cursor-location cursor))))
    (values manager cursors navigables)))

(defun jump (manager navigable position)
  (eikonal.focus:focus-jump
   manager (eikonal.focus:make-location :navigable navigable
                                        :position position :revision 0)))

;;; 1. 基本 back/forward ------------------------------------------------------

(multiple-value-bind (manager cursors navigables)
    (make-fixture)
  (eikonal.focus:focus-activate manager :p0)
  (jump manager (nth 0 navigables) 3)
  (eikonal.focus:focus-activate manager :p1)
  (jump manager (nth 1 navigables) 2)
  (eikonal.focus:focus-activate manager :p2)
  (jump manager (nth 2 navigables) 1)
  (check "A -> B -> C 后 history 是三项"
         (equal '(:p0 :p1 :p2) (eikonal.focus:focus-manager-history manager)))
  (eikonal.focus:focus-back manager)
  (check "back 回到 B" (eq :p1 (eikonal.focus:focus-manager-active-id manager)))
  (check "B 的位置仍是 2"
         (= 2 (eikonal.focus:location-position
               (eikonal.focus:cursor-location (nth 1 cursors)))))
  (eikonal.focus:focus-back manager)
  (check "再 back 回到 A" (eq :p0 (eikonal.focus:focus-manager-active-id manager)))
  (check "A 的位置仍是 3"
         (= 3 (eikonal.focus:location-position
               (eikonal.focus:cursor-location (nth 0 cursors)))))
  (check "back 到头返回 NIL" (null (eikonal.focus:focus-back manager)))
  (eikonal.focus:focus-forward manager)
  (eikonal.focus:focus-forward manager)
  (check "forward 两次回到 C"
         (eq :p2 (eikonal.focus:focus-manager-active-id manager)))
  (check "forward 到头返回 NIL" (null (eikonal.focus:focus-forward manager)))
  ;; back -> 新 activate：forward 项被截断。
  (eikonal.focus:focus-back manager)          ; B
  (eikonal.focus:focus-activate manager :p3)
  (check "回到过去后再 activate 截断 forward"
         (equal '(:p0 :p1 :p3) (eikonal.focus:focus-manager-history manager))
         (format nil "~s" (eikonal.focus:focus-manager-history manager)))
  (check "截断后 forward 到头 NIL"
         (null (eikonal.focus:focus-forward manager))))

;;; 2. 连续 activate 去重 + 有界 ---------------------------------------------

(multiple-value-bind (manager)
    (make-fixture :history-limit 3)
  (loop repeat 3 do (eikonal.focus:focus-activate manager :p0))
  (check "连续同 id 只记一次"
         (equal '(:p0) (eikonal.focus:focus-manager-history manager)))
  (dolist (id '(:p1 :p2 :p3 :p1 :p2 :p3))
    (eikonal.focus:focus-activate manager id))
  (check "history 不超过 limit"
         (<= (length (eikonal.focus:focus-manager-history manager)) 3)
         (format nil "~s" (eikonal.focus:focus-manager-history manager))))

;;; 3. modal 不进 history；modal 打开时 back/forward 不抢 Esc ------------------

(multiple-value-bind (manager)
    (make-fixture)
  (eikonal.focus:focus-activate manager :p0)
  (eikonal.focus:focus-activate manager :p1)
  (eikonal.focus:focus-activate manager :p0)
  (let ((history (eikonal.focus:focus-manager-history manager))
        (modal (eikonal.focus:make-focus-context
                :id :question :kind :modal :owner :question)))
    (eikonal.focus:focus-enter manager modal)
    (check "enter modal 不改 history"
           (equal history (eikonal.focus:focus-manager-history manager)))
    (check "modal 打开时 back 是 NIL"
           (null (eikonal.focus:focus-back manager)))
    (check "modal 打开时 forward 是 NIL"
           (null (eikonal.focus:focus-forward manager)))
    (check "back/forward 之后 active 仍是 modal"
           (eq :question (eikonal.focus:focus-manager-active-id manager)))
    (eikonal.focus:focus-leave manager)
    (check "Esc 只弹 modal，active 回到原 pane"
           (eq :p0 (eikonal.focus:focus-manager-active-id manager))))
  (check "modal 关闭后 history 不变"
         (equal '(:p0 :p1 :p0) (eikonal.focus:focus-manager-history manager))))

;;; 4. generation 只在真正切换时增长 ------------------------------------------

(multiple-value-bind (manager)
    (make-fixture)
  (eikonal.focus:focus-activate manager :p0)
  (let ((generation (eikonal.focus:focus-manager-generation manager)))
    (eikonal.focus:focus-activate manager :p0)
    (check "重复 activate 不涨 generation"
           (= generation (eikonal.focus:focus-manager-generation manager)))
    (eikonal.focus:focus-activate manager :p1)
    (check "真正切换涨 generation"
           (> (eikonal.focus:focus-manager-generation manager) generation))))

;;; 5. 汇总 -------------------------------------------------------------------

(format t "~&@@@ 焦点 history 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-HISTORY-OK~%")
           (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-HISTORY-FAILED~%")
           (uiop:quit 1)))
