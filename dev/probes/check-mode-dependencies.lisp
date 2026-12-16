;;; check-mode-dependencies.lisp --- NY1.5: 模式依赖、级联与共用原因。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-mode-dependencies.lisp
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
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

(defun active-p (buffer mode)
  (eikonal.mode:minor-mode-active-p buffer mode))

(eikonal.mode:define-minor-mode probe-base
    (:description "Probe base") nil)
(eikonal.mode:define-minor-mode probe-child
    (:description "Probe child" :depends-on (probe-base)) nil)
(eikonal.mode:define-minor-mode probe-child2
    (:description "Probe child 2" :depends-on (probe-base)) nil)
(eikonal.mode:define-global-minor-mode probe-global-base
    (:description "Probe global base") nil)
(eikonal.mode:define-global-minor-mode probe-global-child
    (:description "Probe global child" :depends-on (probe-global-base)) nil)
(eikonal.mode:define-minor-mode probe-cycle-a (:description "Cycle A") nil)
(eikonal.mode:define-minor-mode probe-cycle-b (:description "Cycle B") nil)

(let ((buffer (eikonal.base:make-text-buffer-from-string "")))
  ;; 依赖先打开，关闭时自动清理。
  (eikonal.mode:enable-minor-mode buffer probe-child)
  (check "开启 child 同时开启 base"
         (and (active-p buffer probe-child)
              (active-p buffer probe-base)))
  (check "mode-dependencies 可读"
         (equal (list probe-base)
                (eikonal.mode:mode-dependencies probe-child)))
  (eikonal.mode:disable-minor-mode buffer probe-child)
  (check "关闭 child 后 base 也关闭"
         (and (not (active-p buffer probe-child))
              (not (active-p buffer probe-base))))

  ;; 共用依赖：只移除其中一个依赖者，base 仍在。
  (eikonal.mode:enable-minor-mode buffer probe-child)
  (eikonal.mode:enable-minor-mode buffer probe-child2)
  (eikonal.mode:disable-minor-mode buffer probe-child)
  (check "共用依赖不被误关"
         (and (not (active-p buffer probe-child))
              (active-p buffer probe-child2)
              (active-p buffer probe-base)))
  (eikonal.mode:disable-minor-mode buffer probe-child2)
  (check "最后一个依赖者关闭后 base 关闭"
         (not (active-p buffer probe-base)))

  ;; 手动打开的 base 不该被依赖者的关闭带走。
  (eikonal.mode:enable-minor-mode buffer probe-base)
  (eikonal.mode:enable-minor-mode buffer probe-child)
  (eikonal.mode:disable-minor-mode buffer probe-child)
  (check "手动开启的依赖保留"
         (active-p buffer probe-base))
  ;; 直接关闭依赖时，反向关掉依赖它的模式。
  (eikonal.mode:enable-minor-mode buffer probe-child)
  (eikonal.mode:disable-minor-mode buffer probe-base)
  (check "关闭依赖会级联关闭依赖者"
         (and (not (active-p buffer probe-base))
              (not (active-p buffer probe-child))))

  ;; global-minor 的依赖同作用域。
  (eikonal.mode:enable-minor-mode buffer probe-global-child)
  (check "global child 同时开启 global base"
         (and (member probe-global-child
                      eikonal.mode:*global-minor-modes* :test #'eq)
              (member probe-global-base
                      eikonal.mode:*global-minor-modes* :test #'eq)))
  (eikonal.mode:disable-minor-mode buffer probe-global-child)
  (check "关闭 global child 后 global base 关闭"
         (and (not (member probe-global-child
                           eikonal.mode:*global-minor-modes* :test #'eq))
              (not (member probe-global-base
                           eikonal.mode:*global-minor-modes* :test #'eq)))))

;; 环检测与作用域检查。
(let ((a (make-instance 'probe-cycle-a :name "probe-cycle-a"))
      (b (make-instance 'probe-cycle-b :name "probe-cycle-b")))
  (reinitialize-instance a :depends-on (list b))
  (reinitialize-instance b :depends-on (list a))
  (check "测试实例的依赖已写入"
         (and (equal (list b) (eikonal.mode:mode-dependencies a))
              (equal (list a) (eikonal.mode:mode-dependencies b))))
  (check "循环依赖被拒绝"
         (handler-case
             (progn
               (eikonal.mode::check-mode-dependencies a)
               nil)
           (error () t)))
  (let ((global (make-instance 'probe-global-base
                               :name "probe-global-base")))
    (reinitialize-instance global :depends-on (list probe-base))
    (check "跨作用域依赖被拒绝"
           (handler-case
               (progn
                 (eikonal.mode::check-mode-dependencies global)
                 nil)
             (error () t)))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
