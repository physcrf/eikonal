;;; test-modes.lisp — 模式（mode）测试
;;;
;;;   ./repl-eval.sh eikonal-tools.lisp
;;;   ./repl-eval.sh test-modes.lisp
;;;
;;; 在这里定义两个模式（父子关系）和一个模式自己的命令表/视图类，验证：
;;;   1. 没有模式的缓冲区按键仍查 fundamental-table —— 老行为一点没变；
;;;   2. 设上模式之后按键查的是模式自己的表；
;;;   3. 编辑器变量四级查找（缓冲区 → 模式 → 全局 → 默认）与沿模式父子链继承；
;;;   4. 切模式把窗格上的视图换成模式给的视图，**标签数与标签顺序都不变**；
;;;      给没显示在任何窗格里的缓冲区切模式也一样（那种视图就是它的标签）；
;;;   5. 真按键：模式表里的绑定真的被执行；
;;;   6. **隔离**：模式状态在缓冲区上，一个缓冲区切模式不动别的（连分区里两块显示
;;;      不同缓冲区时也是各按各自的模式查表）；
;;;   7. 每个缓冲区的编辑器变量互不影响；切回 NIL 就回到老行为；
;;;   8. 幂等、视图表不泄漏、缓冲区内容与光标不受影响、新视图真的在窗格上布局过。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;;; ---------------------------------------------------------------------------
;;; 一个演示模式
;;; ---------------------------------------------------------------------------

;;; 模式自己的命令表：继承 fundamental-table，所以 C-f / C-a 这些基本编辑键仍然有效。
(eikonal.clim:define-command-table test-mode-table
  :inherit-from (eikonal.editor.fundamental-view:fundamental-table))

;;; 模式自己的视图类：只为「窗格上那个视图是不是模式给的」能被断言出来。
(defclass test-mode-view (eikonal.syntax.fundamental:view) ())

(defun make-test-mode-view (buffer)
  (make-instance 'test-mode-view :buffer buffer))

;;; 模式表里的一条绑定。C-l 在 fundamental-table 里**没有**绑定（见 eikonal-tools 的
;;; push-key 注释），所以这个键按下与否的差别就是模式在不在。
(defun bind-test-mode-keys (table)
  (eikonal.esclados.command-table-manipulation:set-key
   'com-test-mode-mark table '((#\l :control))))

(eikonal.clim:define-command (com-test-mode-mark :name "Test mode: mark"
                                                 :command-table test-mode-table)
    ()
  "模式表里 C-l 绑的命令：在光标处插一个记号。"
  (eikonal.editor.base:insert-document (eikonal.esclados.frame:current-buffer)
                                     (list "TEST-MODE-KEY")))

;;; 父模式给了两个变量，子模式只改其中一个 —— 另一个要沿父子链继承下来。
(eikonal.base:define-mode test-mode
    (:description "Test mode"
     :variables ((test-mode-indent 4)
                 (test-mode-name "parent"))
     :command-table 'test-mode-table
     :view-maker #'make-test-mode-view)
  (bind-test-mode-keys 'test-mode-table))

(eikonal.base:define-mode test-child-mode
    (:description "Test child mode"
     :parent test-mode
     :variables ((test-mode-name "child"))))

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun in-frame (thunk) (on-frame-result thunk *frame*))

(defun tabs ()
  "标签列表：frame 的缓冲区，按名字。"
  (mapcar #'eikonal.esclados.utils:name (eikonal.esclados.frame:buffers *frame*)))

(defun syntax-view ()
  "当前文本窗格上的语法 view（不是 CLIM 那层包装）。"
  (in-frame
   (lambda ()
     (eikonal.editor.base:eikonal.view
      (eikonal.clim:stream-default-view (find-text-pane *frame*))))))

(defun view-command-table ()
  (in-frame (lambda () (eikonal.editor.base:command-table (syntax-view)))))

(defun set-mode (buffer mode)
  "切模式。走的是命令 COM-SET-MODE 调的那个函数，而且**在 frame 的上下文里**跑：
  它要重画标签栏和菜单栏。"
  (in-frame (lambda () (eikonal.editor.base:set-buffer-mode buffer mode *frame*))))

(defun buffer-text ()
  (format nil "~{~a~^~%~}" (getf (buffer-summary *frame*) :text)))

(defun name-buffer (name)
  (in-frame (lambda () (setf (eikonal.esclados.utils:name (current-buffer *frame*)) name))))

(defun new-buffer (name)
  (in-frame (lambda ()
              (eikonal.editor.base::show-buffer
               (eikonal.base::make-empty-standard-buffer) *frame*)))
  (name-buffer name))

;;; ---------------------------------------------------------------------------

;; 从干净的一个 frame 开始：START-EIKONAL 会复用已有的 *FRAME*，那样上一次跑剩下的
;; 缓冲区会让标签数对不上。
(when (and *frame* (eq (ignore-errors (eikonal.clim:frame-state *frame*)) :enabled))
  (stop-eikonal *frame*))
(start-eikonal)
;; **编辑区要开出来**：开窗默认只留聊天面板（Trae solo），那时字打给聊天输入框、编辑键
;; 到不了编辑缓冲区（模式表里那条 C-l、com-set-mode 都会红）。这个测试说的是编辑区的事。
(eikonal.editor.base::set-editor-visible *frame* t)
;; **计数器要清零**：同一个镜像里可能已经跑过别的测试（它们也用这两个变量）。
(setf *checks* 0 *failures* 0)
(sleep 2)

(name-buffer "one")
(new-buffer "two")
(new-buffer "three")

(defparameter *one* (in-frame (lambda ()
                                (find "one" (eikonal.esclados.frame:buffers *frame*)
                                      :key #'eikonal.esclados.utils:name :test #'string=))))
(defparameter *three* (current-buffer *frame*))
(defparameter *tabs* (tabs))
(format t "~&@@@ 标签：~s~%" *tabs*)

;;; ---------------------------------------------------------------------------
;;; 1. 没有模式：老行为
;;; ---------------------------------------------------------------------------

(check "没有模式的缓冲区按键仍查 fundamental-table"
       (eq (view-command-table)
           (eikonal.clim:find-command-table 'eikonal.editor.fundamental-view:fundamental-table))
       (format nil "~a" (view-command-table)))
(check "没有模式的缓冲区拿到的是默认的纯文本视图"
       (typep (syntax-view) 'eikonal.syntax.fundamental:view)
       (format nil "~a" (type-of (syntax-view))))
(check "没有模式时 C-l 不插记号"
       (let ((push-key-result
               (progn (push-key #\l eikonal.clim:+control-key+ *frame*)
                      (sleep 1)
                      (search "TEST-MODE-KEY" (buffer-text)))))
         (null push-key-result))
       (format nil "缓冲区里有 TEST-MODE-KEY 吗：~a"
               (and (search "TEST-MODE-KEY" (buffer-text)) t)))

;;; ---------------------------------------------------------------------------
;;; 2. 编辑器变量
;;; ---------------------------------------------------------------------------

(check "四级查找之一：都没有就给调用方给的默认值"
       (eq (eikonal.base:editor-variable *three* 'test-mode-nothing :fallback) :fallback))

(setf (eikonal.base:global-editor-variable 'test-mode-global) 8)
(check "四级查找之二：模式没有的变量落回全局表"
       (eql (eikonal.base:editor-variable *three* 'test-mode-global) 8))

(set-mode *three* test-mode)
(check "四级查找之三：模式给的默认值"
       (eql (eikonal.base:editor-variable *three* 'test-mode-indent) 4)
       (format nil "~a" (eikonal.base:editor-variable *three* 'test-mode-indent)))

(setf (eikonal.base:editor-variable *three* 'test-mode-indent) 2)
(check "四级查找之四：缓冲区自己的值压过模式的默认值"
       (and (eql (eikonal.base:editor-variable *three* 'test-mode-indent) 2)
            (eql (eikonal.base:mode-variable test-mode 'test-mode-indent) 4)))

(check "模式变量沿父子链继承（子模式没给的那个从父模式来）"
       (and (eql (eikonal.base:mode-variable test-child-mode 'test-mode-indent) 4)
            (equal (eikonal.base:mode-variable test-child-mode 'test-mode-name) "child")
            (equal (eikonal.base:mode-variable test-mode 'test-mode-name) "parent")))

(check "find-mode 认符号也认字符串（不分大小写）"
       (and (eq (eikonal.base:find-mode 'test-mode) test-mode)
            (eq (eikonal.base:find-mode "TEST-MODE") test-mode)
            (eq (eikonal.base:find-mode "test-child-mode") test-child-mode)
            (null (eikonal.base:find-mode "没有这个模式"))))
(check "all-modes 里有刚定义的两个"
       (and (member test-mode (eikonal.base:all-modes))
            (member test-child-mode (eikonal.base:all-modes))))

;;; ---------------------------------------------------------------------------
;;; 3. 切模式换视图（显示着的缓冲区）
;;; ---------------------------------------------------------------------------

(check "切模式之后窗格上是模式给的视图"
       (typep (syntax-view) 'test-mode-view)
       (format nil "~a" (type-of (syntax-view))))
(check "切模式之后按键查模式自己的表"
       (eq (view-command-table) (eikonal.clim:find-command-table 'test-mode-table))
       (format nil "~a" (view-command-table)))
(check "切模式不改标签列表（个数与顺序都不变）"
       (equal (tabs) *tabs*)
       (format nil "~s -> ~s" *tabs* (tabs)))
(check "切模式不改缓冲区自己的编辑器变量"
       (eql (eikonal.base:editor-variable *three* 'test-mode-indent) 2))

;;; 真按键：模式表里的 C-l 绑定应当被执行
(push-key #\l eikonal.clim:+control-key+ *frame*)
(sleep 1)
(check "模式表里的 C-l 绑定真的被执行（缓冲区里出现记号）"
       (and (search "TEST-MODE-KEY" (buffer-text)) t)
       (format nil "~s" (buffer-text)))

;;; ---------------------------------------------------------------------------
;;; 4. 切模式换视图（没显示在任何窗格里的缓冲区）
;;; ---------------------------------------------------------------------------

(defparameter *tabs-before-hidden* (tabs))
(set-mode *one* test-mode)
(check "给没显示的缓冲区切模式：标签数不变"
       (= (length (tabs)) (length *tabs-before-hidden*))
       (format nil "~s -> ~s" *tabs-before-hidden* (tabs)))
(check "…标签顺序不变"
       (equal (tabs) *tabs-before-hidden*)
       (format nil "~s -> ~s" *tabs-before-hidden* (tabs)))
(check "…它那个没挂窗格的视图也换成了模式给的视图"
       (typep (in-frame (lambda () (eikonal.editor.base::hidden-view-of *one* *frame*)))
              'test-mode-view)
       (format nil "~a" (type-of (in-frame
                                  (lambda () (eikonal.editor.base::hidden-view-of *one* *frame*))))))
(check "…切过去（复用那个视图）时拿到的是新模式"
       (progn (in-frame (lambda () (eikonal.editor.base::show-buffer *one* *frame*)))
              (and (typep (syntax-view) 'test-mode-view)
                   (eq (view-command-table)
                       (eikonal.clim:find-command-table 'test-mode-table))))
       (format nil "~a" (type-of (syntax-view))))

;;; ---------------------------------------------------------------------------
;;; 5. 命令本身：M-x set-mode 走的那条路
;;; ---------------------------------------------------------------------------

(check "set-mode 在当前缓冲区的命令表里可达（M-x 敲得到）"
       (and (eikonal.clim:command-accessible-in-command-table-p
             'eikonal.editor.base::com-set-mode (view-command-table))
            t)
       (format nil "~a" (view-command-table)))

;;; 用命令（不是直接调函数）切到子模式。**先开一个全新的缓冲区**，让「命令打到哪个
;;; 缓冲区」没有歧义：COM-SET-MODE 拿的是 (FRAME:CURRENT-BUFFER)，也就是**当前窗格上
;;; 显示的那个**（见 BUFFER-SWITCH.LISP 的 FRAME:PRESENT-BUFFER），而新开 + SHOW-BUFFER 出来
;;; 的缓冲区正是窗格上显示的那个。（这条以前更容易出错：当时 FRAME:CURRENT-BUFFER 取的是
;;; 标签表里第一个视图的缓冲区，跟窗格显示哪个无关 —— 第 15 节专门盯这一点。）
;;;
;;; 子模式既没给 VIEW-MAKER 也没给 COMMAND-TABLE，两样都得退回默认 —— 也就是
;;; 「只想改几个编辑器变量」的模式仍然能用。所以先给它上父模式（父模式两样都有），
;;; 这样「退回默认」才看得出来。
;;;
;;; 这里直接调命令函数：命令循环执行一条命令就是 (APPLY NAME ARGS)（见 CLIM 的
;;; EXECUTE-FRAME-COMMAND）。**不要改用 EXECUTE-FRAME-COMMAND 从测试线程推**：从别的
;;; 线程调它，命令不会立刻执行 —— 实测它要么在等命令循环的输入上下文（带 presentation
;;; 参数的命令尤其如此），要么进了这个顶层循环根本不取的那个命令队列。
(new-buffer "four")
(defparameter *four* (current-buffer *frame*))
(set-mode *four* test-mode)
(check "先给新缓冲区上父模式（有 view-maker）：窗格上是模式给的视图"
       (typep (syntax-view) 'test-mode-view)
       (format nil "~a" (type-of (syntax-view))))

(in-frame (lambda ()
            (eikonal.editor.base::com-set-mode test-child-mode)))
(sleep 1)
(check "com-set-mode 把当前缓冲区换到了子模式"
       (eq (eikonal.base:buffer-mode (current-buffer *frame*)) test-child-mode)
       (format nil "~a" (eikonal.base:buffer-mode (current-buffer *frame*))))
(check "…子模式的变量生效（名字是 child，父模式的变量沿链拿到）"
       (and (equal (eikonal.base:editor-variable (current-buffer *frame*)
                                                 'test-mode-name)
                   "child")
            (eql (eikonal.base:editor-variable (current-buffer *frame*)
                                               'test-mode-indent)
                 4)))
(check "…模式没给 view-maker：视图退回默认的纯文本视图"
       (and (typep (syntax-view) 'eikonal.syntax.fundamental:view)
            (not (typep (syntax-view) 'test-mode-view)))
       (format nil "~a" (type-of (syntax-view))))
(check "…模式没给 command-table：按键退回 fundamental-table"
       (eq (view-command-table)
           (eikonal.clim:find-command-table
            'eikonal.editor.fundamental-view:fundamental-table))
       (format nil "~a" (view-command-table)))

;;; ---------------------------------------------------------------------------
;;; 6. 隔离：模式状态在**缓冲区**上，不在任何全局变量里
;;; ---------------------------------------------------------------------------
;;;
;;; 这一节是这一轮详细测试的重点。模式是「定义」（DEFINE-MODE 造一个实例、登记进
;;; *MODES*），缓冲区处于哪个模式是「状态」（缓冲区自己的 %MODE 槽）——所以两个缓冲区
;;; 用同一个模式对象，各自的模式状态和各自的编辑器变量仍然互不影响。

(defun buffer-named (name)
  (in-frame (lambda ()
              (find name (eikonal.esclados.frame:buffers *frame*)
                    :key #'eikonal.esclados.utils:name :test #'string=))))

(defun text-panes-list ()
  "所有文本窗格**对象**，按 (y, x) 排序。"
  (in-frame
   (lambda ()
     (let ((rows '()))
       (eikonal.clim:map-over-sheets
        (lambda (sheet)
          (when (editor-text-pane-p sheet *frame*)
            (multiple-value-bind (x y)
                (eikonal.clim:transform-position
                 (eikonal.clim:sheet-native-transformation sheet) 0 0)
              (push (list (round y) (round x) sheet) rows))))
        (eikonal.clim:frame-top-level-sheet *frame*))
       (mapcar #'third
               (sort rows (lambda (a b)
                            (or (< (first a) (first b))
                                (and (= (first a) (first b))
                                     (< (second a) (second b)))))))))))

(defun pane-view (pane)
  "PANE 上的语法 view。"
  (eikonal.editor.base:eikonal.view (eikonal.clim:stream-default-view pane)))

(defun pane-views ()
  (in-frame (lambda () (mapcar #'pane-view (text-panes-list)))))

(defun pane-buffer (pane)
  (in-frame (lambda ()
              (eikonal.base:buffer (eikonal.base:analyzer (pane-view pane))))))

(defun view-count ()
  "（BASE:VIEWS FRAME）的长度，也就是标签表里有几个视图。"
  (in-frame (lambda () (length (eikonal.base:views *frame*)))))

(defun analyzer-size (view)
  "VIEW 的分析器实测出来的 (宽 高)。"
  (multiple-value-bind (x1 y1 x2 y2)
      (eikonal.clim:bounding-rectangle* (eikonal.base:analyzer view))
    (declare (ignore x1 y1))
    (list (round x2) (round y2))))

(defun split (direction)
  (in-frame (lambda () (eikonal.editor.base::split-window-in-frame *frame* direction)))
  (sleep 2))

(defun collapse ()
  (in-frame (lambda () (eikonal.editor.base::delete-other-windows-in-frame *frame*)))
  (sleep 2))

(new-buffer "iso-a")
(defparameter *iso-a* (current-buffer *frame*))
(new-buffer "iso-b")
(defparameter *iso-b* (current-buffer *frame*))

(check "新开的两个缓冲区一开始都没有模式"
       (and (null (eikonal.base:buffer-mode *iso-a*))
            (null (eikonal.base:buffer-mode *iso-b*))))

(set-mode *iso-a* test-mode)
(check "给 iso-a 上模式：只有 iso-a 是 test-mode"
       (eq (eikonal.base:buffer-mode *iso-a*) test-mode))
(check "…同一时刻 iso-b 仍然没有模式"
       (null (eikonal.base:buffer-mode *iso-b*))
       (format nil "~a" (eikonal.base:buffer-mode *iso-b*)))
(check "…前面那几个缓冲区的模式一个都没被碰"
       (and (eq (eikonal.base:buffer-mode *one*) test-mode)
            (eq (eikonal.base:buffer-mode *three*) test-mode)
            (eq (eikonal.base:buffer-mode *four*) test-child-mode)
            (null (eikonal.base:buffer-mode (buffer-named "two")))))

(set-mode *iso-b* test-mode)
(check "给 iso-b 也上 test-mode：两个缓冲区各记各的，但用的是**同一个模式对象**"
       (and (eq (eikonal.base:buffer-mode *iso-a*) test-mode)
            (eq (eikonal.base:buffer-mode *iso-b*) test-mode)
            (eq (eikonal.base:buffer-mode *iso-a*)
                (eikonal.base:buffer-mode *three*))))

;;; ---------------------------------------------------------------------------
;;; 7. 每个缓冲区的编辑器变量互不影响
;;; ---------------------------------------------------------------------------

(setf (eikonal.base:editor-variable *iso-a* 'test-mode-indent) 9)
(check "iso-a 自己设的变量只影响 iso-a（iso-b 仍拿模式给的 4）"
       (and (eql (eikonal.base:editor-variable *iso-a* 'test-mode-indent) 9)
            (eql (eikonal.base:editor-variable *iso-b* 'test-mode-indent) 4))
       (format nil "iso-a=~a iso-b=~a"
               (eikonal.base:editor-variable *iso-a* 'test-mode-indent)
               (eikonal.base:editor-variable *iso-b* 'test-mode-indent)))
(check "…也不影响早先设过的 three（它自己的 2 还在）"
       (eql (eikonal.base:editor-variable *three* 'test-mode-indent) 2))
(check "…模式对象本身没被改（test-mode 给的默认值还是 4）"
       (eql (eikonal.base:mode-variable test-mode 'test-mode-indent) 4))

;;; ---------------------------------------------------------------------------
;;; 8. 同一个缓冲区两个窗格（分区）时切模式
;;; ---------------------------------------------------------------------------

(in-frame (lambda () (eikonal.editor.base::show-buffer *iso-a* *frame*)))
(sleep 1)
;; 给它一点内容：下面要断言新视图「真的在窗格上布局过」，空缓冲区量出来的宽可能是 0。
(in-frame (lambda () (eikonal.editor.base:insert-document *iso-a* (list "iso-a-text"))))
(sleep 1)
(defparameter *iso-a-text* (buffer-text))
(defparameter *iso-a-view-single* (in-frame (lambda () (syntax-view))))

(split :horizontal)
(check "左右分之后有两块文本窗格"
       (= 2 (length (text-panes-list)))
       (format nil "~a 块" (length (text-panes-list))))
(check "…两块显示的是同一个缓冲区"
       (let ((bs (mapcar #'pane-buffer (text-panes-list))))
         (and (= 2 (length bs)) (eq (first bs) (second bs)) (eq (first bs) *iso-a*)))
       (format nil "~s" (mapcar #'eikonal.esclados.utils:name
                                (mapcar #'pane-buffer (text-panes-list)))))
(check "…两块上的视图都是模式给的"
       (every (lambda (v) (typep v 'test-mode-view)) (pane-views))
       (format nil "~s" (mapcar #'type-of (pane-views))))
(check "…两块各有一个视图实例，不共用"
       (= 2 (length (remove-duplicates (pane-views) :test #'eq))))
(check "…分区新造的那块不是原来那块视图"
       (let ((views (pane-views)))
         (and (member *iso-a-view-single* views :test #'eq)
              (= 2 (length views)))))

(defparameter *views-before-switch* (view-count))
(set-mode *iso-a* test-child-mode)
(check "给这个缓冲区切模式：两块窗格上的视图**都**换成新的（子模式没 view-maker，退回默认）"
       (and (= 2 (length (pane-views)))
            (every (lambda (v) (not (typep v 'test-mode-view))) (pane-views)))
       (format nil "~s" (mapcar #'type-of (pane-views))))
(check "…两块仍是两个不同的视图实例"
       (= 2 (length (remove-duplicates (pane-views) :test #'eq))))
(check "…窗格还是两块（切模式不拆窗格）"
       (= 2 (length (text-panes-list))))
(check "…标签表没长（切模式不往里面塞多余视图）"
       (= (view-count) *views-before-switch*)
       (format nil "~a -> ~a" *views-before-switch* (view-count)))

;;; ---------------------------------------------------------------------------
;;; 9. 分区里两块显示**不同**缓冲区：各按自己缓冲区的模式查表，切一个不动另一个
;;; ---------------------------------------------------------------------------

(set-mode *iso-a* test-mode)
(set-mode *iso-b* test-child-mode)
(let ((panes (text-panes-list)))
  (in-frame (lambda () (eikonal.editor.base::show-buffer *iso-b* *frame* (second panes)))))
(sleep 1)
(check "右块换成 iso-b、左块还是 iso-a"
       (let ((bs (mapcar #'pane-buffer (text-panes-list))))
         (and (eq (first bs) *iso-a*) (eq (second bs) *iso-b*)))
       (format nil "~s" (mapcar #'eikonal.esclados.utils:name
                                (mapcar #'pane-buffer (text-panes-list)))))
(check "…两块各按**自己缓冲区**的模式查表（左 test-mode-table、右 fundamental-table）"
       (let ((tables (in-frame
                      (lambda ()
                        (mapcar (lambda (p) (eikonal.editor.base:command-table (pane-view p)))
                                (text-panes-list))))))
         (and (eq (first tables) (eikonal.clim:find-command-table 'test-mode-table))
              (eq (second tables)
                  (eikonal.clim:find-command-table
                   'eikonal.editor.fundamental-view:fundamental-table))))
       (format nil "~s" (in-frame
                        (lambda ()
                          (mapcar (lambda (p) (eikonal.editor.base:command-table (pane-view p)))
                                  (text-panes-list))))))

(defparameter *right-view-before* (pane-view (second (text-panes-list))))
(defparameter *left-view-before* (pane-view (first (text-panes-list))))
(set-mode *iso-a* test-child-mode)
(check "切左块缓冲区的模式：左块的视图换掉了"
       (not (eq (pane-view (first (text-panes-list))) *left-view-before*)))
(check "…右块上那个视图对象**没被换掉**（另一个缓冲区的模式不受影响）"
       (eq (pane-view (second (text-panes-list))) *right-view-before*))
(check "…右块显示的缓冲区还是 iso-b"
       (eq (pane-buffer (second (text-panes-list))) *iso-b*))

(collapse)

;;; ---------------------------------------------------------------------------
;;; 10. 切回「没有模式」：视图、命令表、按键全回到老行为
;;; ---------------------------------------------------------------------------

(set-mode *iso-b* test-mode)
(in-frame (lambda () (eikonal.editor.base::show-buffer *iso-b* *frame*)))
(sleep 1)
(push-key #\l eikonal.clim:+control-key+ *frame*)
(sleep 1)
(check "iso-b 在 test-mode：C-l 插记号"
       (and (search "TEST-MODE-KEY" (buffer-text)) t)
       (format nil "~s" (buffer-text)))
(defparameter *iso-b-text* (buffer-text))

(set-mode *iso-b* nil)
(check "模式设成 NIL：视图退回默认的纯文本视图"
       (and (typep (syntax-view) 'eikonal.syntax.fundamental:view)
            (not (typep (syntax-view) 'test-mode-view)))
       (format nil "~a" (type-of (syntax-view))))
(check "…buffer-mode 是 NIL"
       (null (eikonal.base:buffer-mode *iso-b*)))
(check "…按键退回 fundamental-table"
       (eq (view-command-table)
           (eikonal.clim:find-command-table
            'eikonal.editor.fundamental-view:fundamental-table))
       (format nil "~a" (view-command-table)))
(check "…模式给的变量默认值也没了（落回调用方给的默认值）"
       (eq (eikonal.base:editor-variable *iso-b* 'test-mode-indent :none) :none)
       (format nil "~a" (eikonal.base:editor-variable *iso-b* 'test-mode-indent :none)))
(push-key #\l eikonal.clim:+control-key+ *frame*)
(sleep 1)
(check "…C-l 不再插记号（模式那张表真的不在用了）"
       (equal (buffer-text) *iso-b-text*)
       (format nil "~s -> ~s" *iso-b-text* (buffer-text)))

;;; ---------------------------------------------------------------------------
;;; 11. 幂等：连着切两次同一个模式；视图表不泄漏
;;; ---------------------------------------------------------------------------

(set-mode *iso-b* test-mode)
(defparameter *tabs-before-idem* (tabs))
(defparameter *views-before-idem* (view-count))
(set-mode *iso-b* test-mode)
(set-mode *iso-b* test-mode)
(check "连着切三次同一个模式：标签列表不变"
       (equal (tabs) *tabs-before-idem*)
       (format nil "~s -> ~s" *tabs-before-idem* (tabs)))
(check "…视图表没长（切模式不往标签表里塞多余视图）"
       (= (view-count) *views-before-idem*)
       (format nil "~a -> ~a" *views-before-idem* (view-count)))
(check "…窗格上还是模式给的视图"
       (typep (syntax-view) 'test-mode-view)
       (format nil "~a" (type-of (syntax-view))))

;;; ---------------------------------------------------------------------------
;;; 12. 模式的父链：变量沿链继承，命令表与视图工厂**不**继承
;;; ---------------------------------------------------------------------------

(eikonal.base:define-mode test-grandchild-mode
    (:description "Test grandchild mode"
     :parent test-child-mode
     :variables ((test-mode-grand 7))))
(check "多级父链：变量从祖父模式沿链拿到（缩进 4 来自 test-mode）"
       (and (eql (eikonal.base:mode-variable test-grandchild-mode 'test-mode-indent) 4)
            (equal (eikonal.base:mode-variable test-grandchild-mode 'test-mode-name) "child")
            (eql (eikonal.base:mode-variable test-grandchild-mode 'test-mode-grand) 7)))
(check "命令表**不**沿父链继承：子模式没给就是 NIL（不是父模式那张表）"
       (and (null (eikonal.base:mode-command-table test-child-mode))
            (eq (eikonal.base:mode-command-table test-mode) 'test-mode-table)))
(check "视图工厂同样不继承：子模式没给就是 NIL"
       (and (null (eikonal.base:mode-view-maker test-child-mode))
            (functionp (eikonal.base:mode-view-maker test-mode))))

;;; ---------------------------------------------------------------------------
;;; 13. 缓冲区内容与光标：切模式不动它们
;;; ---------------------------------------------------------------------------

(in-frame (lambda () (eikonal.editor.base::show-buffer *iso-a* *frame*)))
(sleep 1)
(defparameter *iso-a-text-before* (buffer-text))
(defparameter *iso-a-column-before* (buffer-cursor-column *frame*))
(set-mode *iso-a* test-mode)
(set-mode *iso-a* test-child-mode)
(set-mode *iso-a* test-mode)
(check "切了几轮模式之后缓冲区内容一字不差"
       (equal (buffer-text) *iso-a-text-before*)
       (format nil "~s -> ~s" *iso-a-text-before* (buffer-text)))
(check "…光标列也没变"
       (eql (buffer-cursor-column *frame*) *iso-a-column-before*)
       (format nil "~a -> ~a" *iso-a-column-before* (buffer-cursor-column *frame*)))

;;; ---------------------------------------------------------------------------
;;; 14. 新视图是真的挂在窗格上、真的布局过（不是个没人用的死对象）
;;; ---------------------------------------------------------------------------

(check "切模式后窗格上那个新视图的分析器量出了非零宽高（真的在窗格上布局过）"
       (let ((size (in-frame (lambda () (analyzer-size (syntax-view))))))
         (and (plusp (first size)) (plusp (second size))))
       (format nil "~s" (in-frame (lambda () (analyzer-size (syntax-view))))))
(check "…那个分析器认的缓冲区就是切模式的那个缓冲区"
       (eq (in-frame (lambda ()
                       (eikonal.base:buffer
                        (eikonal.base:analyzer (syntax-view)))))
           *iso-a*))

;;; ---------------------------------------------------------------------------
;;; 15. M-X Set mode 作用于**窗格上显示的那个**缓冲区
;;; ---------------------------------------------------------------------------
;;;
;;; COM-SET-MODE 拿的是 (FRAME:CURRENT-BUFFER)。它原来是 ESCLADOS 的默认方法 ——
;;; (FIRST (BUFFERS FRAME))，也就是 (BASE:VIEWS FRAME) 里第一个视图的缓冲区，跟
;;; 「窗格上显示哪个」没关系；而点标签、SHOW-BUFFER 换视图**都不动视图表顺序**（复用
;;; 该缓冲区已有的隐藏视图，而 ATTACH-VIEW 对已在表里的视图不再 PUSH），于是命令会作用
;;; 到一个你根本没在看的缓冲区上。
;;;
;;; 上面第 5 节之所以没抓到它：那里**新开**了一个缓冲区，新视图必被推到表头，于是
;;; 「表头那个」和「窗格上那个」恰好重合 —— 旧行为也对。这一节故意让窗格显示一个
;;; **不在表头**的缓冲区，并先断言这一点，旧行为下就会红。
(defparameter *leftmost-buffer*
  (first (in-frame (lambda () (eikonal.esclados.frame:buffers *frame*)))))
(defparameter *target-buffer*
  (second (in-frame (lambda () (eikonal.esclados.frame:buffers *frame*)))))

;; 先显示最左那个（可能已经是当前的，那就不动），再显示 TARGET：TARGET 用的是它自己
;; 那个没挂窗格的视图，所以标签顺序不变，最左那个也还是它。
(in-frame (lambda () (eikonal.editor.base::show-buffer *leftmost-buffer* *frame*)))
(sleep 1)
(in-frame (lambda () (eikonal.editor.base::show-buffer *target-buffer* *frame*)))
(sleep 1)
(check "前提：窗格上现在显示的是 TARGET，而不是标签表里最左那个"
       (and (not (eq *leftmost-buffer* *target-buffer*))
            (eq (in-frame (lambda () (current-buffer *frame*))) *target-buffer*))
       (format nil "窗格显示 ~a，最左 ~a"
               (eikonal.esclados.utils:name (in-frame (lambda () (current-buffer *frame*))))
               (eikonal.esclados.utils:name (in-frame
                                             (lambda ()
                                               (first (eikonal.esclados.frame:buffers
                                                       *frame*)))))))

(set-mode *target-buffer* nil)
;; 最左那个也先设成「没有模式」：这样「命令有没有打错缓冲区」才看得出来 —— 它本来就
;; 是 TEST-MODE 的话，旧行为把它再设一遍 TEST-MODE 也看不出差别。
(set-mode *leftmost-buffer* nil)
(defparameter *leftmost-mode-before* (eikonal.base:buffer-mode *leftmost-buffer*))
(in-frame (lambda () (eikonal.editor.base::com-set-mode test-mode)))
(sleep 1)
(check "com-set-mode 改的是窗格上显示的那个缓冲区"
       (eq (eikonal.base:buffer-mode *target-buffer*) test-mode)
       (format nil "窗格上那个（~a）= ~a"
               (eikonal.esclados.utils:name *target-buffer*)
               (eikonal.base:buffer-mode *target-buffer*)))
(check "…标签表里最左那个缓冲区的模式**没被碰**"
       (eq (eikonal.base:buffer-mode *leftmost-buffer*) *leftmost-mode-before*)
       (format nil "最左那个（~a）= ~a，原先是 ~a"
               (eikonal.esclados.utils:name *leftmost-buffer*)
               (eikonal.base:buffer-mode *leftmost-buffer*)
               *leftmost-mode-before*))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%"
        (- *checks* *failures*) *failures*)
(finish-output)
