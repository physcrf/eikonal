;;; check-chooser-hierarchy.lisp --- MC1.1: 多层级选择框的离屏 frame 行为合同。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chooser-hierarchy.lisp
;;;
;;; 覆盖根→分支→叶子、子分支、返回、筛选/滚动/光标恢复、禁用分支、深度上限、
;;; 鼠标点击、面包屑尺寸、单层后退，以及层级与多选/prompt-session 的拒绝。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-chooser-hierarchy-~a/" (random 1000000)))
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
(defvar *state* nil)
(defvar *result* :unset)
(defvar *cancelled* :unset)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun call-on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 60))

(defun key-event (key-name &optional character)
  (make-instance 'eikonal.clim:key-press-event
                 :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                 :x 0 :y 0 :modifier-state 0
                 :key-name key-name :key-character character))

(defun press (state key-name &optional character)
  (call-on-frame
   (lambda ()
     (eikonal.editor.base::chooser-pane-key-press
      state (key-event key-name character)))))

(defun open-chooser (items &key (default-index 0) filter-p multi-select)
  (setf *result* :unset *cancelled* :unset)
  (call-on-frame
   (lambda ()
     (setf *state*
           (eikonal.editor.base::choose-from-list
            items
            :eyebrow "层级" :title "选一个"
            :default-index default-index
            :filter-p filter-p
            :multi-select multi-select
            :callback
            (lambda (value cancelled)
              (setf *result* value *cancelled* cancelled))))))
  *state*)

(defun state-depth (state)
  (eikonal.editor.base::chooser-pane-depth state))

(defun state-path-labels (state)
  (mapcar #'eikonal.editor.base::chooser-item-label
          (eikonal.editor.base::chooser-pane-path state)))

(defun state-labels (state)
  (mapcar #'eikonal.editor.base::chooser-item-label
          (eikonal.editor.base::chooser-pane-state-items state)))

(defun current-value (state)
  (let ((item (eikonal.editor.base::chooser-pane-current-item state)))
    (and item (eikonal.editor.base::chooser-item-value item))))

(defun current-label (state)
  (let ((item (eikonal.editor.base::chooser-pane-current-item state)))
    (and item (eikonal.editor.base::chooser-item-label item))))

(defun chooser-pane-count ()
  (labels ((walk (sheet)
             (+ (if (typep sheet 'eikonal.editor.base::chooser-pane) 1 0)
                (loop for child in (ignore-errors
                                     (eikonal.clim:sheet-children sheet))
                      sum (walk child)))))
    (call-on-frame
     (lambda ()
       (walk (eikonal.clim:frame-top-level-sheet *frame*))))))

(defun card-height-matches-p (state)
  (let* ((items (eikonal.editor.base::chooser-pane-state-items state))
         (depth (state-depth state))
         (rect (eikonal.editor.base::chooser-pane-state-card-rect state))
         (actual (eikonal.clim:bounding-rectangle-height rect))
         (expected (eikonal.editor.base::chooser-card-height
                    items
                    :viewport-height
                    (eikonal.editor.base::chooser-pane-state-viewport-height state)
                    :breadcrumb-p (> depth 1))))
    (values (= actual expected) actual expected)))

(defun row-center-y (state index)
  (let* ((rect (eikonal.editor.base::chooser-pane-state-card-rect state))
         (picker (eikonal.editor.base::chooser-pane-state-picker state))
         (items (eikonal.editor.base::chooser-pane-state-items state))
         (depth (state-depth state))
         (top (+ (eikonal.clim:bounding-rectangle-min-y rect)
                 eikonal.editor.base::+chooser-card-padding+
                 eikonal.editor.base::+chooser-card-header-height+
                 (if (> depth 1)
                     eikonal.editor.base::+chooser-card-breadcrumb-height+
                     0)))
         (row-top (+ top
                     (- (eikonal.editor.base::chooser-items-row-offset items index)
                        (eikonal.focus:picker-model-scroll picker)))))
    (+ row-top
       (/ (eikonal.editor.base::chooser-item-row-height (nth index items)) 2))))

(defun click-row (state index)
  (call-on-frame
   (lambda ()
     (eikonal.editor.base::chooser-pane-click
      state 0 (row-center-y state index)))))

(defparameter *nested-items*
  (list (list :label "普通" :value :plain)
        (list :label "退出" :value :quit)
        (list :label "主题" :value :themes
              :children
              (list (list :label "浅色" :value :light)
                    (list :label "深色" :value :dark
                          :children
                          (list (list :label "语法" :value :syntax)
                                (list :label "界面" :value :ui)))
                    (list :label "自动" :value :auto)))
        (list :label "语言" :value :lang
              :children
              (list (list :label "中文" :value :zh)
                    (list :label "English" :value :en)))))

(defun nested-chain (depth)
  (if (<= depth 1)
      (list (list :label "叶子" :value :leaf))
      (list (list :label (format nil "L~d" depth)
                  :value depth
                  :children (nested-chain (1- depth))))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chooser hierarchy probe"))
       (check "offline editor frame 起来"
              (and (wait-until
                    (lambda ()
                      (and *frame*
                           (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))

       ;; 根 → 主题 → 深色 → 语法 → 返回；一个 pane/光标/binding。
       (let* ((state (open-chooser *nested-items* :default-index 2 :filter-p t))
              (root-pane (eikonal.editor.base::chooser-pane-state-pane state))
              (root-focus (eikonal.editor.base::chooser-pane-state-focus state))
              (root-height (eikonal.clim:bounding-rectangle-height
                            (eikonal.editor.base::chooser-pane-state-card-rect state))))
         (check "根层：深度 1、无路径、无面包屑"
                (and (= 1 (state-depth state))
                     (null (state-path-labels state))))
         (multiple-value-bind (ok actual expected) (card-height-matches-p state)
           (check "根层卡片高度不含面包屑行" ok
                  (format nil "actual=~s expected=~s" actual expected)))
         (press state :right)
         (check "右方向进入分支：子层是第 0 项"
                (and (= 2 (state-depth state))
                     (eq :light (current-value state))
                     (equal '("浅色" "深色" "自动") (state-labels state))))
         (check "进入子层复用同一 pane / 焦点 binding / 唯一 overlay"
                (and (eq root-pane
                         (eikonal.editor.base::chooser-pane-state-pane state))
                     (eq root-focus
                         (eikonal.editor.base::chooser-pane-state-focus state))
                     (= 1 (chooser-pane-count)))
                (format nil "pane=~s focus=~s count=~s"
                        (eq root-pane
                            (eikonal.editor.base::chooser-pane-state-pane state))
                        (eq root-focus
                            (eikonal.editor.base::chooser-pane-state-focus state))
                        (chooser-pane-count)))
         (check "子层路径显示分支标签"
                (equal '("主题") (state-path-labels state)))
         (multiple-value-bind (ok actual expected) (card-height-matches-p state)
           (check "子层卡片高度含面包屑行" ok
                  (format nil "actual=~s expected=~s" actual expected)))
         (press state :down)
         (press state :right)
         (check "子分支可继续进入并累积路径"
                (and (= 3 (state-depth state))
                     (eq :syntax (current-value state))
                     (equal '("主题" "深色") (state-path-labels state))))
         (multiple-value-bind (ok actual expected) (card-height-matches-p state)
           (check "深层卡片高度仍按当前层条目计算" ok
                  (format nil "actual=~s expected=~s" actual expected)))
         (press state :left)
         (check "Left 返回父层并恢复父层当前项/滚动对象"
                (and (= 2 (state-depth state))
                     (eq :dark (current-value state))
                     (equal '("主题") (state-path-labels state))))
         (press state :left)
         (check "Left 回到根层并恢复根层当前项"
                (and (= 1 (state-depth state))
                     (eq :themes (current-value state))
                     (null (state-path-labels state))))
         (check "返回根层后卡片高度回到无面包屑值"
                (= root-height (eikonal.clim:bounding-rectangle-height
                                (eikonal.editor.base::chooser-pane-state-card-rect
                                 state))))
         (press state :escape)
         (check "Esc 取消整框" (and (eq *cancelled* t) (null *result*))))

       ;; 叶子提交沿用原回调。
       (let ((state (open-chooser *nested-items* :default-index 2)))
         (press state :right)
         (press state :return #\Return)
         (check "叶子 Enter 提交其 :value"
                (and (eq :light *result*) (null *cancelled*)))
         (check "叶子提交后 overlay 关闭"
                (and (null (eikonal.editor.base::chooser-pane-state-focus state))
                     (= 0 (chooser-pane-count)))))

       ;; 在子层 Esc 取消整张卡，不是只返回一级。
       (let ((state (open-chooser *nested-items* :default-index 2)))
         (press state :right)
         (press state :escape)
         (check "子层 Esc 也取消整框"
                (and (eq *cancelled* t) (= 0 (chooser-pane-count)))))

       ;; 禁用分支不能进入。
       (let ((state (open-chooser
                     (list (list :label "禁用分支" :value :disabled
                                 :disabled-p t
                                 :children
                                 (list (list :label "子" :value :child)))
                           (list :label "可用" :value :yes)))))
         (press state :right)
         (check "禁用分支 Right 不进入"
                (and (= 1 (state-depth state)) (eq :unset *result*)))
         (press state :escape))

       ;; 父层筛选在本层输入清空后才允许 Left/Backspace 返回。
       (let ((state (open-chooser *nested-items* :default-index 2 :filter-p t)))
         (press state nil #\主)
         (check "根层输入筛选"
                (and (string= "主"
                              (eikonal.editor.base::chooser-pane-filter-input state))
                     (= 1 (length (eikonal.editor.base::chooser-pane-filtered-items
                                   state)))))
         (press state :right)
         (press state nil #\深)
         (check "子层有自己的筛选输入"
                (and (= 2 (state-depth state))
                     (eq :dark (current-value state))
                     (string= "深"
                              (eikonal.editor.base::chooser-pane-filter-input state))))
         (press state :left)
         (check "筛选非空时 Left 不离开当前层"
                (= 2 (state-depth state)))
         (press state :backspace)
         (check "Backspace 先删筛选字符"
                (and (= 2 (state-depth state))
                     (string= ""
                              (eikonal.editor.base::chooser-pane-filter-input state))))
         (press state :backspace)
         (check "空输入的 Backspace 返回父层"
                (and (= 1 (state-depth state))
                     (eq :themes (current-value state))
                     (string= "主"
                              (eikonal.editor.base::chooser-pane-filter-input state)))
                (format nil "depth=~s current=~s input=~s"
                        (state-depth state) (current-value state)
                        (eikonal.editor.base::chooser-pane-filter-input state)))
         (press state :escape))

       ;; 光标/滚动恢复：根层有足够多条目让 picker 滚动。
       (let* ((items (append
                      (loop for index below 40
                            collect (list :label (format nil "项~d" index)
                                          :value index))
                      (list (list :label "分支" :value :branch
                                  :children
                                  (list (list :label "子1" :value :c1)
                                        (list :label "子2" :value :c2))))))
              (state (open-chooser items :filter-p t)))
         (press state :end)
         (let ((scroll (eikonal.focus:picker-model-scroll
                        (eikonal.editor.base::chooser-pane-state-picker state)))
               (position (eikonal.editor.base::chooser-pane-current-source-index
                          state)))
           (check "根层 End 到滚动后的分支项"
                  (and (eq :branch (current-value state))
                       (= 40 position)
                       (plusp scroll))
                  (format nil "position=~s scroll=~s" position scroll))
           (press state :right)
           (check "从滚动位置进入子层"
                  (and (= 2 (state-depth state)) (eq :c1 (current-value state))))
           (press state :left)
           (check "返回恢复根层光标/滚动/筛选状态"
                  (and (= 1 (state-depth state))
                       (eq :branch (current-value state))
                       (= 40 (eikonal.editor.base::chooser-pane-current-source-index
                              state))
                       (= scroll (eikonal.focus:picker-model-scroll
                                  (eikonal.editor.base::chooser-pane-state-picker
                                   state)))
                       (string= ""
                                (eikonal.editor.base::chooser-pane-filter-input
                                 state)))
                  (format nil "depth=~s current=~s index=~s scroll=~s/~s input=~s"
                          (state-depth state) (current-value state)
                          (eikonal.editor.base::chooser-pane-current-source-index
                           state)
                          scroll
                          (eikonal.focus:picker-model-scroll
                           (eikonal.editor.base::chooser-pane-state-picker state))
                          (eikonal.editor.base::chooser-pane-filter-input state)))
           (press state :escape)))

       ;; 点击只移动当前项；Enter 才进入分支/提交叶子。
       (let ((state (open-chooser *nested-items* :default-index 2)))
         (click-row state 2)
         (check "点击根层分支只移动高亮，不进入"
                (and (= 1 (state-depth state)) (eq :themes (current-value state))
                     (eq :unset *result*)))
         (press state :return #\Return)
         (check "回车进入根层分支"
                (and (= 2 (state-depth state)) (eq :light (current-value state))))
         (click-row state 1)
         (check "点击子分支只移动高亮，不进入"
                (and (= 2 (state-depth state)) (eq :dark (current-value state))))
         (press state :return #\Return)
         (check "回车进入子分支"
                (and (= 3 (state-depth state)) (eq :syntax (current-value state))))
         (click-row state 1)
         (check "点击叶子只移动高亮，不提交"
                (and (eq :ui (current-value state)) (eq :unset *result*)))
         (press state :return #\Return)
         (check "回车提交叶子并关闭"
                (and (eq :ui *result*) (= 0 (chooser-pane-count)))))

       ;; 深度上限：20 层数据只能钻到 16 层。
       (let ((state (open-chooser (nested-chain 20))))
         (call-on-frame
          (lambda ()
            (dotimes (i 20)
              (eikonal.editor.base::chooser-pane-key-press
               state (key-event :right)))))
         (check "超过 16 层拒绝进入、不递归爆栈"
                (and (= 16 (state-depth state))
                     (not (eikonal.editor.base::chooser-pane-done-p state))))
         (press state :left)
         (check "深度上限后仍能返回"
                (= 15 (state-depth state)))
         (press state :escape))

       ;; 预留的 :children-function 首版不得被调用。
       (let ((state (open-chooser
                     (list (list :label "懒" :value :lazy
                                 :children-function
                                 (lambda (item)
                                   (declare (ignore item))
                                   (error "首版不能调用 :children-function")))))))
         (press state :return #\Return)
         (check ":children-function 条目按叶子提交"
                (and (eq :lazy *result*) (null *cancelled*))))

       ;; 层级与多选/prompt-session 明确拒绝。
       (let ((multi-error
               (call-on-frame
                (lambda ()
                  (handler-case
                      (progn
                        (eikonal.editor.base::choose-from-list
                         *nested-items*
                         :multi-select t
                         :callback (lambda (value cancelled)
                                     (declare (ignore value cancelled))))
                        nil)
                    (error (condition) condition)))))
             (prompt-error
               (call-on-frame
                (lambda ()
                  (handler-case
                      (progn
                        (eikonal.editor.base::choose-from-list
                         *nested-items*
                         :prompt-session t
                         :callback (lambda (value cancelled)
                                     (declare (ignore value cancelled))))
                        nil)
                    (error (condition) condition))))))
         (check "层级 + 多选打开时报错"
                (and multi-error
                     (search "multi-select" (princ-to-string multi-error))))
         (check "层级 + prompt-session 打开时报错"
                (and prompt-error
                     (search "prompt-session" (princ-to-string prompt-error))))
         (check "拒绝后没有残留 chooser"
                (= 0 (chooser-pane-count)))))
  (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process* (ignore-errors (eikonal.clim.sys::destroy-process *process*))))

(format t "~&@@@ 层级选择框探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
