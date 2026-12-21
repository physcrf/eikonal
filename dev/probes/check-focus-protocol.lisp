;;; check-focus-protocol.lisp --- FM1.1 协议探针。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-protocol.lisp
;;;
;;; 纯层：不加载 CLIM、不开窗。检查包/加载顺序/导出面，跑 eikonal.focus/tests，
;;; 并断言热路径计数不把 transition/plan 算进每键移动。这是探针，不是门禁。

(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.focus/tests" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

;;; ---------------------------------------------------------------------------
;;; 1. 系统/包/加载顺序
;;; ---------------------------------------------------------------------------

(let* ((system (asdf:find-system "eikonal.focus" nil))
       (source (and system (asdf:system-source-directory system))))
  (check "eikonal.focus 系统存在" (not (null system)))
  (check "源码在 eikonal checkout 的 code/focus/"
         (and source
              (search "/eikonal/code/focus/" (namestring source))
              t))
  (check "包 EIKONAL.FOCUS 存在"
         (not (null (find-package "EIKONAL.FOCUS"))))
  (let* ((components (and system (asdf:component-children system)))
         (names (mapcar #'asdf:component-name components)))
    (check "组件顺序 protocol -> types -> transaction -> manager -> manager-path -> projection -> picker"
           (equal '("packages" "protocol" "types" "transaction" "manager"
                    "manager-path" "projection" "picker")
                  names)
           (format nil "~s" names))))

;;; ---------------------------------------------------------------------------
;;; 2. 导出面
;;; ---------------------------------------------------------------------------

(let* ((package (find-package "EIKONAL.FOCUS"))
       (exports (let (list)
                  (do-external-symbols (symbol package)
                    (push (symbol-name symbol) list))
                  (sort list #'string<)))
       (baseline-file (merge-pathnames "../focus-exports.txt"
                                       (uiop:pathname-directory-pathname
                                        *load-truename*)))
       (update (uiop:getenv "FOCUS_EXPORTS_UPDATE")))
  (check "导出面不含内部 % 前缀符号"
         (notany (lambda (name) (char= #\% (char name 0))) exports))
  (when update
    (with-open-file (stream baseline-file :direction :output
                                         :if-exists :supersede
                                         :external-format :utf-8)
      (format stream "~{~a~%~}" exports))
    (format t "~&@@@ 已写导出面基线：~a（~d 个）~%" baseline-file (length exports)))
  (let ((baseline (uiop:read-file-lines baseline-file)))
    (check "导出面与 dev/focus-exports.txt 基线一致（只降不升）"
           (equal exports baseline)
           (format nil "~d 个；新增 ~s 减少 ~s"
                   (length exports)
                   (set-difference exports baseline :test #'string=)
                   (set-difference baseline exports :test #'string=))))
  (dolist (name '("LOCATION" "CURSOR" "BINDING" "FOCUS-PLAN" "FOCUS-TRANSITION"
                  "WITH-FOCUS-TRANSITION" "ACTIVATE-BINDING" "DAMAGE-BETWEEN"
                  "VIEW-LOCATION-GEOMETRY" "NAVIGABLE-NEXT" "CURSOR-MOVE"
                  "CURSOR-MOVED" "STALE-GENERATION" "INVALID-FOCUS-STATE"))
    (check (format nil "导出 ~a" name)
           (not (null (find-symbol name package))))))

;;; ---------------------------------------------------------------------------
;;; 3. 套件
;;; ---------------------------------------------------------------------------

(let ((ok (eikonal.focus.tests:run-focus-tests)))
  (check "eikonal.focus/tests 全绿" ok))

;;; ---------------------------------------------------------------------------
;;; 4. 热路径计数：每键移动不构造 transition/plan
;;; ---------------------------------------------------------------------------

(defclass probe-list ()
  ((length :initarg :length :reader probe-list-length)))

(defmethod eikonal.focus:navigable-next ((navigable probe-list) position
                                         (unit (eql :item)))
  (when (< position (1- (probe-list-length navigable)))
    (1+ position)))

(defmethod eikonal.focus:navigable-prev ((navigable probe-list) position
                                         (unit (eql :item)))
  (when (plusp position)
    (1- position)))

(defmethod eikonal.focus:navigable-revision ((navigable probe-list))
  (declare (ignore navigable))
  0)

(defmethod eikonal.focus:position= ((navigable probe-list) first second)
  (declare (ignore navigable))
  (= first second))

(defclass probe-list-view (eikonal.focus:view)
  ((navigable :initarg :navigable :reader probe-list-view-navigable)))

(defmethod eikonal.focus:view-location-geometry ((view probe-list-view) location)
  (let* ((index (eikonal.focus:location-position location))
         (height 20))
    (list (eikonal.focus:make-geometry-rect
           :rect (eikonal.focus:make-rect 0 (* index height) 200 height)
           :space :content
           :clip (eikonal.focus:make-rect 0 0 200 600)
           :role :caret))))

(let* ((navigable (make-instance 'probe-list :length 1000))
       (view (make-instance 'probe-list-view :navigable navigable))
       (cursor (make-instance 'eikonal.focus:list-cursor
                              :location (eikonal.focus:make-location
                                         :navigable navigable :position 0
                                         :revision 0)))
       (transitions eikonal.focus::*focus-transition-count*)
       (plans eikonal.focus::*focus-plan-count*))
  (dotimes (index 1000)
    (declare (ignore index))
    (let* ((old (eikonal.focus:cursor-location cursor))
           (new (eikonal.focus:cursor-moved
                 cursor
                 (eikonal.focus:make-move-operation
                  :unit :item :direction :next))))
      (eikonal.focus:cursor-move
       cursor
       (eikonal.focus:make-move-operation :unit :item :direction :next))
      (eikonal.focus:make-cursor-delta-between view old new)))
  (check "1000 次每键移动不构造 focus-transition"
         (= transitions eikonal.focus::*focus-transition-count*)
         (format nil "~d -> ~d" transitions
                 eikonal.focus::*focus-transition-count*))
  (check "1000 次每键移动不构造 focus-plan"
         (= plans eikonal.focus::*focus-plan-count*)
         (format nil "~d -> ~d" plans
                 eikonal.focus::*focus-plan-count*)))

;;; ---------------------------------------------------------------------------
;;; 5. 汇总
;;; ---------------------------------------------------------------------------

(format t "~&@@@ 焦点探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-PROTOCOL-OK~%")
           (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-PROTOCOL-FAILED~%")
           (uiop:quit 1)))
