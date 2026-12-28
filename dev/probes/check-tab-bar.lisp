;;; check-tab-bar.lisp --- TB1 标签条的离屏窗口探针：显隐、命中、鼠标、溢出、焦点。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-tab-bar.lisp
;;;
;;; 手动探针，不进 make test。所有 UI 动作在 frame 线程上跑；鼠标事件用 CLIM 的
;;; pointer-button-press/motion 事件，坐标写在真实的 tab-bar-pane 局部坐标里。
;;; 覆盖：auto/always/never、点标签、悬停后点关闭不激活、点新建、中键关闭、
;;; 溢出时当前标签可见、溢出入口打开清单、临时页/编辑区隐藏时条高为 0。
;;; 页面模型、关闭/视图/自动保存在 dev/probes/check-tabs-frame.lisp。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "DEEPSEEK_API_KEY") "tab-bar-probe")
(let ((stamp (random 1000000)))
  (setf (uiop:getenv "EIKONAL_STATE_DIR")
        (format nil "/tmp/eikonal-tab-bar-state-~a/" stamp)))

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *probe-output* *standard-output*)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defparameter *screenshot-root*
  (uiop:ensure-directory-pathname
   (or (uiop:getenv "EIKONAL_TAB_SHOT_DIR")
       (merge-pathnames "eikonal-tab-bar-shots/" (uiop:temporary-directory)))))
(defparameter *shot-normal*
  (merge-pathnames "eikonal-tab-bar-normal.png" *screenshot-root*))
(defparameter *shot-single*
  (merge-pathnames "eikonal-tab-bar-single-file.png" *screenshot-root*))
(defparameter *shot-overflow*
  (merge-pathnames "eikonal-tab-bar-overflow.png" *screenshot-root*))

(defparameter *files-root*
  (merge-pathnames (format nil "eikonal-tab-bar-files-~d/" (random 1000000))
                   (uiop:temporary-directory)))
(when (uiop:directory-exists-p *files-root*)
  (uiop:delete-directory-tree *files-root* :validate t))
(ensure-directories-exist *files-root*)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun write-text (name text)
  (let ((path (merge-pathnames name *files-root*)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (write-string text out))
    path))

(defun tabs () (eikonal.editor.base::frame-tabs *frame*))
(defun tab-by-title (title)
  (find title (tabs) :key #'eikonal.editor.base::tab-title :test #'string=))
(defun current-tab () (eikonal.editor.base::frame-current-tab *frame*))
(defun current-title ()
  (let ((tab (current-tab))) (and tab (eikonal.editor.base::tab-title tab))))
(defun bar () (eikonal.editor.base::frame-tab-bar *frame*))
(defun bar-height ()
  (ignore-errors (round (eikonal.clim:bounding-rectangle-height (bar)))))
(defun show-title (title)
  (let ((tab (tab-by-title title)))
    (when tab
      (eikonal.editor.base::show-tab tab *frame* :ensure-editor-visible t))
    tab))
(defun item-for-title (layout title)
  (find title (getf layout :tabs)
        :key (lambda (item)
               (eikonal.editor.base::tab-title (getf item :tab)))
        :test #'string=))
(defun make-click (pane x y &key (button eikonal.clim:+pointer-left-button+))
  (let ((event (make-instance 'eikonal.clim:pointer-button-press-event
                              :sheet pane :x x :y y :button button
                              :modifier-state 0)))
    (setf (slot-value event (find-symbol "SHEET-X" "EIKONAL.CLIM.INTERNALS")) x)
    (setf (slot-value event (find-symbol "SHEET-Y" "EIKONAL.CLIM.INTERNALS")) y)
    event))
(defun make-motion (pane x y)
  (let ((event (make-instance 'eikonal.clim:pointer-motion-event
                              :sheet pane :x x :y y :modifier-state 0)))
    (setf (slot-value event (find-symbol "SHEET-X" "EIKONAL.CLIM.INTERNALS")) x)
    (setf (slot-value event (find-symbol "SHEET-Y" "EIKONAL.CLIM.INTERNALS")) y)
    event))

(defun run-tab-bar-scenario ()
  (let ((eikonal.clim:*application-frame* *frame*))
    ;; 开窗默认只有聊天列（编辑区未开）：标签条无论策略都不占位。
    (check "编辑器未开时标签条不占位"
           (and (eq eikonal.editor.base:*tab-bar-policy* :always)
                (not (eikonal.editor.base::tab-bar-visible-p *frame*))
                (zerop (bar-height))))
    ;; 开窗默认只有聊天列；显隐策略作用在“编辑区可选”的前提下。
    (eikonal.editor.base:set-editor-visible *frame* t)
    (sleep 0.05)
    (check "默认 always：一张标签也显示，条有高度"
           (and (eq eikonal.editor.base:*tab-bar-policy* :always)
                (eikonal.editor.base::tab-bar-visible-p *frame*)
                (> (bar-height) 0))
           (format nil "policy=~s visible=~s height=~s"
                   eikonal.editor.base:*tab-bar-policy*
                   (eikonal.editor.base::tab-bar-visible-p *frame*)
                   (bar-height)))
    (eikonal.editor.base::cycle-tab-bar-visibility)
    (sleep 0.05)
    (check "auto：一张标签隐藏且不占高度"
           (and (eq eikonal.editor.base:*tab-bar-policy* :auto)
                (not (eikonal.editor.base::tab-bar-visible-p *frame*))
                (zerop (bar-height)))
           (format nil "policy=~s visible=~s height=~s"
                   eikonal.editor.base:*tab-bar-policy*
                   (eikonal.editor.base::tab-bar-visible-p *frame*)
                   (bar-height)))
    ;; 标签条显示过之后再隐藏，CLIM 的 stream-pane 组合会拿已画内容当 min-height；
    ;; 隐藏后的下一次消息重绘不能再把它撑回来。
    (eikonal.editor.api:display-message "隐藏后重绘探针")
    (sleep 0.05)
    (check "隐藏后消息重绘不再把标签条撑回 32px"
           (and (not (eikonal.editor.base::tab-bar-visible-p *frame*))
                (zerop (bar-height))))
    (eikonal.editor.base::cycle-tab-bar-visibility)
    (sleep 0.05)
    (check "never：始终隐藏，条高为 0"
           (and (eq eikonal.editor.base:*tab-bar-policy* :never)
                (not (eikonal.editor.base::tab-bar-visible-p *frame*))
                (zerop (bar-height))))
    (eikonal.editor.base::cycle-tab-bar-visibility)
    (sleep 0.05)
    (check "循环回 always"
           (and (eq eikonal.editor.base:*tab-bar-policy* :always)
                (eikonal.editor.base::tab-bar-visible-p *frame*)))

    (eikonal.editor.base::open-path
     (namestring (merge-pathnames "one.txt" *files-root*)))
    (sleep 0.05)
    (check "打开单个文件后仍有一张标签且标签条可见"
           (and (= 1 (length (tabs)))
                (equal (current-title) "one.txt")
                (eikonal.editor.base::tab-bar-visible-p *frame*)
                (> (bar-height) 0)))
    (eikonal.editor.platform::frame-screenshot
     *frame* :format :png :path (namestring *shot-single*))
    (eikonal.editor.base::open-path
     (namestring (merge-pathnames "two.txt" *files-root*)))
    (sleep 0.1)
    (check "两张标签时标签条出现" (eikonal.editor.base::tab-bar-visible-p *frame*))

    ;; 点标签：切页，并把焦点交回编辑器。
    (let* ((pane (bar))
           (layout (eikonal.editor.base::tab-bar-layout pane))
           (item (item-for-title layout "one.txt"))
           (x (floor (+ (getf item :x1) (getf item :x2)) 2))
           (y (floor (eikonal.clim:bounding-rectangle-height pane) 2)))
      (eikonal.editor.surface:focus-frame-on *frame* :input)
      (eikonal.clim:handle-event pane (make-click pane x y))
      (sleep 0.05)
      (check "点标签切到该标签"
             (equal (current-title) "one.txt")
             (format nil "current=~a" (current-title)))
      (check "点标签后焦点回编辑器"
             (eq (eikonal.editor.surface:focus-target-kind
                  (eikonal.editor.surface:focus-target *frame*))
                 :editor))

      ;; 悬停另一张标签会露出关闭按钮；点关闭只关它，不把它先激活。
      (let* ((two-item (item-for-title
                        (eikonal.editor.base::tab-bar-layout pane) "two.txt"))
             (hx (floor (+ (getf two-item :x1) (getf two-item :x2)) 2)))
        (eikonal.clim:handle-event pane (make-motion pane hx y))
        (sleep 0.02)
        (check "悬停后 hover-tab 指向该标签"
               (eq (eikonal.editor.base::tab-bar-hover-tab pane)
                   (tab-by-title "two.txt")))
        (let* ((layout (eikonal.editor.base::tab-bar-layout pane))
               (two-item (item-for-title layout "two.txt"))
               (cx (floor (+ (getf two-item :close-x1)
                             (getf two-item :close-x2)) 2)))
          (check "悬停让非当前标签的关闭按钮可见"
                 (getf two-item :close-visible))
          (eikonal.clim:handle-event pane (make-click pane cx y))
          (sleep 0.05)
          (check "点关闭只关闭 hover 标签，不先激活它"
                 (and (= 1 (length (tabs)))
                      (equal (current-title) "one.txt")
                      (null (tab-by-title "two.txt"))
                      (null (eikonal.editor.base::tab-bar-hover-tab pane)))))))
      (check "默认始终显示：降到一张标签后标签条仍在"
             (and (eikonal.editor.base::tab-bar-visible-p *frame*)
                  (> (bar-height) 0))))

    ;; 再从两个标签验新建按钮（空 scratch 会被下一次打开文件收掉）。
    (eikonal.editor.base::open-path
     (namestring (merge-pathnames "three.txt" *files-root*)))
    (sleep 0.05)
    (let* ((pane (bar))
           (layout (eikonal.editor.base::tab-bar-layout pane))
           (plus (getf layout :plus))
           (x (floor (+ (getf plus :x1) (getf plus :x2)) 2))
           (y (floor (eikonal.clim:bounding-rectangle-height pane) 2)))
      (eikonal.clim:handle-event pane (make-click pane x y))
      (sleep 0.05)
      (check "点新建按钮新建 scratch 标签"
             (and (= 3 (length (tabs)))
                  (uiop:string-prefix-p "*scratch*" (or (current-title) "")))
             (format nil "tabs=~d current=~a" (length (tabs)) (current-title))))

    (eikonal.editor.base::open-path
     (namestring (merge-pathnames "file-01.txt" *files-root*)))
    (sleep 0.05)
    (check "下一次打开文件收掉空 scratch"
           (and (= 3 (length (tabs)))
                (not (find "*scratch*" (tabs)
                           :key #'eikonal.editor.base::tab-title
                           :test (lambda (needle value)
                                   (and value (uiop:string-prefix-p needle value)))))))
    (eikonal.editor.platform::frame-screenshot
     *frame* :format :png :path (namestring *shot-normal*))

    (dotimes (i 16)
      (let ((name (format nil "file-~2,'0d.txt" (+ i 2))))
        (eikonal.editor.base::open-path
         (namestring (merge-pathnames name *files-root*)))))
    (sleep 0.1)
    (show-title "file-08.txt")
    (sleep 0.05)
    (let* ((pane (bar))
           (all-tabs (tabs))
           (layout (eikonal.editor.base::tab-bar-layout pane))
           (items (getf layout :tabs))
           (width (round (eikonal.clim:bounding-rectangle-width pane)))
           (left (getf layout :left-overflow))
           (right (getf layout :right-overflow))
           (y (floor (eikonal.clim:bounding-rectangle-height pane) 2)))
      (check "标签很多时进入溢出模式"
             (and (< (length items) (length all-tabs))
                  left right)
             (format nil "tabs=~d items=~d left=~s right=~s"
                     (length all-tabs) (length items)
                     (not (null left)) (not (null right))))
      (check "溢出时当前标签仍可见"
             (and (item-for-title layout "file-08.txt") t))
      (check "标签与 + 的布局不超出编辑区宽度"
             (and (every (lambda (item)
                           (and (>= (getf item :x1) 0)
                                (<= (getf item :x2) width)))
                         items)
                  (let ((plus (getf layout :plus)))
                    (and (>= (getf plus :x1) 0)
                         (<= (getf plus :x2) width)))))
      (eikonal.editor.platform::frame-screenshot
       *frame* :format :png :path (namestring *shot-overflow*))
      (check "左右溢出入口命中为清单"
             (and (eq (eikonal.editor.base::tab-bar-hit
                       pane (floor (+ (getf left :x1) (getf left :x2)) 2))
                      :list)
                  (eq (eikonal.editor.base::tab-bar-hit
                       pane (floor (+ (getf right :x1) (getf right :x2)) 2))
                      :list)))
      (let* ((before (length (tabs)))
             (lx (floor (+ (getf left :x1) (getf left :x2)) 2)))
        (eikonal.clim:handle-event pane (make-click pane lx y))
        (sleep 0.05)
        (check "点溢出入口打开临时清单，标签表不增项"
               (and (eikonal.editor.base::tab-temporary-page-open-p *frame*)
                    (= (length (tabs)) before)
                    (not (eikonal.editor.base::tab-bar-visible-p *frame*))
                    (zerop (bar-height))))
        (eikonal.editor.base::close-temporary-page *frame*)
        (sleep 0.05)
        (check "关掉临时清单后标签条恢复"
               (and (not (eikonal.editor.base::tab-temporary-page-open-p *frame*))
                    (eikonal.editor.base::tab-bar-visible-p *frame*))))

      ;; 中键关闭一个未修改标签；关闭的是被点的那张，不改变当前项。
      (let* ((current (current-tab))
             (victim (find-if (lambda (item)
                                (let ((tab (getf item :tab)))
                                  (and (not (eq tab current))
                                       (not (eikonal.editor.base::tab-modified-p tab)))))
                              items))
             (before (length (tabs))))
        (when victim
          (let* ((tab (getf victim :tab))
                 (vx (floor (+ (getf victim :x1) (getf victim :x2)) 2)))
            (eikonal.clim:handle-event
             pane (make-click pane vx y :button eikonal.clim:+pointer-middle-button+))
            (sleep 0.05)
            (check "中键关闭目标标签并保持当前标签"
                   (and (= (length (tabs)) (1- before))
                        (not (member tab (tabs) :test #'eq))
                        (equal (current-title) "file-08.txt"))))))

    ;; 隐藏编辑区时标签条不占高度；恢复时回来。
    (eikonal.editor.base::com-toggle-editor)
    (sleep 0.1)
    (check "编辑区隐藏时标签条高度为 0"
           (and (not (eikonal.editor.base::tab-bar-visible-p *frame*))
                (zerop (bar-height))))
    (eikonal.editor.base::com-toggle-editor)
    (sleep 0.1)
    (check "编辑区恢复后标签条回来"
           (and (eikonal.editor.base::tab-bar-visible-p *frame*)
                (> (bar-height) 0)))
    t))

(unwind-protect
     (progn
       (write-text "one.txt" "one")
       (write-text "two.txt" "two")
       (write-text "three.txt" "three")
       (dotimes (i 18)
         (write-text (format nil "file-~2,'0d.txt" (1+ i))
                     (format nil "content ~d" (1+ i))))
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal tab bar probe"))
       (unless (and (wait-until (lambda ()
                                  (and *frame*
                                       (eikonal.editor.api:editor-window *frame*))))
                    (wait-until (lambda () (eikonal.clim:frame-process *frame*))))
         (error "editor frame did not start"))
       ;; 让 adopt-frame 的首次布局/graft 完成；标签条在这个时点后才可量高。
       (sleep 0.3)
       (eikonal.editor.platform:editor-call-on-frame
        *frame*
        (lambda ()
          (let ((*standard-output* *probe-output*))
            (run-tab-bar-scenario)))
        :seconds 120))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (uiop:delete-directory-tree *files-root* :validate t)))

(format t "~&@@@ 标签条探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ 截图：~a~%~a~%~a~%"
        *shot-single* *shot-normal* *shot-overflow*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
