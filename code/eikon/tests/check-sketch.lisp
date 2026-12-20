;;;; SK1.2–SK1.4 的 sketch 对象检查：页面往返、惰性、运行、逐帧、鼠标、键盘焦点。
;;;;
;;;;   sbcl --non-interactive --load tests/check-sketch.lisp
;;;;
;;;; 不需要窗口：绘制走 raster device，键盘/鼠标走对象协议的投递函数；命令表
;;;; 用 CLIM 的 gesture 查询证明 C-x / M-x 仍继承编辑器的前缀。
(cl:in-package #:cl-user)

(defvar cl-user::*sketch-input-log* '()
  "演示的输入日志；demo 文件也用同一个符号。")

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(load (merge-pathnames "test-support.lisp" *tests-directory*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.eikon" :silent t)
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.image")
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(setf *default-pathname-defaults* (merge-pathnames "tests/" *root*))

(defun write-document-text (document)
  (with-output-to-string (out)
    (eikonal.editor.api:write-document-to-stream document out)))

(defun read-document-text (text)
  "按 `.eikon` 模式的读路径：页面 → eikon tree document。"
  (with-input-from-string (in text)
    (eikonal.eikon:eikon-document-from-page
     (eikonal.editor.api:load-document-from-stream in))))

(defun document-sketch (document)
  (first (eikonal.document:document-objects
          document :type 'eikonal.eikon:sketch-object)))

(defun device-pixel-rgb (device x y)
  (logand #xFFFFFF (eikonal.clim:device-pixel device x y)))

;;; ---------------------------------------------------------------------------
;;; 1. 页面往返与惰性
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-empty-text-buffer))
       (object (eikonal.eikon:sketch "sketch-wave-demo.lisp"
                                     :class "WAVE" :width 480 :height 320 :fps 20
                                     :params '(:amplitude 90) :alt "wave demo")))
  (eikonal.editor.api:insert-document buffer (list "demo " object))
  (let* ((text (write-document-text buffer))
         (back (read-document-text text))
         (element (document-sketch back)))
    (check "sketch 对象写进 .eikon 再读回仍是 sketch-object"
           (not (null element)))
    (check "页面里只存来源/类名/盒/参数/alt"
           (and element
                (string= "sketch-wave-demo.lisp"
                         (file-namestring (eikonal.eikon:sketch-object-path element)))
                (string= "WAVE" (eikonal.eikon:sketch-object-class-name element))
                (= 480 (eikonal.eikon:sketch-object-width element))
                (= 320 (eikonal.eikon:sketch-object-height element))
                (= 20 (eikonal.eikon:sketch-object-fps element))
                (equal '(:amplitude 90)
                       (eikonal.eikon:sketch-object-params element))
                (string= "wave demo" (eikonal.eikon:sketch-object-alt element))))
    (check "打开文档不加载代码：对象是惰性的"
           (and element
                (null (eikonal.eikon:sketch-object-instance element))
                (null (eikonal.typesetting.clim:animated-inline-object-p element))))

    ;; 2. 显式运行：实例、setup、可动画。
    (eikonal.eikon:sketch-object-run element :confirm nil)
    (let ((instance (eikonal.eikon:sketch-object-instance element)))
      (check "sketch-object-run 建实例并开始播放"
             (and instance
                  (null (eikonal.eikon:sketch-object-failure element))
                  (eikonal.eikon:sketch-object-running-p element)
                  (eikonal.sketch:sketch-running-p instance)))
      (check "运行后是动画对象，帧长 1/fps"
             (and (eikonal.editor.api:animated-inline-object-p element)
                  (< (abs (- 0.05
                            (eikonal.editor.api:animated-inline-object-next-delay element)))
                     1d-6)))
      (eikonal.editor.api:animated-inline-object-tick element)
      (check "tick 一帧只前进一次"
             (= 1 (eikonal.sketch:sketch-frame instance)))

      ;; 3. 离屏画一帧：背景与小球的颜色。
      (let ((device (eikonal.clim.raster-image:make-raster-device
                     :width 480 :height 320)))
        (let ((medium (eikonal.clim:device-medium device)))
          (unwind-protect
               (progn
                 (eikonal.editor.api:draw-inline-object element medium 0 320 320)
                 (eikonal.clim:device-finish-output device)
                 (check "sketch 画出了自己的背景色"
                        (= #x121218 (device-pixel-rgb device 5 5)))
                 (check "sketch 画出了小球"
                        (= #x50C8FF (device-pixel-rgb device 240 160))))
            ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
            (ignore-errors (eikonal.clim:device-end device)))))

      ;; 4. 暂停：不再推进，仍是动画对象（点击仍可重画一帧）。
      (eikonal.eikon:sketch-object-pause element)
      (check "暂停后 next-delay 是 NIL"
             (null (eikonal.editor.api:animated-inline-object-next-delay element)))
      (eikonal.eikon:sketch-object-resume element)
      (check "恢复后 next-delay 回来"
             (not (null (eikonal.editor.api:animated-inline-object-next-delay element))))
      (eikonal.eikon:sketch-object-stop element)
      (check "停止后回到惰性占位"
             (null (eikonal.eikon:sketch-object-instance element))))))

;;; ---------------------------------------------------------------------------
;;; 2. 鼠标：一次按下只发一个 down，松开才发 click
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-empty-text-buffer))
       (object (eikonal.eikon:sketch "sketch-input-demo.lisp"
                                     :class "INPUT-DEMO"
                                     :width 100 :height 60))
       (document (progn (eikonal.editor.api:insert-document buffer (list "in " object))
                        buffer)))
  (declare (ignore document))
  (setf cl-user::*sketch-input-log* '())
  (eikonal.eikon:sketch-object-run object :confirm nil)
  (check "声明了鼠标 handler 的运行中对象收鼠标"
         (eikonal.editor.api:inline-object-mouse-p object))
  (eikonal.editor.api:inline-object-mouse-down object nil 15 20 :left)
  (eikonal.editor.api:inline-object-mouse-move object nil 25 24)
  (check "按下期间 mouse-down-p 为真"
         (eikonal.sketch:mouse-down-p
          (eikonal.eikon:sketch-object-instance object)))
  (eikonal.editor.api:inline-object-mouse-up object nil 25 24 :left)
  (check "松开后 mouse-down-p 为假"
         (null (eikonal.sketch:mouse-down-p
                (eikonal.eikon:sketch-object-instance object))))
  (check "一次按下/松开只发一个 :click"
         (= 1 (count :click cl-user::*sketch-input-log*)))
  (check "移动事件进了 on-mouse-left（:move）"
         (not (null (find-if (lambda (item)
                               (and (consp item)
                                    (eq (first item) :mouse-left)
                                    (eq (second item) :move)))
                             cl-user::*sketch-input-log*))))

  ;; 5. 键盘投递：on-text + 合成 on-key。
  (setf cl-user::*sketch-input-log* '())
  (eikonal.sketch:sketch-handle-text (eikonal.eikon:sketch-object-instance object) #\q)
  (eikonal.sketch:sketch-handle-key (eikonal.eikon:sketch-object-instance object) :return)
  (check "on-text 收到字符"
         (equal (list :text #\q)
                (find-if (lambda (item) (and (consp item) (eq (first item) :text)))
                         cl-user::*sketch-input-log*)))
  (check "on-key 收到按键"
         (not (null (find-if (lambda (item)
                               (and (consp item) (eq (first item) :key)
                                    (eq (second item) :return)))
                             cl-user::*sketch-input-log*)))))

;;; ---------------------------------------------------------------------------
;;; 3. 焦点：状态、provider、C-x/M-x 前缀、Esc
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-empty-text-buffer))
       (object (eikonal.eikon:sketch "sketch-input-demo.lisp"
                                     :class "INPUT-DEMO"
                                     :width 100 :height 60))
       (document (progn (eikonal.editor.api:insert-document
                         buffer (list "in " object))
                        (read-document-text (write-document-text buffer))))
       (element (document-sketch document))
       (session (eikonal.base:make-document-session document))
       (view-state (eikonal.base:session-view-state session))
       (path (eikonal.document:document-object-path document element)))
  (eikonal.eikon:sketch-object-run element :confirm nil)
  (setf (eikonal.base:view-state-caret view-state)
        (eikonal.document:document-position-from-path document path 0))
  (check "光标在对象上时焦点判定为真"
         (eikonal.eikon:sketch-object-caret-on-p element session))
  (eikonal.eikon:sketch-object-focus element nil :session session)
  (check "聚焦后 session provider 给出 sketch-keys-table"
         (eq 'eikonal.eikon::sketch-keys-table
             (eikonal.editor.api:session-plugin-command-table session)))
  (check "聚焦后对象画焦点框"
         (eikonal.eikon:sketch-object-focused-p element))
  (check "聚焦后隐藏编辑器方块光标"
         (eikonal.editor.api:inline-object-caret-p element nil))

  ;; 表里的绑定：用 (gesture . stored-spec) 直接比。C-x/M-x 不绑（前缀仍归编辑器），
  ;; C-a/M-a 归 sketch，Esc 绑退出。
  (flet ((direct (spec)
           (eikonal.clim:find-keystroke-item
            (list spec) 'eikonal.eikon::sketch-keys-table
            :test (lambda (query stored)
                    (or (equal (first query) stored)
                        (equal query stored)))
            :errorp nil)))
    (check "C-a 绑到 com-sketch-key（带 :CONTROL）"
           (equal '(eikonal.eikon::com-sketch-key :a (:control))
                  (eikonal.clim:command-menu-item-value (direct '(#\a :control)))))
    (check "M-a 绑到 com-sketch-key（带 :META）"
           (equal '(eikonal.eikon::com-sketch-key :a (:meta))
                  (eikonal.clim:command-menu-item-value (direct '(#\a :meta)))))
    (check "方向键绑到 com-sketch-key"
           (equal '(eikonal.eikon::com-sketch-key :left nil)
                  (eikonal.clim:command-menu-item-value (direct '(:left)))))
    (check "Esc 绑到 com-sketch-exit"
           (equal '(eikonal.eikon::com-sketch-exit)
                  (eikonal.clim:command-menu-item-value (direct #\Escape))))
    (check "C-x / M-x 没有直接绑在 sketch 表上"
           (and (null (direct '(#\x :control)))
                (null (direct '(#\x :meta)))))
    ;; 表的继承链：没绑的键仍落回编辑器（C-x 前缀在那里）。
    (check "sketch 表继承编辑器的 text-editing-table"
           (find 'text-editing-table
                 (eikonal.clim:command-table-inherit-from
                  (eikonal.clim:find-command-table
                   'eikonal.eikon::sketch-keys-table))
                 :key (lambda (table)
                        ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
                        (ignore-errors (eikonal.clim:command-table-name table)))
                 :test (lambda (name table-name)
                         (and table-name
                              (string= (string name) (string table-name)))))))

  ;; 光标离开对象：provider 不再接管，焦点框清掉。
  (setf (eikonal.base:view-state-caret view-state)
        (eikonal.document:make-document-position 0 0))
  (check "光标离开对象后 provider 落回普通编辑"
         (null (eikonal.editor.api:session-plugin-command-table session)))
  (check "光标离开对象后焦点框清掉"
         (null (eikonal.eikon:sketch-object-focused-p element))))

(report-audit :label "eikon sketch 对象检查")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
