;;; smex core 审计 2：真实 M-x、provider 接管/摘除、卸载后核心回落、两 frame 独立（SM1）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-smex-provider.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))

(defparameter *state-directory*
  (uiop:ensure-directory-pathname
   (format nil "/tmp/eikonal-smex-provider-~a/" (random 1000000))))
(ensure-directories-exist *state-directory*)
;; 必须在加载 smex 之前设：*SMEX-SAVE-FILE* 在加载时按它算出来。
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state-directory*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  ;; 测试用 editor.api 门面读 provider/历史/命令名。
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

(defun provider-active-p ()
  (eq (eikonal.editor.api:extended-command-provider)
      #'eikonal.smex:smex-extended-command-provider))

;;; ---------------------------------------------------------------------------
;;; 1. 加载后 provider 接管
;;; ---------------------------------------------------------------------------

(check "smex 加载后注册了 M-x provider" (provider-active-p))
(check "刚加载时没有浮层"
       (loop for frame being the hash-keys of eikonal.smex:*smex-overlays*
             never (eikonal.smex:smex-overlay-for-frame frame)))

;;; ---------------------------------------------------------------------------
;;; 2. 真实 M-x：undo、C-g、fuzzy+TAB
;;; ---------------------------------------------------------------------------

(defparameter *frame* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.editor.api:make-editor-frame))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "smex-provider-audit")

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 200)) until (funcall predicate) do (sleep 0.005))
  (funcall predicate))

(wait-until (lambda () (typep *frame* 'eikonal.clim:application-frame))
            :seconds 30)
(sleep 2)

(defun push-key (char &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(defun push-meta (char)
  (push-key char (eikonal.clim:make-modifier-state :meta)))

(defun push-control (char)
  (push-key char (eikonal.clim:make-modifier-state :control)))

(defun push-string (string)
  (loop for char across string
        do (push-key char) (sleep 0.06)))

(defun press-return ()
  (push-key #\Return)
  (sleep 0.3))

(defun press-tab ()
  (push-key #\Tab)
  (sleep 0.2))

(defun press-escape ()
  (push-key #\Escape)
  (sleep 0.2))

(defun push-pointer-motion (x y)
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:pointer-motion-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :pointer (eikonal.clim:port-pointer (eikonal.clim:find-port))
                  :modifier-state 0 :x x :y y))
  (sleep 0.4))

(defun push-pointer-click (x y)
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:pointer-button-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :pointer (eikonal.clim:port-pointer (eikonal.clim:find-port))
                  :button eikonal.clim:+pointer-left-button+
                  :modifier-state 0 :x x :y y))
  (sleep 0.3))

(defun overlay-row-window-y (overlay row)
  "OVERLAY 里第 ROW 行（0 起，表头不算）中心点的窗口 y。"
  (let* ((row-height (eikonal.smex::smex-overlay-row-height overlay))
         (gap eikonal.smex::+smex-overlay-row-gap+)
         (local-y (+ row-height (* row (+ row-height gap))
                     (floor row-height 2))))
    (+ (nth-value 1 (eikonal.clim:transform-position
                     (eikonal.clim:sheet-native-transformation overlay)
                     0 0))
       local-y)))

(defun start-mx ()
  (push-meta #\x)
  (sleep 0.3))

(eikonal.smex:smex-reset)
(start-mx)
(push-string "undo")
(let ((overlay (eikonal.smex:smex-overlay-for-frame *frame*)))
  (check "M-x 期间这一 frame 有加高浮层" (not (null overlay)))
  (check "浮层候选里真的有 undo"
         (and overlay
              (some (lambda (candidate)
                      (string= "undo"
                               (eikonal.smex:smex-candidate-name candidate)))
                    (eikonal.smex:smex-overlay-candidates overlay))))
  (check "浮层挂在迷你缓冲的父 sheet 上"
         (eq (eikonal.clim:sheet-parent overlay)
             (eikonal.smex:smex-overlay-parent *frame*))))
(press-return)
(check "执行后收起浮层"
       (null (eikonal.smex:smex-overlay-for-frame *frame*)))
(check "M-x 执行 Undo 并记入 smex 历史"
       (equal '("undo") eikonal.smex:*smex-history*))

;; C-g 取消：历史不变。
(eikonal.smex:smex-reset)
(start-mx)
(push-string "undo")
(push-control #\g)
(sleep 0.3)
(check "C-g 取消 M-x 不记历史"
       (null eikonal.smex:*smex-history*))
(check "C-g 也收起浮层"
       (null (eikonal.smex:smex-overlay-for-frame *frame*)))

;; fuzzy + TAB：svb -> save-buffer；RET 选中，Escape 取消参数读取。
(eikonal.smex:smex-reset)
(start-mx)
(push-string "svb")
(press-tab)
(press-return)
(press-escape)
(check "fuzzy + TAB 选中 Save buffer"
       (equal '("save-buffer") eikonal.smex:*smex-history*))

;;; ---------------------------------------------------------------------------
;;; 2b. 鼠标：M-x 选择器不响应指针（不 hover、不点击）
;;; ---------------------------------------------------------------------------
;;;
;;; 2026-12-08 用户要求「直接改成对鼠标无响应」：指针事件的坐标系随来源不同
;;; （浮层/迷你缓冲/状态栏），行号与蓝色条难以一致；现在所有 pointer-event 都被
;;; 吞掉。这里注入两处移动，选中必须不动。

(eikonal.smex:smex-reset)
(start-mx)
(let* ((overlay (eikonal.smex:smex-overlay-for-frame *frame*))
       (ox (nth-value 0 (eikonal.clim:transform-position
                         (eikonal.clim:sheet-native-transformation overlay)
                         0 0))))
  (push-pointer-motion (+ ox 100) (overlay-row-window-y overlay 2))
  (check "M-x 不响应鼠标移动（第 3 行不抢选中）"
         (= 0 (eikonal.smex:smex-overlay-selected overlay))
         (list :selected (eikonal.smex:smex-overlay-selected overlay)))
  (push-pointer-motion (+ ox 100) (overlay-row-window-y overlay 5))
  (check "M-x 移过更多行也不改选中"
         (= 0 (eikonal.smex:smex-overlay-selected overlay))
         (list :selected (eikonal.smex:smex-overlay-selected overlay)))
  ;; 点击只聚焦：焦点交回迷你缓冲（M-x 的读键循环），选中不动、键盘继续可用。
  (push-pointer-click (+ ox 100) (overlay-row-window-y overlay 3))
  (check "点击 M-x 浮层把键盘焦点交回迷你缓冲"
         (eq (eikonal.clim:port-keyboard-input-focus (eikonal.clim:find-port))
             (eikonal.clim:frame-standard-input *frame*)))
  (check "点击浮层不改选中"
         (= 0 (eikonal.smex:smex-overlay-selected overlay))
         (list :selected (eikonal.smex:smex-overlay-selected overlay)))
  (push-string "un")
  (check "点击浮层后键盘仍能输入查询"
         (string= "un"
                  (eikonal.smex:smex-session-query
                   (eikonal.smex:smex-session-for-frame *frame*)))))
(press-escape)

;;; ---------------------------------------------------------------------------
;;; 3. 两 frame 独立：另一 frame 的会话不被抢
;;; ---------------------------------------------------------------------------

(defparameter *other-frame* (eikonal.editor.api:make-editor-frame))
(defparameter *other-session*
  (eikonal.smex:smex-session-for-frame *other-frame* :create t))
(eikonal.smex:smex-session-reset *other-session* 'other-table "M-x ")
(setf (eikonal.smex:smex-session-query *other-session*) "second"
      (eikonal.smex:smex-session-selected *other-session*) 4
      (eikonal.smex:smex-session-scroll *other-session*) 2)

(eikonal.smex:smex-reset)
(start-mx)
(push-string "undo")
(check "主 frame 开 M-x 时另一 frame 仍没有浮层"
       (null (eikonal.smex:smex-overlay-for-frame *other-frame*)))
(check "主 frame 的 M-x 没改另一 frame 的查询"
       (string= "second" (eikonal.smex:smex-session-query *other-session*)))
(check "主 frame 的 M-x 没改另一 frame 的选中"
       (= 4 (eikonal.smex:smex-session-selected *other-session*)))
(press-return)
(check "主 frame 收起浮层后另一 frame 的滚动仍在"
       (= 2 (eikonal.smex:smex-session-scroll *other-session*)))

;;; ---------------------------------------------------------------------------
;;; 4. 摘除 provider：核心回落仍可用
;;; ---------------------------------------------------------------------------

(eikonal.smex:uninstall-smex-provider)
(check "卸载 smex provider 后 provider 为空"
       (null (eikonal.editor.api:extended-command-provider)))
(check "卸载时清空每个 frame 的会话表"
       (zerop (hash-table-count eikonal.smex:*smex-sessions*)))
(start-mx)
(push-string "undo")
(press-return)
(check "没有 provider 时 M-x 回落执行 undo"
       ;; EXTENDED-COMMAND-HISTORY 返回副本且只读（C 类列表不暴露）；
       ;; 执行 undo 会把它顶到最前面，所以断言 first 而不是先清空。
       (and (eikonal.editor.api:extended-command-history)
            (string= "undo" (first (eikonal.editor.api:extended-command-history)))))
(check "没有 provider 时 M-x 不建 smex 浮层"
       (null (eikonal.smex:smex-overlay-for-frame *frame*)))

(eikonal.smex:install-smex-provider)
(check "重新 install 后 provider 接管" (provider-active-p))

;;; ---------------------------------------------------------------------------
;;; 5. core 归属：不再走包生命周期
;;; ---------------------------------------------------------------------------

(check "eikonal.smex 是随 editor 加载的 core 系统"
       (asdf:component-loaded-p (asdf:find-system "eikonal.smex")))
(check "smex 不再登记为运行时包"
       (null (eikonal.package:find-runtime-package "smex")))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ 检查 ~d 项，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(ignore-errors (uiop:delete-directory-tree *state-directory* :validate t))
(uiop:quit (if (zerop *failures*) 0 1))
