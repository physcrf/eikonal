;;; check-composer-corners.lisp --- 输入框卡片的像素环必须是一整圈（2026-12-11）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-composer-corners.lisp
;;;
;;; 用户 2026-12-11：「输入框的四个圆角断了」，缝在弧和直边的接缝处（1–2 像素）。
;;;
;;; `CHAT-DRAW-COMPOSER-DECORATION` 用四条整像素直边 + 四个 Bresenham 弧拼出卡片外圈
;;; 那一圈 1 像素灰边。这里不猜「像不像圆角」，只查**拓扑**：把这一 pass 真正填的
;;; 1×1 设备像素全录下来，看它们是不是**一个八连通分量**。接缝漏一两个像素，环就断成
;;; 两段，分量数 > 1。
;;;
;;; 光看「录到了什么」不够（2026-12-11 的 bug 正是：录下来是一整圈，屏幕上的弧却没了）。
;;; 所以还要**真截帧缓冲**（`FRAME-SCREENSHOT` 的 PPM），按录到的环矩形独立算一遍理想
;;; 外沿（四条直边 + 四个中点圆弧），逐个像素查 3×3 邻域里有没有灰像素：
;;;   修复前：四角各缺 4 个像素（例如 (13 . 768) (12 . 769)），直边一个不缺；
;;;           原因是装饰 pass 的裁剪区只有「这次重绘区域 ∩ 窗格」，环上的 1×1 像素
;;;           矩形在裁剪区边上走了逐像素回退路径，45° 那段整段画不上去。
;;;   修复后（`REPAINT-SHEET :AFTER` 的裁剪区并上整条环）：0 缺。
;;;
;;; 查九项：
;;;   1. 环是一个八连通分量（弧和直边在接缝处共像素）；
;;;   2. 环的最上/最下/最左/最右各有一条完整的直线段（四角都在）；
;;;   3. 四个角各自有 ≥ 半径 个像素（不是退化成方角）；
;;;   4. 真帧缓冲上四条直边连续；5. 真帧缓冲上四个圆角弧连续（接缝不断）。
;;;
;;; 6–7 是「局部重绘后自愈」这一幕：先按设备坐标把四个角的环像素涂白（模拟「上一次
;;; 重绘只画了中间那一条」的历史像素），再只 `REPAINT-SHEET` 卡片中间一条，然后查
;;; 四个角的弧是否整段回来。装饰 pass 只要还按脏区裁剪，角上的弧就补不回来。
;;; 注意：这一场在 40a18a70（裁剪区并上整个环矩形）下**也是绿的** —— 离屏几何里
;;; 「并上环矩形」已经够用，所以它守的是不变量，不是真窗里那条断角的复现（真窗里
;;; 的弧整段没有，原因尚未定位；`REPAINT-SHEET :AFTER` 现在干脆不裁）。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)
(defvar *error* nil)
(defvar *refreshed* nil)
(defvar *strip* nil)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

;;; ---------------------------------------------------------------------------
;;; 在 frame 线程里录下装饰 pass 填的像素
;;; ---------------------------------------------------------------------------

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-composer-corners :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*result* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (composer (eikonal.editor.chat::frame-chat-composer frame))
             (pixels '()))
        (labels ((record (pane x1 y1 x2 y2)
                   (declare (ignore pane))
                   (push (list x1 y1 x2 y2) pixels))
                 (noop (pane)
                   (declare (ignore pane))
                   nil))
          (let ((old-fill (symbol-function
                           'eikonal.editor.chat::chat-fill-device-rect))
                (old-bar (symbol-function
                          'eikonal.editor.chat::chat-draw-composer-task-bar)))
            (unwind-protect
                 (progn
                   (setf (symbol-function 'eikonal.editor.chat::chat-fill-device-rect)
                         #'record
                         (symbol-function 'eikonal.editor.chat::chat-draw-composer-task-bar)
                         #'noop)
                   (eikonal.editor.chat::chat-draw-composer-decoration composer)
                   (setf cl-user::*result*
                         (list :ring (multiple-value-list
                                      (eikonal.editor.chat::chat-composer-ring-device-rect
                                       composer))
                               :radius (and composer
                                            (multiple-value-bind (ol ot orr ob)
                                                (eikonal.editor.chat::chat-composer-ring-device-rect
                                                 composer)
                                              (eikonal.editor.chat::chat-composer-corner-radius
                                               ol ot orr ob)))
                               :pixels (nreverse pixels))))
              (setf (symbol-function 'eikonal.editor.chat::chat-fill-device-rect) old-fill
                    (symbol-function 'eikonal.editor.chat::chat-draw-composer-task-bar)
                    old-bar)))))
    (error (condition) (setf cl-user::*error* condition))))
(define-internal-command (com-probe-composer-refresh :command-table global-table) ()
  (let ((frame eikonal.clim:*application-frame*))
    (eikonal.clim:redisplay-frame-panes frame :force-p t)
    (setf cl-user::*refreshed* t)))

;;; 真窗里用户看到的那一幕：**打一个字只脏输入框中间一条**，四个角不在脏区里。
;;; 装饰 pass 若按脏区裁剪，角上的弧就永远补不回来（用户 2026-12-11 的截图正是
;;; 「直边在、四角各缺一整段弧」）。这里把四个角的环像素先涂白，再只重绘中间一条，
;;; 看环会不会自愈。
(define-internal-command (com-probe-composer-strip :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*refreshed* nil)
  (handler-case
      (let ((frame eikonal.clim:*application-frame*)
            (body (make-string-output-stream)))
        (let ((composer (eikonal.editor.chat::frame-chat-composer frame)))
          (when composer
            (multiple-value-bind (outer-l outer-t outer-r outer-b)
                (eikonal.editor.chat::chat-composer-ring-device-rect composer)
              (let* ((radius (eikonal.editor.chat::chat-composer-corner-radius
                              outer-l outer-t outer-r outer-b))
                     (ink (eikonal.clim:make-rgb-color 1.0 1.0 1.0)))
                (flet ((sheet-x (x)
                         (eikonal.editor.chat::chat-sheet-x-at-device-x composer x))
                       (sheet-y (y)
                         (eikonal.editor.chat::chat-sheet-y-at-device-y composer y)))
                  (eikonal.clim:with-sheet-medium (medium composer)
                    (dolist (corner (list (cons outer-l outer-t)
                                          (cons (- outer-r radius 1) outer-t)
                                          (cons outer-l (- outer-b radius 1))
                                          (cons (- outer-r radius 1) (- outer-b radius 1))))
                      (eikonal.clim:draw-rectangle*
                       medium
                       (sheet-x (car corner)) (sheet-y (cdr corner))
                       (sheet-x (+ (car corner) radius 1))
                       (sheet-y (+ (cdr corner) radius 1))
                       :filled t :ink ink)))
                  (format body "~&@@@ 涂白四个角 ~s（半径 ~s）~%"
                          (list outer-l outer-t outer-r outer-b) radius)
                  ;; 只重绘输入框中间那一条：四个角完全不在脏区里。
                  (eikonal.clim:repaint-sheet
                   composer
                   (eikonal.clim:make-rectangle* (sheet-x (+ outer-l 40))
                                                 (sheet-y (+ outer-t radius 2))
                                                 (sheet-x (- outer-r 40))
                                                 (sheet-y (- outer-b radius 2)))))
                (setf cl-user::*strip* (get-output-stream-string body))))))
        (setf cl-user::*refreshed* t))
    (error (condition) (setf cl-user::*error* condition))))
;;; 用户 2026-12-11 的截图逐像素：上沿、左沿都在，左上角只剩 2 个像素，接着 4 行空白，
;;; 再往下才是左沿。那是**输入窗格自己那一遍重绘**把落在它矩形里的那半段弧擦成了白
;;; （光标闪烁、每按一个字都会跑一遍），而 composer 的装饰 pass 不会被孩子触发。
;;; 这里先整条画一遍，再只重绘输入窗格，然后严格按像素查环。
(define-internal-command (com-probe-composer-input-repaint :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*refreshed* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (input (eikonal.editor.chat::frame-chat-input frame))
             ;; 真窗里动手的是输入列的**滚条**（滚条 → 视图口 → 输入窗格）：滚条把自己连同
             ;; 子窗格画好的内容合成到卡片上，那一遍在输入窗格之后，把落在输入窗格矩形里
             ;; 的那半段弧又盖成白。
             (scroller (and input (eikonal.clim:sheet-parent
                                   (eikonal.clim:sheet-parent input)))))
        (eikonal.clim:redisplay-frame-panes frame :force-p t)
        (when input
          (eikonal.clim:repaint-sheet (or scroller input)
                                      (eikonal.clim:sheet-region input)))
        (setf cl-user::*refreshed* t))
    (error (condition) (setf cl-user::*error* condition))))


(cl:in-package #:cl-user)

;;; ---------------------------------------------------------------------------
;;; 像素集合 → 八连通分量
;;; ---------------------------------------------------------------------------

(defun pixel-set (rects)
  "把 1×1 / 1×N 的设备矩形展开成 ((X . Y) …) 的像素集合。"
  (let ((set (make-hash-table :test #'equal)))
    (dolist (rect rects)
      (destructuring-bind (x1 y1 x2 y2) rect
        (loop for x from x1 below x2
              do (loop for y from y1 below y2
                       do (setf (gethash (cons x y) set) t)))))
    set))

(defun neighbours (pixel)
  (destructuring-bind (x . y) pixel
    (loop for dx from -1 to 1
          append (loop for dy from -1 to 1
                       unless (and (zerop dx) (zerop dy))
                         collect (cons (+ x dx) (+ y dy))))))

(defun components (set)
  "八连通分量的个数与每个分量的像素数（从大到小）。"
  (let ((seen (make-hash-table :test #'equal))
        (sizes '()))
    (loop for pixel being the hash-keys of set
          unless (gethash pixel seen)
            do (let ((size 0)
                     (stack (list pixel)))
                 (loop while stack
                       do (let ((p (pop stack)))
                            (unless (gethash p seen)
                              (setf (gethash p seen) t)
                              (incf size)
                              (dolist (q (neighbours p))
                                (when (and (gethash q set)
                                           (not (gethash q seen)))
                                  (push q stack))))))
                 (push size sizes)))
    (values (length sizes) (sort sizes #'>))))

(defun ring-extents (set)
  "环的最小/最大 X 与 Y。"
  (let ((min-x nil) (max-x nil) (min-y nil) (max-y nil))
    (maphash (lambda (pixel value)
               (declare (ignore value))
               (destructuring-bind (x . y) pixel
                 (setf min-x (if min-x (min min-x x) x)
                       max-x (if max-x (max max-x x) x)
                       min-y (if min-y (min min-y y) y)
                       max-y (if max-y (max max-y y) y))))
             set)
    (values min-x max-x min-y max-y)))

(defun run-row-length (set y)
  "Y 这一行里最长的一段连续像素。"
  (let ((xs '()))
    (maphash (lambda (pixel value)
               (declare (ignore value))
               (when (= (cdr pixel) y) (push (car pixel) xs)))
             set)
    (let ((xs (sort xs #'<))
          (best 0) (run 1))
      (loop for (a b) on xs
            do (cond ((null b) (setf best (max best run)))
                     ((= b (1+ a)) (incf run))
                     (t (setf best (max best run)) (setf run 1))))
      best)))

;;; ---------------------------------------------------------------------------
;;; 真帧缓冲：截屏 PPM → 圆角矩形外沿那一圈理想像素是否都上了色
;;; ---------------------------------------------------------------------------

(defun ppm-read (path)
  "读 P6 PPM。返回 (values 宽 高 灰度函数)，灰度函数 Y 从**上**往下数。"
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (labels ((token ()
               (let ((chars '()))
                 (loop for byte = (read-byte in nil nil)
                       while byte
                       do (let ((c (code-char byte)))
                            (cond ((member c '(#\Space #\Tab #\Newline #\Return))
                                   (when chars (return (coerce (nreverse chars) 'string))))
                                  ((char= c #\#)
                                   (loop for b = (read-byte in nil nil)
                                         while (and b (/= b (char-code #\Newline)))))
                                  (t (push c chars))))
                       finally (return (and chars (coerce (nreverse chars) 'string)))))))
      (assert (string= (token) "P6"))
      (let* ((width (parse-integer (token)))
             (height (parse-integer (token)))
             (maxval (parse-integer (token)))
             (data (make-array (* 3 width height) :element-type '(unsigned-byte 8))))
        (assert (= maxval 255))
        (read-sequence data in)
        (values width height
                (lambda (x y)
                  (let ((i (* 3 (+ (* y width) x))))
                    (round (+ (aref data i)
                              (aref data (+ i 1))
                              (aref data (+ i 2)))
                           3))))))))

(defun bright-p (lum) (> lum 235))

(defun frobenius-arc-pixels (center-x center-y step-x step-y radius)
  "理想圆弧的像素表（与实现同一类中点圆，探针独立算一遍作为「该有的形状」）。"
  (let ((out '()))
    (flet ((plot (dx dy)
             (push (cons (+ center-x (* step-x dx))
                         (+ center-y (* step-y dy)))
                   out)))
      (let ((x 0) (y radius) (d (- 1 radius)))
        (loop while (<= x y)
              do (plot x y) (plot y x)
                 (incf x)
                 (if (minusp d)
                     (incf d (+ (* 2 x) 1))
                     (progn (decf y) (incf d (+ (* 2 (- x y)) 1)))))))
    out))

(defun ideal-ring (ol ot orr ob radius)
  "圆角矩形外沿的 1 像素圈，按段分组：(段名 . 像素表)。"
  (let ((edge-left (+ ol radius)) (edge-right (- orr radius))
        (edge-top (+ ot radius)) (edge-bottom (- ob radius)))
    (list (cons :top (loop for x from edge-left below edge-right
                           collect (cons x ot)))
          (cons :bottom (loop for x from edge-left below edge-right
                              collect (cons x (1- ob))))
          (cons :left (loop for y from edge-top below edge-bottom
                            collect (cons ol y)))
          (cons :right (loop for y from edge-top below edge-bottom
                             collect (cons (1- orr) y)))
          (cons :tl (frobenius-arc-pixels edge-left edge-top -1 -1 radius))
          (cons :tr (frobenius-arc-pixels (- orr 1 radius) edge-top 1 -1 radius))
          (cons :bl (frobenius-arc-pixels edge-left (- ob 1 radius) -1 1 radius))
          (cons :br (frobenius-arc-pixels (- orr 1 radius) (- ob 1 radius) 1 1 radius)))))

(defun pixel-darkened-p (lum width height strict x y)
  "理想外沿这一点「画上了」没有。

STRICT 时只看这一点自己；否则看 3×3 邻域。输入窗格那一遍重绘只会擦掉上两个圆角**靠内
的一半**（那些像素在输入窗格矩形里），旁边就是上沿/左沿的像素 —— 3×3 宽容窗会被它们
顶上，回回全绿（这就是用户 2026-12-11 连报五次而探针一直说没事的原因）。"
  (if strict
      (and (<= 0 x (1- width)) (<= 0 y (1- height))
           (not (bright-p (funcall lum x y))))
      (loop for dx from -1 to 1
            thereis (loop for dy from -1 to 1
                          thereis (and (<= 0 (+ x dx) (1- width))
                                       (<= 0 (+ y dy) (1- height))
                                       (not (bright-p (funcall lum (+ x dx) (+ y dy)))))))))

(defun check-framebuffer (path ring radius &key (prefix "") (arcs-only nil) (strict nil))
  "真实截屏上，理想外沿那一圈的每个像素附近（3×3）都要有深色像素；STRICT 时看像素自己。"
  (multiple-value-bind (width height lum) (ppm-read path)
    (destructuring-bind (ol ot orr ob) (subseq ring 0 4)
      (format t "~&@@@ 帧缓冲 ~dx~d，环矩形 ~s 半径 ~s~%" width height (list ol ot orr ob) radius)
      ;; 卡片必须在窗口**下半部**：聊天列从上到下是 对话区 → 实时回答 → 状态行 → 输入卡片，
      ;; 而窗格坐标 Y 向上 —— 按「Y 向下」排会整条列上下颠倒，卡片跑到最上面
      ;; （2026-12-11 CHAT-RACK-PANE 初版就是这样被用户看到的：「输入框怎么到最上面了」）。
      (check (concatenate 'string prefix "卡片在窗口下半部（输入框在底）")
             (>= ot (floor height 2))
             (format nil "环上沿 y=~d，窗高 ~d" ot height))
      (let ((missing '()))
        (dolist (seg (ideal-ring ol ot orr ob radius))
          (let ((holes (loop for (x . y) in (cdr seg)
                             unless (pixel-darkened-p lum width height strict x y)
                               collect (cons x y))))
            (push (cons (car seg) holes) missing)
            (when holes
              (format t "~&@@@ 段 ~a 断 ~d 处：~s~%"
                      (car seg) (length holes) (subseq holes 0 (min 8 (length holes)))))))
        (setf missing (nreverse missing))
        ;; 每个圆角：理想弧像素在屏幕上的灰度（194 = 实灰、255 = 完全没画、中间值 = 抗锯齿过渡）
        (dolist (seg (ideal-ring ol ot orr ob radius))
          (when (member (car seg) '(:tl :tr :bl :br))
            (format t "~&@@@ 弧 ~a = ~s~%" (car seg)
                    (loop for (x . y) in (cdr seg)
                          when (and (<= 0 x (1- width)) (<= 0 y (1- height)))
                            collect (list x y (round (funcall lum x y)))))))
        (let ((straight (loop for (name . holes) in missing
                              when (member name '(:top :bottom :left :right)) append holes))
              (arcs (loop for (name . holes) in missing
                          when (member name '(:tl :tr :bl :br)) append holes)))
          (unless arcs-only
            (check (concatenate 'string prefix "截屏上四条直边连续") (null straight)
                   (format nil "缺 ~d 像素 ~s" (length straight) (subseq straight 0 (min 6 (length straight))))))
          (check (concatenate 'string prefix "截屏上四个圆角弧连续（接缝不断）") (null arcs)
                 (format nil "缺 ~d 像素 ~s" (length arcs) (subseq arcs 0 (min 8 (length arcs))))))))))

;;; ---------------------------------------------------------------------------

(defun analyse-result (result &key framebuffer)
  "RESULT 为 NIL 表示在 frame 里录像素那一步失败了。"
  (if (null result)
      (progn
        (check "录装饰 pass 无错误" nil (format nil "~a" *error*))
        (format t "~&@@@ 错误细节：~a~%" *error*))
      (let* ((ring (getf result :ring))
             (radius (getf result :radius))
             (set (pixel-set (getf result :pixels))))
        (multiple-value-bind (count sizes) (components set)
          (multiple-value-bind (min-x max-x min-y max-y) (ring-extents set)
            (format t "~&@@@ 环矩形 = ~s 半径 = ~s 像素数 = ~d 分量 = ~d ~s~%"
                    ring radius (hash-table-count set) count sizes)
            (format t "~&@@@ 环范围 x ~d..~d  y ~d..~d~%" min-x max-x min-y max-y)
            (format t "~&@@@ 上/下/左/右最长连续段 = ~d / ~d / ~d / ~d~%"
                    (run-row-length set min-y) (run-row-length set max-y)
                    (run-row-length set min-x) (run-row-length set max-x))
            (check "录到像素环" (plusp (hash-table-count set)))
            (check "像素环是一个八连通分量" (= 1 count)
                   (format nil "分量 = ~d ~s" count sizes))
            (check "四个角不是方角（半径 ≥ 2）" (and radius (>= radius 2))
                   (format nil "radius=~s" radius))
            (let ((span (min (or radius 6) 6))
                  (counts '()))
              (dolist (corner (list (cons min-x min-y) (cons max-x min-y)
                                    (cons min-x max-y) (cons max-x max-y)))
                (let ((n 0))
                  (maphash (lambda (pixel value)
                             (declare (ignore value))
                             (when (and (<= (abs (- (car pixel) (car corner))) span)
                                        (<= (abs (- (cdr pixel) (cdr corner))) span))
                               (incf n)))
                           set)
                  (push n counts)))
              (setf counts (nreverse counts))
              (format t "~&@@@ 四角像素数 = ~s（各角 ±~d 范围内）~%" counts span)
               (check "四个角都有弧像素" (every (lambda (n) (>= n 3)) counts)
                     (format nil "~s" counts))))
        (when framebuffer
          (check-framebuffer framebuffer ring radius))))))
(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "composer-corners probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda ()
                                 (and *frame*
                                      (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       ;; 用户 2026-12-11：「光标不在输入框的时候，灰色输入框是完好的；光标回来之后，蓝色
       ;; 框上面两个圆角才是断的。」差别只在**墨**：灰是 COLOR —— 端口 FILL-IMAGE 对常量墨
       ;; 走整行填充**并返回画到的区域**，拿到区域才把镜像标脏、才会上屏；主题色是
       ;; NAMED-COLOR，不在常量墨之列，走逐像素兜底、返回 NIL —— 像素写进了镜像（离屏探针
       ;; 和 FRAME-SCREENSHOT 都看得见）却永远上不了屏。所以装饰层的墨必须是常量墨。
       (when *frame*
         (let* ((composer (eikonal.editor.chat::frame-chat-composer *frame*))
                (old (eikonal.editor.chat::frame-chat-focus *frame*)))
           (unwind-protect
                (progn
                  (setf (eikonal.editor.chat::frame-chat-focus *frame*) :input)
                  (let ((ink (and composer
                                  (eikonal.editor.chat::chat-composer-border-ink composer))))
                    (check "焦点边框墨是常量墨（否则端口不标脏、像素上不了屏）"
                           (and ink
                                (ignore-errors
                                  (eikonal.clim.render::%constant-image-value ink :opaque t))
                                t)
                           (format nil "~a" (type-of ink)))))
             (setf (eikonal.editor.chat::frame-chat-focus *frame*) old))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-composer-corners))
       (wait-until (lambda () (or *result* *error*)) :seconds 10)
       ;; 让 composer 真的画一遍，再截真帧缓冲：录到的「画了什么」和「屏幕上是
       ;; 什么」是两件事，接缝的缝只可能出现在后者。
        (let ((ppm (merge-pathnames "_composer-corners.ppm" (uiop:getcwd))))
          (eikonal.clim:execute-frame-command
           *frame* '(eikonal.editor.base::com-probe-composer-refresh))
          (wait-until (lambda () *refreshed*) :seconds 10)
          (sleep 0.3)
          (eikonal.editor.platform::frame-screenshot *frame* :path ppm :format :ppm)
          (let ((result (unless *error* *result*)))
            (analyse-result result :framebuffer ppm)
            ;; 第二幕（真窗场景）：四个角被涂白之后只重绘中间一条，环必须整条回来。
            ;; 按脏区裁剪的实现在这里会红：角上的弧不在脏区里，永远补不回来。
            (when (and result (getf result :ring) (getf result :radius))
              (let ((ppm2 (merge-pathnames "_composer-corners-strip.ppm" (uiop:getcwd))))
                (setf *refreshed* nil *strip* nil *error* nil)
                (eikonal.clim:execute-frame-command
                 *frame* '(eikonal.editor.base::com-probe-composer-strip))
                (wait-until (lambda () (or *refreshed* *error*)) :seconds 10)
                (sleep 0.3)
                (eikonal.editor.platform::frame-screenshot *frame* :path ppm2 :format :ppm)
                (check "局部重绘场景无错误" (null *error*) (format nil "~a" *error*))
                (when *strip* (format t "~a" *strip*))
                (when (null *error*)
                  (check-framebuffer ppm2 (getf result :ring) (getf result :radius)
                                     :prefix "局部重绘后 " :arcs-only t))
                ;; 第三幕：只重绘**输入窗格**（光标闪烁 / 每按一个字就是这一遍）。
                (setf *refreshed* nil *error* nil)
                (let ((ppm3 (merge-pathnames "_composer-input-repaint.ppm" (uiop:getcwd))))
                  (eikonal.clim:execute-frame-command
                   *frame* '(eikonal.editor.base::com-probe-composer-input-repaint))
                  (wait-until (lambda () (or *refreshed* *error*)) :seconds 10)
                  (sleep 0.3)
                  (eikonal.editor.platform::frame-screenshot *frame* :path ppm3 :format :ppm)
                  (check "只重绘输入框场景无错误" (null *error*) (format nil "~a" *error*))
                  (when (null *error*)
                    (check-framebuffer ppm3 (getf result :ring) (getf result :radius)
                                       :prefix "只重绘输入框后 " :strict t))
                  (ignore-errors (delete-file ppm3)))
                (ignore-errors (delete-file ppm2)))))
          (ignore-errors (delete-file ppm))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ COMPOSER-CORNERS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ COMPOSER-CORNERS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ COMPOSER-CORNERS-FAILED~%") (uiop:quit 1)))
