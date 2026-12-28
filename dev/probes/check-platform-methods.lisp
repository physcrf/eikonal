;;; check-platform-methods.lisp --- PD1: class-compatible method discovery.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-platform-methods.lisp
;;;
;;; Manual probe, not a gate.  It uses temporary classes/generics only and never
;;; touches the editor state directory.
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.api" :silent t)
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defclass pd1-a () ())
(defclass pd1-a2 (pd1-a) ())
(defclass pd1-b () ())

(defgeneric pd1-g (x)
  (:documentation "PD1 single-argument probe generic."))
(defmethod pd1-g ((x pd1-a)) :a)
(defmethod pd1-g ((x t)) :t)

(defgeneric pd1-m (x y)
  (:documentation "PD1 two-argument probe generic."))
(defmethod pd1-m ((x pd1-a) (y pd1-b)) :ab)
(defmethod pd1-m ((x pd1-a2) (y t)) :a2t)
(defmethod pd1-m ((x t) (y t)) :tt)
(defmethod pd1-m ((x (eql :x)) (y t)) :eql)

(defun rows-by-kind (result kind)
  (remove-if-not (lambda (row)
                   (eq kind (getf row :class-compatible)))
                 (getf result :methods)))

;; Single argument, class shorthand.
(let* ((result (eikonal.editor.platform:platform-lisp-methods
                "PD1-G" :class "PD1-A"))
       (rows (getf result :methods)))
  (check "单参数 class 查询语义是 class-compatible"
         (equal "class-compatible" (getf result :semantics)))
  (check "单参数 class 查询给出 lambda list"
         (search "X" (or (getf result :lambda-list) "")))
  (check "单参数 class 查询给出文档"
         (search "single-argument" (or (getf result :documentation) "")))
  (check "单参数 class 查询给出方法组合"
         (equal "standard" (getf result :method-combination)))
  (check "PD1-A 方法 class-compatible 为 :yes"
         (= 1 (length (remove-if-not
                       (lambda (row)
                         (equal '("pd1-a") (getf row :specializers)))
                       (rows-by-kind result :yes)))))
  (check "T 方法 class-compatible 为 :yes"
         (= 1 (length (remove-if-not
                       (lambda (row)
                         (equal '("t") (getf row :specializers)))
                       (rows-by-kind result :yes)))))
  (check "方法行不再声称 exact applicable"
         (every (lambda (row) (not (getf row :applicable))) rows))
  (check "方法行带 class-compatible 和原因"
         (every (lambda (row)
                  (and (member (getf row :class-compatible) '(:yes :no :unknown))
                       (stringp (getf row :compatibility-reason))))
                rows))
  (check "临时方法行带源码位置"
         (some (lambda (row) (getf (getf row :source) :path)) rows)))

(let ((result (eikonal.editor.platform:platform-lisp-methods
               "PD1-G" :class "PD1-B")))
  (check "非子类方法 class-compatible 为 :no"
         (= 1 (length (rows-by-kind result :no))))
  (check "T 方法对非子类仍为 :yes"
         (= 1 (length (rows-by-kind result :yes)))))

;; Two required arguments, in required order.
(let* ((result (eikonal.editor.platform:platform-lisp-methods
                "PD1-M" :specializers '("PD1-A2" "PD1-B")))
       (rows (getf result :methods)))
  (check "多参数查询按 required 顺序给结果"
         (and (= 4 (length rows))
              (= 3 (length (rows-by-kind result :yes)))
              (= 1 (length (rows-by-kind result :unknown)))))
  (check "eql 特化器返回 :unknown 和原因"
         (some (lambda (row)
                 (and (eq :unknown (getf row :class-compatible))
                      (search "eql" (getf row :compatibility-reason))))
               rows))
  (check "多参数查询回报参数顺序"
         (equal '("pd1-a2" "pd1-b") (getf result :specializers))))

(let* ((result (eikonal.editor.platform:platform-lisp-methods
                "PD1-M" :specializers '("PD1-B" "PD1-B"))))
  (check "多参数任一 required 不匹配即为 :no"
         (= 2 (length (rows-by-kind result :no))))
  (check "多参数 :unknown 不冒充 :yes"
         (= 1 (length (rows-by-kind result :yes)))))

(let ((result (eikonal.editor.platform:platform-lisp-methods
               "PD1-M" :specializers '("PD1-A"))))
  (check "类名数量不符返回结构化错误"
         (and (getf result :error)
              (search "required" (getf result :error)))))

(let ((result (eikonal.editor.platform:platform-lisp-methods
               "PD1-M" :class "PD1-A" :specializers '("PD1-A" "PD1-B"))))
  (check "class 与 specializers 同时给出报错"
         (and (getf result :error)
              (search "只能给一个" (getf result :error)))))

(let ((result (eikonal.editor.platform:platform-lisp-methods
               "PD1-M" :specializers '("NO-SUCH-PD1-CLASS" "PD1-B"))))
  (check "未知类名返回结构化错误"
         (and (getf result :error)
              (search "类" (getf result :error)))))

(let ((result (eikonal.editor.platform:platform-lisp-methods
               "CAR" :class "PD1-A")))
  (check "非泛型返回结构化错误"
         (equal "not a generic function" (getf result :error))))

(let ((result (eikonal.editor.platform:platform-lisp-methods "PD1-G")))
  (check "不查询时列全部方法"
         (and (equal "all-methods" (getf result :semantics))
              (= 2 (getf result :count))
              (every (lambda (row)
                       (null (getf row :class-compatible)))
                     (getf result :methods)))))

;; Protocol catalog in the extension-points report.
(let* ((points (eikonal.selfmod:selfmod-extension-points))
       (protocols (getf points :protocols))
       (snapshot (eikonal.selfmod:selfmod-self-snapshot))
       (available (remove-if-not (lambda (entry)
                                   (eq :available (getf entry :status)))
                                 protocols))
       (unavailable (remove-if-not (lambda (entry)
                                     (eq :unavailable (getf entry :status)))
                                   protocols)))
  (check "extension-points 有非空协议目录"
         (and protocols (plusp (length protocols))))
  (check "协议条目有 name/owner/purpose"
         (every (lambda (entry)
                  (and (stringp (getf entry :name))
                       (stringp (getf entry :owner))
                       (stringp (getf entry :purpose))))
                protocols))
  (check "当前镜像的 core 协议可解析"
         (and (plusp (length available))
              (every (lambda (entry)
                       (not (null (getf entry :exported))))
                     available)))
  (check "不可用协议带原因而不是崩溃"
         (every (lambda (entry) (stringp (getf entry :reason))) unavailable))
  (check "协议目录只列 Generic Function"
         (every (lambda (entry)
                  (let* ((package (find-package (getf entry :package)))
                         (symbol (and package
                                      (find-symbol (getf entry :symbol)
                                                   package))))
                    (and symbol (typep (symbol-function symbol)
                                       'generic-function))))
                protocols))
  (check "self 快照显示协议数量"
         (= (length protocols)
            (getf (getf snapshot :extension-points) :protocols))))

(check "lisp-inspect 联合参数有 class/specializers"
       (let ((names '()))
         (loop for (name value) on eikonal.chat.harness::+lisp-inspect-parameter-spec+
               by #'cddr
               do (push name names))
         (and (member "class" names :test #'string=)
              (member "specializers" names :test #'string=))))

(let ((text (eikonal.chat.harness::%extension-points-text)))
  (check "extension-points 文本包含协议目录"
         (and (search "protocols" text)
              (search "EIKONAL.DOCUMENT:DOCUMENT-OBJECT-KIND" text))))

(format t "~&@@@ PD1 ~d/~d 通过~%" (- *checks* *failures*) *checks*)
(uiop:quit (if (zerop *failures*) 0 1))
