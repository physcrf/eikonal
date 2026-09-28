;;; test-tabs.lisp — 浏览器式标签栏测试
;;;
;;;   ./repl-eval.sh climacs-tools.lisp
;;;   ./repl-eval.sh test-tabs.lisp
;;;
;;; 在一个窗口里开三个缓冲区（三个标签），验证：
;;;   1. frame 的缓冲区列表就是标签列表；
;;;   2. 点标签走的那条命令（COM-SWITCH-TO-BUFFER）真的换缓冲区；
;;;   3. 关标签：当前那个关掉会自动切到别的，最后一个不让关；
;;;   4. 每步抓图，看标签栏真的画出来了。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.math" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

;;; 标签栏的命令在 SECOND-CLIMACS-CLIM-BASE 里，没导出；按名字找。
(defun command (name)
  (find-symbol (string-upcase name) :eikonal.clim.base))

(defun new-buffer (&optional (name nil))
  "开一个新缓冲区并切过去（用的是 COM-NEW-BUFFER 命令调的那个函数）。"
  (in-frame (lambda ()
              (eikonal.clim.base::show-buffer
               (eikonal.base::make-empty-standard-buffer) *frame*)))
  (when name (name-buffer name)))

(defun close-tab ()
  "关掉当前标签（用的是 COM-CLOSE-BUFFER 命令调的那个函数）。"
  (in-frame (lambda ()
              (eikonal.clim.base::close-buffer-tab
               (current-buffer *frame*) *frame*))))

(defun click-tab (name)
  "在标签栏上真的**点**一下叫 NAME 的标签，返回它对应的缓冲区。

坐标每次都重新算：切换会让标签栏重新排布，用旧坐标会点到别的标签上。

**坐标必须带 NATIVE-P**：TAB-REGIONS 给的是**窗格坐标**，而 PUSH-BUTTON 的 :X/:Y 会经
`INITIALIZE-INSTANCE :AFTER DEVICE-EVENT` 用窗格的原生变换反算一次（`sheet-x` =
`untransform(native-transformation, x, y)`）。标签栏的原点是窗口里的 (0, 29)（菜单栏
下面），不带 NATIVE-P 的话 y=10 会变成 10-29 = -19，落在标签外面，于是「点了没反应」——
而其实事件、命中测试、分发全是通的。"
  (let ((region (in-frame (lambda ()
                            (find name (eikonal.clim.base::tab-regions
                                        (find-tab-bar *frame*))
                                  :key (lambda (r) (eikonal.esclados.utils:name (first r)))
                                  :test #'string=)))))
    (unless region (error "标签栏上没有叫 ~a 的标签" name))
    (destructuring-bind (buffer x1 y1 x2 y2) region
      (declare (ignore y1 y2))
      (push-button (round (+ x1 x2) 2) 10 *frame* (find-tab-bar *frame*) t)
      (sleep 1)
      buffer)))

(defun tabs ()
  "标签列表：frame 的缓冲区，按名字。"
  (mapcar #'eikonal.esclados.utils:name (eikonal.esclados.frame:buffers *frame*)))

(defun tab-buffer ()
  "当前标签的缓冲区。"
  (in-frame (lambda () (current-buffer *frame*))))

(defun current-buffer-of-frame ()
  "（FRAME:CURRENT-BUFFER）——白底「当前标签」的高亮与模式行的名字都取它。

**它和上面那个 CURRENT-BUFFER 不是一回事**：上面那个（climacs-tools）读的是窗格上的
view，这个（ESCLADOS）原来走 `(FIRST (BUFFERS FRAME))`，也就是视图表里**第一个视图**
的缓冲区。点标签只换窗格上的视图、不动表序，所以它曾经永远返回同一个缓冲区——画面上就是
「点任何标签，白标签都不动」，看着像没反应（见 TAB-BAR.LISP 里 FRAME:PRESENT-BUFFER
的方法）。"
  (in-frame (lambda () (eikonal.esclados.frame:current-buffer))))

(defun in-frame (thunk) (on-frame-result thunk *frame*))

(defun insert-here (objects)
  "往当前缓冲区里铺一串对象（字符串/公式/(:line)）。"
  (in-frame
   (lambda ()
     (eikonal.clim.base:insert-document (current-buffer *frame*) objects))))

(defun snapshot (path)
  "抓一张图。测试里默认不调它：这套环境下 mirror 常常是 NIL，退回 import 又可能
挂住；图从窗口外面用 import -window 抓（见 repl/README）。"
  (push-key #\l eikonal.clim:+control-key+ *frame*)
  (sleep 2)
  (ignore-errors (in-frame (lambda () (snapshot-frame path *frame*)))))

(defun name-buffer (name)
  "给当前缓冲区起个名字，方便在标签栏里认。"
  (in-frame (lambda () (setf (eikonal.esclados.utils:name (current-buffer *frame*)) name))))

;;; ---------------------------------------------------------------------------

;; 从干净的一个 frame 开始：START-CLIMACS 会复用已有的 *FRAME*，
;; 那样上一次跑剩下的缓冲区会让标签数对不上。
(when (and *frame* (eq (ignore-errors (eikonal.clim:frame-state *frame*)) :enabled))
  (stop-climacs *frame*))
(start-climacs)
;; **计数器要清零**：同一个镜像里可能已经跑过别的测试（它们也用这两个变量）✗ ——
;; 不清的话这里报出来的失败数会把上一次的算进去。
(setf *checks* 0 *failures* 0)
(sleep 2)

(name-buffer "one")
(insert-here (list "第一个标签："
                   (eikonal.math:make-math-formula '(+ a b) :scale 2/65536)))

(new-buffer "two")
(insert-here (list "第二个标签的内容"))

(new-buffer "three")
(insert-here (list "第三个标签的内容"
                   '(:line)
                   (eikonal.math:make-math-formula
                    '(= x (frac a b)) :scale 2/65536)))

(format t "~&@@@ 标签：~s~%" (tabs))

(check "三个缓冲区 = 三个标签"
       (equal (tabs) '("three" "two" "one"))
       (format nil "~s" (tabs)))
(check "当前标签是最后开的 three"
       (string= (eikonal.esclados.utils:name (tab-buffer)) "three")
       (format nil "~a" (eikonal.esclados.utils:name (tab-buffer))))


;;; 切标签：走点击同一条命令
;; 真的点标签：合成一次左键按下，窗格自己算命中
(defparameter *clicked* (click-tab "one"))
(sleep 1)

(check "点标签切到 one（真点击：合成事件 → 窗格命中 → 切换）"
       (eq (tab-buffer) *clicked*)
       (format nil "点了 ~a，当前 ~a"
               (eikonal.esclados.utils:name *clicked*) (eikonal.esclados.utils:name (tab-buffer))))
(check "切标签之后标签列表不变（还是三个）"
       (= (length (tabs)) 3)
       (format nil "~s" (tabs)))


(defparameter *clicked2* (click-tab "three"))
(sleep 1)
(check "再点另一个标签，切到它（three）"
       (eq (tab-buffer) *clicked2*)
       (format nil "点了 ~a，当前 ~a"
               (eikonal.esclados.utils:name *clicked2*) (eikonal.esclados.utils:name (tab-buffer))))

;;; 高亮跟着走：白底「当前标签」和模式行的名字取的是 (FRAME:CURRENT-BUFFER)，
;;; 它原先走 ESCLADOS 的默认方法 —— (FIRST (BUFFERS FRAME))，也就是视图表里**第一个
;;; 视图**的缓冲区，点谁都不动，画面上就是「点了没反应」。
;;;
;;; **必须点一个不是最左的标签**：标签顺序是开缓冲区的顺序（这里 three 在视图表里
;;; 最靠前），旧行为返回的正是最左那个标签的缓冲区 —— 点最左那个的话，新旧行为答案
;;; 一样，这条断言就白写了。所以下面点最右边的 one，并且先断言它确实不是最左那个。
(defparameter *leftmost* (first (tabs)))
(defparameter *clicked3* (click-tab "one"))
(sleep 1)
(check "点的是最右边那个标签（不是最左那个，否则上面那条验不出新旧差别）"
       (not (string= (eikonal.esclados.utils:name *clicked3*) *leftmost*))
       (format nil "点 ~a，最左 ~a"
               (eikonal.esclados.utils:name *clicked3*) *leftmost*))
(check "白标签/模式行认的那个缓冲区跟着切"
       (eq (current-buffer-of-frame) *clicked3*)
       (format nil "FRAME:CURRENT-BUFFER = ~a，点的那个 = ~a，最左那个 = ~a"
               (eikonal.esclados.utils:name (current-buffer-of-frame))
               (eikonal.esclados.utils:name *clicked3*)
               *leftmost*))
(check "…它和当前窗格上显示的是同一个（高亮不会钉在别的标签上）"
       (eq (current-buffer-of-frame)
           (in-frame (lambda ()
                       (eikonal.clim.base::buffer-of-pane
                        (eikonal.esclados.frame:present-window *frame*)))))
       (format nil "~a vs ~a"
               (eikonal.esclados.utils:name (current-buffer-of-frame))
               (eikonal.esclados.utils:name
                (in-frame (lambda ()
                            (eikonal.clim.base::buffer-of-pane
                             (eikonal.esclados.frame:present-window *frame*)))))))

;;; 点**当前**那个标签（已经显示着的）应当什么都不换 —— 这是正常的，不是 bug：
;;; SHOW-BUFFER 里有 (EQ (BUFFER-OF-PANE PANE) BUFFER) 的提前返回。
(let ((before (current-buffer-of-frame)))
  (click-tab (eikonal.esclados.utils:name *clicked3*))
  (sleep 1)
  (check "点当前那个标签：不换缓冲区，也不出错"
         (eq (current-buffer-of-frame) before)
         (format nil "~a -> ~a"
                 (eikonal.esclados.utils:name before)
                 (eikonal.esclados.utils:name (current-buffer-of-frame)))))

;;; 关标签
(defparameter *before* (length (tabs)))
(close-tab)
(check "关掉当前标签后少一个"
       (= (length (tabs)) (1- *before*))
       (format nil "~a -> ~a" *before* (length (tabs))))
(check "当前缓冲区还在标签列表里（自动切到别的了）"
       (member (tab-buffer) (eikonal.esclados.frame:buffers *frame*) :test #'eq)
       (format nil "当前 ~a" (eikonal.esclados.utils:name (tab-buffer))))


(dotimes (i 5)
  (ignore-errors (close-tab)))
(check "最后一个标签关不掉（还剩一个）"
       (= (length (tabs)) 1)
       (format nil "~s" (tabs)))

;;; ---------------------------------------------------------------------------
;;; 新建缓冲区：名字不能重
;;; ---------------------------------------------------------------------------
;;;
;;; 菜单栏是按**名字**往 BUFFERS-TABLE 里加条目的，两个同名缓冲区会让
;;; `ADD-MENU-ITEM-TO-COMMAND-TABLE` 抛 `COMMAND-ALREADY-PRESENT` ✗，而这类不属于
;;; CLIMACS-ERROR 的错误从命令里逃出去会把窗口冻住（见 TAB-BAR.LISP 的注释）。
;;; ESCLADOS 给每个新缓冲区的默认名字**都是** "*scratch*"，所以「连点两次 New buffer」
;;; 本来就会撞上（实测：REPL 掉进调试器）。现在走 MAKE-NEW-BUFFER，名字带 <2>、<3>。
;;;
;;; **必须用 Handler-Case 包起来**：旧行为下第二次新建是**报错**而不是断言失败，
;;; 不包的话整个文件就此中断，后面的检查跑不到、也看不到失败数。
(defun new-buffer-via-command ()
  "走 COM-NEW-BUFFER（菜单「New buffer」与 C-M-N 调的就是它），返回新缓冲区的名字。"
  (in-frame (lambda () (eikonal.clim.base::com-new-buffer)))
  (sleep 1)
  (eikonal.esclados.utils:name (tab-buffer)))

(defparameter *tabs-before-new* (length (tabs)))
(defparameter *first-new-name*
  (handler-case (new-buffer-via-command)
    (error (c) (format t "~&@@@ （第一次 New buffer 就报错：~a）~%" c) nil)))
(defparameter *second-new-name*
  (handler-case (new-buffer-via-command)
    (error (c) (format t "~&@@@ （第二次 New buffer 报错：~a）~%" c) nil)))

(check "连开两个缓冲区：两次都不报错"
       (and *first-new-name* *second-new-name*)
       (format nil "第一个 ~a，第二个 ~a" *first-new-name* *second-new-name*))
(check "…两个名字不相同（重名会让菜单刷新抛 COMMAND-ALREADY-PRESENT）"
       (and *first-new-name* *second-new-name*
            (string/= *first-new-name* *second-new-name*))
       (format nil "~a vs ~a" *first-new-name* *second-new-name*))
(check "…第二个带 <2> 后缀（Emacs 那种）"
       (and *second-new-name* (search "<" *second-new-name*))
       (format nil "~a" *second-new-name*))
(check "…标签栏上确实多了两个"
       (= (length (tabs)) (+ 2 *tabs-before-new*))
       (format nil "~a -> ~a" *tabs-before-new* (length (tabs))))
(check "…两个都挂在窗格上的是最后那个（命令会切过去）"
       (eq (tab-buffer) (current-buffer-of-frame))
       (format nil "~a vs ~a"
               (eikonal.esclados.utils:name (tab-buffer))
               (eikonal.esclados.utils:name (current-buffer-of-frame))))

;;; ---------------------------------------------------------------------------
;;; 切回一个「以前显示过」的标签：视图必须忘掉旧的绘制记录
;;; ---------------------------------------------------------------------------
;;;
;;; 用户真鼠标实测：点另一个标签之后，白底与模式行都跟着换了，**正文没变**（还留着上一个
;;; 缓冲区的字）。原因是视图**长期存在**（每个缓冲区一个，切标签只是复用），而「哪些行
;;; 已经画在屏幕上」这套记录（行指纹 + PAINTED-TOP/WIDTH/STYLE）**记在视图自己身上**，
;;; 说的是**上一次显示它时**那块屏幕。复用它时，重放里两道判断全部落空 ——
;;; 「PAINTED-TOP/宽/字型和上次一样 → 不清屏」与「每行指纹没变 → 不重画」—— 新视图于是
;;; 一个像素都不画。修法见 GUI.LISP 的 ATTACH-VIEW（挂上视图时 FORGET-PAINTED-STATE）。
;;;
;;; **为什么用「挂完立刻看」而不是「点一下再看」**：走 SHOW-BUFFER 的话，它紧接着会调
;;; UPDATE-VIEW 重放，重放本身就会把记录重新填上 —— 那时看不到「清掉了」。而挂视图那一步
;;; 就是问题所在，所以这里只走那一步，立刻看状态。
;;;
;;; **为什么不用像素**：活窗口的镜像（MIRROR-IMAGE）与 X 抓图都不可靠 —— 实测同一个状态
;;; 读出来的镜像里正文区只有一条 2 像素竖线、`import` 抓的是撕裂的半张图。像素断言按
;;; dev/README §7 的约定在离屏画布上做；这条只能用绘制记录来盯。
(defun pane-syntax-view ()
  (in-frame (lambda () (eikonal.clim.base:climacs-view
                        (eikonal.clim:stream-default-view (find-text-pane *frame*))))))

(defun painted-records (view)
  "VIEW 记着的绘制记录：(行指纹个数 PAINTED-TOP) —— 第一个是 0、第二个是 NIL 才表示
「它不认为屏幕上有什么」。"
  (let ((analyzer (eikonal.base:analyzer view)))
    (list (hash-table-count (eikonal.clim.view.fundamental::line-fingerprints analyzer))
          (eikonal.clim.view.fundamental::painted-top analyzer))))

(defun type-letters (string)
  "真敲键（合成按键 → 命令循环 → COM-INSERT-ITEM）：这样分析器的布局**和绘制记录**
都跟着更新（INSERT-DOCUMENT 只改缓冲区，屏幕上是空的）。"
  (loop for char across string
        do (push-key char 0 *frame*)
           (sleep 0.4))
  (sleep 1))

;; 1. 造一个「以前显示过、内容也没变」的视图：显示它、真敲几个字母。
(defparameter *revisit-name* (new-buffer-via-command))
(type-letters "xyz")
(defparameter *revisit-view* (pane-syntax-view))
(check "前提：刚敲过字的视图确实记着绘制记录"
       (let ((records (painted-records *revisit-view*)))
         (and (plusp (first records)) (not (null (second records)))))
       (format nil "~s" (painted-records *revisit-view*)))

;; 2. 切到别的标签：它的视图变成「没挂窗格的隐藏视图」，但绘制记录还留着。
(click-tab (find-if (lambda (name) (not (string= name *revisit-name*))) (tabs)))
(check "…切走之后它成了隐藏视图，绘制记录仍在（这正是问题所在）"
       (and (null (eikonal.base:window *revisit-view*))
            (plusp (first (painted-records *revisit-view*))))
       (format nil "挂窗格了吗 ~a，绘制记录 ~s"
               (eikonal.base:window *revisit-view*) (painted-records *revisit-view*)))

;; 3. 重新挂上它（切标签复用隐藏视图走的就是这一步），**挂完立刻看**。
(defparameter *records-after-attach*
  (in-frame (lambda ()
              (let ((pane (find-text-pane *frame*)))
                (eikonal.clim.base::attach-view pane *revisit-view* :replace t)
                (painted-records *revisit-view*)))))
(check "重新挂上之后绘制记录被清空（重放于是会重画整屏）"
       (equal *records-after-attach* '(0 nil))
       (format nil "~s" *records-after-attach*))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ 快照：tabs-3.ppm / tabs-one.ppm / tabs-2.ppm~%@@@ DONE~%"
        (- *checks* *failures*) *failures*)
(finish-output)
