;;; test-split-layout.lisp — 窗口分区（分/合）的摆放测试
;;;
;;;   ./repl-eval.sh test-split-layout.lisp
;;;
;;; 盯的是这一条不变量：**不管怎么分、怎么合，文本区都待在窗口最上面那一块**，
;;; 也就是顶部那条标签栏之下（它已经去掉，现在就是窗口上缘）、info 之上，而且每块
;;; 文本的左边缘和宽度都一样。
;;;
;;; 背景（会话 9 修的 bug）：换方向分区时新造的外层 rack 被 `SHEET-ADOPT-CHILD`
;;; 排到了父的孩子列表一端，而 frame 的 `VERTICALLY` 是**按孩子顺序**摆的 ✗ ——
;;; 整块文本区于是被摆到 info / minibuffer 下面（实测 rel y=150 而不是 54，正好多
;;; 96 像素），下面那块还盖住了 info ✗。收成一块之后同样错 ✗。见 WINDOWS.LISP 的
;;; REPLACE-CHILD。
;;;
;;; 断言全部**相对单块的基线**写（不写死像素）：字号一变，mode line 的高度跟着变，
;;; 写死的话这个测试会跟着字号一起坏掉。
;;;
;;; **菜单栏基线**：菜单栏已在 2026-10-22 换成 AI 状态栏，frame 是 `(:menu-bar nil)`；
;;; 2026-10-25 又删掉了 buffer-switch.lisp 里残留的菜单表/刷新。这里只按文本区 + info +
;;; minibuffer 量基线，不要再把 29 像素的菜单栏算进去。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun in-frame (thunk) (on-frame-result thunk *frame*))

(defun text-panes ()
  "每块文本窗格在**窗口坐标**里的 (x y 宽 高)，按 y 再按 x 排序。"
  (in-frame
   (lambda ()
     (let ((rows '()))
       (eikonal.clim:map-over-sheets
        (lambda (sheet)
          (when (editor-text-pane-p sheet *frame*)
            (multiple-value-bind (x y)
                (eikonal.clim:transform-position
                 (eikonal.clim:sheet-native-transformation sheet) 0 0)
              (push (list (round x) (round y)
                          (round (eikonal.clim:bounding-rectangle-width sheet))
                          (round (eikonal.clim:bounding-rectangle-height sheet)))
                    rows))))
        (eikonal.clim:frame-top-level-sheet *frame*))
       (sort rows (lambda (a b)
                    (or (< (second a) (second b))
                        (and (= (second a) (second b))
                             (< (first a) (first b))))))))))

(defun split (direction)
  (in-frame (lambda () (eikonal.editor.base::split-window-in-frame *frame* direction)))
  (sleep 2))

(defun collapse ()
  (in-frame (lambda () (eikonal.editor.base::delete-other-windows-in-frame *frame*)))
  (sleep 2))

;;; 干净重来：分区会把窗格树改得越来越深，接着上一次的树跑出来的数字没法比。
(when (and *frame* (eq (ignore-errors (eikonal.clim:frame-state *frame*)) :enabled))
  (stop-eikonal *frame*))
(start-eikonal)
;; **编辑区要开出来再量**：开窗默认只留聊天面板（Trae solo），那时编辑区被摆在窗口右缘
;; 之外、文字一块是**隐着**的（宽 0），量出来的几何不是这个测试要说的事。这里显式开出来。
(eikonal.editor.base::set-editor-visible *frame* t)
(sleep 2)

;; **计数器要清零**：同一个镜像里可能已经跑过别的测试（它们也用这两个变量）✗ ——
;; 不清的话这里报出来的失败数会把上一次的算进去（实测：本次 0 失败，却报「失败数 = 1」✗）。
(setf *checks* 0 *failures* 0)

;;; 一块窗格该在的地方：和基线同 x、同宽，且**整块**落在基线那块地之内。
(defun inside-baseline-p (pane bx by bw bh)
  (and (= (first pane) bx)
       (= (third pane) bw)
       (<= by (second pane))
       (<= (+ (second pane) (fourth pane)) (+ by bh))))

(let* ((base (text-panes))
       (bx (first (first base))) (by (second (first base)))
       (bw (third (first base))) (bh (fourth (first base))))
  (format t "~&@@@ 基线（单块）x=~a y=~a 宽=~a 高=~a~%" bx by bw bh)
  (check "单块：只有一块文本窗格" (= (length base) 1)
         (format nil "~s" base))

  ;; ---- 左右分 ----
  (split :horizontal)
  (let ((panes (text-panes)))
    (format t "~&@@@ 左右分 ~s~%" panes)
    (check "左右分：两块" (= (length panes) 2) (format nil "~s" panes))
    (check "左右分：两块都在基线那一行（y 不变）"
           (every (lambda (p) (= (second p) by)) panes))
    (check "左右分：两块等高，且和基线一样高"
           (every (lambda (p) (= (fourth p) bh)) panes))
    (check "左右分：两块并排、不重叠"
           (and (< (first (first panes)) (first (second panes)))
                (<= (+ (first (first panes)) (third (first panes)))
                    (first (second panes))))))

  (collapse)
  (let ((panes (text-panes)))
    (format t "~&@@@ 左右分收成一块 ~s~%" panes)
    (check "左右分之后收成一块：回到基线" (equal panes base)
           (format nil "~s vs ~s" panes base)))

  ;; ---- 上下分（这一条是会话 9 修的 bug） ----
  (split :vertical)
  (let ((panes (text-panes)))
    (format t "~&@@@ 上下分 ~s~%" panes)
    (check "上下分：两块" (= (length panes) 2) (format nil "~s" panes))
    (check "上下分：上面那块就在基线的位置（没被摆到 info 下面）"
           (= (second (first panes)) by)
           (format nil "y=~a 应当是 ~a" (second (first panes)) by))
    (check "上下分：两块左边缘和基线一致（各自有自己的 gutter）"
           (every (lambda (p) (= (first p) bx)) panes)
           (format nil "~s" panes))
    ;; **宽度保留 4 像素容差**：以前 `LAYOUT-FRAME-WITH-CURRENT-SIZE` 用「先按
    ;; (1+ 宽) 排一次」逼重排，逻辑宽会漂 2 像素（1600 → 1602，窗格 1578 而不是
    ;; 1576）。那个手法已在 2026-10-26 移除（同尺寸直接 layout-frame），现在应当
    ;; 精确相等；容差留着当观测余量，不在这条测试里把宽度钉死。
    (check "上下分：两块宽度和基线一致（容差 4 像素）"
           (every (lambda (p) (<= (abs (- (third p) bw)) 4)) panes)
           (format nil "~s vs 基线宽 ~a" panes bw))
    (check "上下分：下面那块在上一块之下，不重叠"
           (<= (+ (second (first panes)) (fourth (first panes)))
               (second (second panes))))
    (check "上下分：整块文本区没有溢出基线那块地（不盖住 info）"
           (<= (+ (second (second panes)) (fourth (second panes))) (+ by bh))
           (format nil "底边 ~a，基线底边 ~a"
                   (+ (second (second panes)) (fourth (second panes))) (+ by bh)))
    (check "上下分：两块高度接近等分"
           (<= (abs (- (fourth (first panes)) (fourth (second panes)))) 8)))

  (collapse)
  (let ((panes (text-panes)))
    (format t "~&@@@ 上下分收成一块 ~s~%" panes)
    (check "上下分之后收成一块：回到基线" (equal panes base)
           (format nil "~s vs ~s" panes base)))

  ;; ---- 混合：上下分之后再左右分（换方向的第二条路，会长出嵌套 rack） ----
  (split :vertical)
  (split :horizontal)
  (let ((panes (text-panes)))
    (format t "~&@@@ 上下分再左右分 ~s~%" panes)
    (check "上下分再左右分：三块" (= (length panes) 3) (format nil "~s" panes))
    (check "上下分再左右分：最上面那块仍在基线的 y"
           (= (second (first panes)) by))
    (check "上下分再左右分：每块都落在基线那块地之内（没有跑到 info 下面）"
           (every (lambda (p) (and (<= by (second p))
                                   (<= (+ (second p) (fourth p)) (+ by bh))))
                  panes)
           (format nil "~s" panes)))

  (collapse)
  (let ((panes (text-panes)))
    (format t "~&@@@ 混合之后收成一块 ~s~%" panes)
    (check "混合之后收成一块：一块，且整块落在基线那块地之内"
           (and (= (length panes) 1)
                (inside-baseline-p (first panes) bx by bw bh))
           (format nil "~s vs 基线 ~s" panes base))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%" *checks* *failures*)
(format t "~&@@@DONE~%")
(finish-output)
