;;; check-tabs-frame.lisp --- TB1 标签表/页面/视图/关闭/自动保存的离屏 frame 探针。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-tabs-frame.lisp
;;;
;;; 手动探针，不进 make test。所有页面动作都在 frame 线程上跑；文件系统检查在主线程。
;;; 场景：scratch → tree/buffer 多标签 → 同页保留未保存正文 → 视图快照 → C-x b 新建
;;; scratch → C-x C-b 清单 RET → 修改的 tree 关闭 Cancel/Discard/Save → 分窗/关标签
;;; → 模式与只读重建 → 后台 tree 标签自动保存 → 关闭最后一张得到新 scratch。
;;; 标签条的像素/鼠标行为在 dev/probes/check-tab-bar.lisp。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "DEEPSEEK_API_KEY") "tabs-frame-probe")
(let ((stamp (random 1000000)))
  (setf (uiop:getenv "EIKONAL_STATE_DIR")
        (format nil "/tmp/eikonal-tabs-frame-state-~a/" stamp))
  (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR")
        (format nil "/tmp/eikonal-tabs-frame-auto-~a/" stamp)))

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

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

(defparameter *files-root*
  (merge-pathnames (format nil "eikonal-tabs-frame-files-~d/" (random 1000000))
                   (uiop:temporary-directory)))
(defparameter *autosave-root*
  (pathname (uiop:getenv "EIKONAL_AUTOSAVE_DIR")))
(when (uiop:directory-exists-p *files-root*)
  (uiop:delete-directory-tree *files-root* :validate t))
(ensure-directories-exist *files-root*)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun make-eikon-file (name text)
  (let ((path (merge-pathnames name *files-root*)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (eikonal.eikon:write-eikon-document-to-stream
       (eikonal.eikon:make-eikon-document
        :nodes (list (eikonal.document:make-text-run text)))
       out))
    path))

(defun make-text-file (name text)
  (let ((path (merge-pathnames name *files-root*)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (write-string text out))
    path))

(defun file-text (name)
  (with-open-file (in (merge-pathnames name *files-root*)
                      :external-format :utf-8)
    (with-output-to-string (out)
      (loop for ch = (read-char in nil nil) while ch do (write-char ch out)))))

(defun tabs () (eikonal.editor.base::frame-tabs *frame*))
(defun tab-by-title (title)
  (find title (tabs) :key #'eikonal.editor.base::tab-title :test #'string=))
(defun current-tab () (eikonal.editor.base::frame-current-tab *frame*))
(defun current-title ()
  (let ((tab (current-tab))) (and tab (eikonal.editor.base::tab-title tab))))
(defun bar-height ()
  (ignore-errors
    (round (eikonal.clim:bounding-rectangle-height
            (eikonal.editor.base::frame-tab-bar *frame*)))))
(defun active-pane () (eikonal.editor.api:frame-main-surface-pane *frame*))
(defun pane-session (pane)
  (eikonal.editor.surface:document-surface-session pane))
(defun active-session () (pane-session (active-pane)))
(defun session-page (session) (eikonal.base:session-document session))
(defun pos-equal-p (a b)
  (and a b
       (= (eikonal.document:document-position-index a)
          (eikonal.document:document-position-index b))
       (= (eikonal.document:document-position-offset a)
          (eikonal.document:document-position-offset b))))
(defun save-caret ()
  (eikonal.base:view-state-caret
   (eikonal.base:session-view-state (active-session))))
(defun show-title (title)
  (let ((tab (tab-by-title title)))
    (when tab
      (eikonal.editor.base::show-tab tab *frame* :ensure-editor-visible t))
    tab))
(defun edit-at-caret (text)
  (eikonal.editor.api:session-edit (active-session) :insert-text
    :nodes (list (eikonal.document:make-text-run text))))

(defun run-tabs-frame-scenario ()
  (let ((eikonal.clim:*application-frame* *frame*))
    ;; 启动：主编辑区的空白 scratch 也是一张标签；编辑器默认只看聊天列，标签条暂不占位。
    (check "启动有一张 *scratch* 标签"
           (and (= 1 (length (tabs)))
                (uiop:string-prefix-p "*scratch*" (or (current-title) "")))
           (format nil "tabs=~d current=~a" (length (tabs)) (current-title)))
    (check "开窗编辑器未开时标签条隐藏且不占高度"
           (and (not (eikonal.editor.base::tab-bar-visible-p *frame*))
                (zerop (bar-height))))

    ;; 打开入口开新标签；空 scratch 在打开文件后退出，标签数等于文件数。
    (dolist (name '("a.eikon" "b.eikon" "c.txt" "d.txt"))
      (eikonal.editor.base::open-path
       (namestring (merge-pathnames name *files-root*))))
    (sleep 0.1)
    (check "打开四个文件后有四张标签，空 scratch 已收掉"
           (and (= 4 (length (tabs)))
                (equal (mapcar #'eikonal.editor.base::tab-title (tabs))
                       '("a.eikon" "b.eikon" "c.txt" "d.txt")))
           (format nil "tabs=~s"
                   (mapcar #'eikonal.editor.base::tab-title (tabs))))
    (check "tree 与 buffer 都入表；FRAME:BUFFERS 仍只返回 buffer 投影"
           (let ((buffers (eikonal.clim.esa.frame:buffers *frame*)))
             (and (= 4 (length (tabs)))
                  (= 2 (count-if (lambda (tab)
                                   (typep (eikonal.editor.base::tab-page tab)
                                          'eikonal.base:tree-document))
                                 (tabs)))
                  (every (lambda (buffer) (typep buffer 'eikonal.base:buffer)) buffers)
                  (equal (mapcar (lambda (buffer)
                                   (eikonal.clim.esa.utils:name buffer))
                                 buffers)
                         '("c.txt" "d.txt"))))
           (format nil "frame:BUFFERS=~s"
                   (mapcar (lambda (buffer)
                             (eikonal.clim.esa.utils:name buffer))
                           (eikonal.clim.esa.frame:buffers *frame*))))
    (check "两张以上标签时标签条有真实高度"
           (and (eikonal.editor.base::tab-bar-visible-p *frame*)
                (> (round (eikonal.clim:bounding-rectangle-height
                           (eikonal.editor.base::frame-tab-bar *frame*)))
                   0)))

    ;; tree 页面留在标签表里：改过的正文和同一页面对象在切走再打开后仍在。
    (show-title "a.eikon")
    (let* ((a-tab (tab-by-title "a.eikon"))
           (a-page (eikonal.editor.base::tab-page a-tab))
           (a-mode (eikonal.base:session-mode (active-session)))
           (a-revision (eikonal.document:document-revision a-page)))
      (eikonal.base:session-set-caret
       (active-session) (eikonal.document:document-end-position a-page))
      (edit-at-caret "保留")
      (check "修改 tree 页面后修订前进"
             (> (eikonal.document:document-revision a-page) a-revision))
      (let ((saved-caret (save-caret)))
        (show-title "b.eikon")
        (sleep 0.05)
        ;; 再走 C-x C-f 打开同一路径：应切回原标签，不重读盘。
        (eikonal.editor.base::open-path
         (namestring (merge-pathnames "a.eikon" *files-root*)))
        (sleep 0.05)
        (check "C-x C-f 命中已有 tree 标签：不重读、不新增"
               (and (equal (current-title) "a.eikon")
                    (= 4 (length (tabs)))
                    (eq (session-page (active-session)) a-page)
                    (search "保留"
                            (eikonal.document:document-plain-text a-page)))
               (format nil "current=~a tabs=~d" (current-title) (length (tabs))))
        (check "tree 切回保持同一页面对象、模式和光标"
               (and (eq (eikonal.base:session-mode (active-session)) a-mode)
                    (eq (eikonal.editor.base::tab-page
                         (tab-by-title "a.eikon"))
                        a-page)
                    (pos-equal-p (save-caret) saved-caret))
               (format nil "caret=~s" (save-caret)))))
    (check "tree 标签保存同模式"
           (let ((tab (tab-by-title "a.eikon")))
             (eq (eikonal.editor.base::tab-page-mode tab)
                 (eikonal.base:session-mode (active-session)))))

    ;; buffer 的窗格视图快照（tree 的已在上一步验）。
    (show-title "c.txt")
    (let* ((c-tab (tab-by-title "c.txt"))
           (c-page (eikonal.editor.base::tab-page c-tab))
           (pos (eikonal.base:document-line-column-position c-page 0 2)))
      (eikonal.base:session-set-caret (active-session) pos)
      (show-title "d.txt")
      (sleep 0.05)
      (show-title "c.txt")
      (sleep 0.05)
      (check "buffer 标签的每窗格视图快照恢复光标"
             (and (eq (session-page (active-session)) c-page)
                  (pos-equal-p (save-caret) pos))))

    ;; C-x b 不认识的标题：开同名 scratch 标签。
    (let* ((before (length (tabs)))
           (target (eikonal.editor.base::switch-to-tab-by-name
                    "probe-scratch" *frame*)))
      (sleep 0.05)
      (check "C-x b 未知名开同名 scratch 标签"
             (and target
                  (= (length (tabs)) (1+ before))
                  (equal (eikonal.editor.base::tab-title target)
                         "probe-scratch")
                  (eq (current-tab) target)))
      (eikonal.editor.base::close-current-tab *frame* :confirm nil))
    (sleep 0.05)

    ;; C-x C-b 清单是临时整页：不新增标签、隐藏标签条、能列全部页面、RET 切回。
    (let* ((before (length (tabs)))
           (list-buffer (eikonal.editor.base::buffer-list-show *frame*)))
      (sleep 0.05)
      (check "清单是临时整页，不新增标签，标签条暂时隐藏"
             (and list-buffer
                  (= (length (tabs)) before)
                  (not (eikonal.editor.base::tab-bar-visible-p *frame*))
                  (not (eikonal.editor.base::frame-current-tab *frame*))))
      (let ((entries (eikonal.editor.base::buffer-list-entries *frame*)))
        (check "清单同时列 tree 与 buffer 页面"
               (and (find "a.eikon" entries :key #'car
                          :test (lambda (needle line) (search needle line)))
                    (find "c.txt" entries :key #'car
                          :test (lambda (needle line) (search needle line)))
                    (find "a.eikon" entries :key #'car
                          :test (lambda (needle line) (search needle line)))))
        (let ((row (position "b.eikon" entries :key #'car
                             :test (lambda (needle line) (search needle line)))))
          (when (and row list-buffer)
            ;; 临时页里的按键移动的是该 session 的光标，不是单纯的 buffer point。
            (eikonal.base:session-set-caret
             (active-session)
             (eikonal.base:document-line-column-position list-buffer row 0))
            (eikonal.editor.base::com-buffer-list-open)
            (sleep 0.1)
            (check "清单 RET 切到所选 tree 标签并关掉清单"
                   (and (equal (current-title) "b.eikon")
                        (= (length (tabs)) before)
                        (eikonal.editor.base::tab-bar-visible-p *frame*)))))))

    ;; 修改的 tree 标签：Cancel 留下；Discard 不写盘；Save 写盘后再关。
    (dolist (name '("e.eikon" "f.eikon"))
      (eikonal.editor.base::open-path
       (namestring (merge-pathnames name *files-root*))))
    (sleep 0.05)
    (show-title "e.eikon")
    (edit-at-caret "!")
    (let* ((e-tab (tab-by-title "e.eikon"))
           (before (length (tabs)))
           (eikonal.editor.base::*kill-modified-buffer-answerer*
             (lambda (page) (declare (ignore page)) :cancel)))
      (eikonal.editor.base::close-current-tab *frame* :confirm t)
      (sleep 0.05)
      (check "tree 关闭 Cancel 保留标签与原正文"
             (and (= (length (tabs)) before)
                  (member e-tab (tabs) :test #'eq)
                  (equal (current-title) "e.eikon"))))
    (let ((eikonal.editor.base::*kill-modified-buffer-answerer*
            (lambda (page) (declare (ignore page)) :discard)))
      (eikonal.editor.base::close-current-tab *frame* :confirm t)
      (sleep 0.05)
      (check "tree 关闭 Discard 摘掉标签且不改盘"
             (and (not (tab-by-title "e.eikon"))
                  (not (search "!" (file-text "e.eikon"))))))
    (show-title "f.eikon")
    (edit-at-caret "!")
    (let ((eikonal.editor.base::*kill-modified-buffer-answerer*
            (lambda (page) (declare (ignore page)) :save)))
      (eikonal.editor.base::close-current-tab *frame* :confirm t)
      (sleep 0.05)
      (check "tree 关闭 Save 先写盘再摘标签"
             (and (not (tab-by-title "f.eikon"))
                  (search "!" (file-text "f.eikon")))))

    ;; 只读 tree 页面切走再回来仍只读。
    (eikonal.editor.base::open-path
     (namestring (merge-pathnames "ro.eikon" *files-root*)))
    (sleep 0.05)
    (let ((ro-tab (tab-by-title "ro.eikon")))
      (check "只读 tree 页面入表且标记只读"
             (and ro-tab (eikonal.editor.base::tab-read-only-p ro-tab)
                  (eikonal.base:session-read-only-p (active-session))))
      (show-title "c.txt")
      (sleep 0.05)
      (show-title "ro.eikon")
      (sleep 0.05)
      (check "只读页面切回仍只读，backend 保持"
             (and (eikonal.base:session-read-only-p (active-session))
                  (eq (eikonal.editor.base::tab-backend ro-tab) :tree))))

    ;; 后台未保存 tree 标签进入自动保存；同一页面不重复拍。
    (eikonal.editor.base::open-path
     (namestring (merge-pathnames "g.eikon" *files-root*)))
    (sleep 0.05)
    (edit-at-caret "!")
    (show-title "c.txt")
    (sleep 0.05)
    (eikonal.editor.base::autosave-now *frame*)
    (sleep 0.1)
    (let* ((entries (eikonal.editor.base::autosave-entries))
           (paths (mapcar (lambda (entry) (getf entry :path)) entries)))
      (check "后台修改的 tree 标签被自动保存"
             (and (some (lambda (path) (search "a.eikon" (namestring path))) paths)
                  (some (lambda (path) (search "g.eikon" (namestring path))) paths))
             (format nil "entries=~d" (length entries)))
      (check "自动保存不重复同一路径"
             (= (length paths)
                (length (remove-duplicates paths :test #'equal))))
      (check "只读页面没有自动保存"
             (not (some (lambda (path) (search "ro.eikon" (namestring path))) paths))))

    ;; 分窗：不新增标签；两窗切不同标签互不影响；关标签替掉两窗；关窗不关标签。
    (show-title "b.eikon")
    (sleep 0.05)
    (let* ((before (length (tabs)))
           (b-page (eikonal.editor.base::tab-page (tab-by-title "b.eikon")))
           (surface (eikonal.editor.base::split-window-in-frame *frame* :horizontal)))
      (sleep 0.05)
      (check "分窗不新增标签"
             (and surface (= (length (tabs)) before)
                  (= 2 (length (eikonal.clim.esa.frame:windows *frame*)))))
      (let* ((extra (second (eikonal.clim.esa.frame:windows *frame*))))
        (eikonal.editor.surface::focus-editor-pane *frame* extra)
        (show-title "c.txt")
        (sleep 0.05)
        (check "焦点窗格切标签不影响另一窗格的标签"
               (and (equal (current-title) "c.txt")
                    (some (lambda (window)
                            (let ((page (session-page (pane-session window))))
                              (and page (equal (eikonal.editor.base::tab-title
                                                (eikonal.editor.base::tab-for-page page *frame*))
                                               "b.eikon"))))
                          (eikonal.clim.esa.frame:windows *frame*)))
               (format nil "active=~a" (current-title)))
        (show-title "b.eikon")
        (sleep 0.05)
        (eikonal.editor.base::close-current-tab *frame* :confirm nil)
        (sleep 0.05)
        (let* ((remaining (tabs))
               (windows (eikonal.clim.esa.frame:windows *frame*))
               (shown (session-page (active-session))))
          (check "关掉两窗都显示的标签：两窗一起换到同一替换页"
                 (and (= (length remaining) (1- before))
                      (= 2 (length windows))
                      (not (eq shown b-page))
                      (every (lambda (window)
                               (eq (session-page (pane-session window)) shown))
                             windows))))
        (let* ((before-delete (length (tabs)))
               (target (second (eikonal.clim.esa.frame:windows *frame*))))
          (eikonal.editor.base::delete-window-in-frame *frame* target)
          (sleep 0.05)
          (check "关掉一块窗格不关标签"
                 (and (= (length (tabs)) before-delete)
                      (= 1 (length (eikonal.clim.esa.frame:windows *frame*))))))))

    ;; 最后一个标签关闭：新建 scratch 接替。
    (loop while (> (length (tabs)) 1)
          do (eikonal.editor.base::close-current-tab *frame* :confirm nil)
             (sleep 0.02))
    (eikonal.editor.base::close-current-tab *frame* :confirm nil)
    (sleep 0.05)
    (check "关闭最后一张标签得到新 scratch"
           (and (= 1 (length (tabs)))
                (uiop:string-prefix-p "*scratch*" (or (current-title) "")))
           (format nil "tabs=~d current=~a" (length (tabs)) (current-title)))
    (check "只剩一张标签后标签条仍显示（默认 always）"
           (and (eikonal.editor.base::tab-bar-visible-p *frame*)
                (> (bar-height) 0)))
    t))

(unwind-protect
     (progn
       (make-eikon-file "a.eikon" "alpha")
       (make-eikon-file "b.eikon" "beta")
       (make-text-file "c.txt" "one\ntwo\n")
       (make-text-file "d.txt" "dee\n")
       (make-eikon-file "e.eikon" "echo")
       (make-eikon-file "f.eikon" "foxtrot")
       (make-eikon-file "g.eikon" "golf")
       (make-eikon-file "ro.eikon" "readonly")
       (sb-posix:chmod (namestring (merge-pathnames "ro.eikon" *files-root*)) #o444)
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal tabs frame probe"))
       (unless (and (wait-until (lambda ()
                                  (and *frame*
                                       (eikonal.editor.api:editor-window *frame*))))
                    (wait-until (lambda () (eikonal.clim:frame-process *frame*))))
         (error "editor frame did not start"))
       (eikonal.editor.platform:editor-call-on-frame
        *frame*
        (lambda ()
          (let ((*standard-output* *probe-output*))
            (run-tabs-frame-scenario)))
        :seconds 120))
  (ignore-errors (sb-posix:chmod
                  (namestring (merge-pathnames "ro.eikon" *files-root*)) #o644))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (uiop:delete-directory-tree *files-root* :validate t)))

(format t "~&@@@ 标签 frame 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
