;;; 审计：直接点进公式 —— 文本窗格按布局命中行内对象，公式按像素落到子式。
;;;
;;; 验的是完整的点到编辑那条路（离屏 SDL 窗口）：
;;;   * 公式在某一行里时，VIEW-INLINE-OBJECT-AT-PIXEL 能从布局找回这个对象，
;;;     并给出点击在对象内部的局部像素；
;;;   * 点在分数分子里的 b 上，公式结构编辑器进入 (0 1)，不是整条公式；
;;;   * 再点分母，焦点改到 (1)；
;;;   * 点中之后直接敲字符（z/y、1/2）和退格，公式对象就地变化；
;;;   * C-_ / C-? 先走公式自己的撤销/重做栈；
;;;   * 点在文字上不经过对象，正常的光标点击和正文输入仍然可用。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-formula-click.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-formula-click-audit/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defparameter *frame* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.clim:make-application-frame
                  'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "formula-click-audit")

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun text-pane ()
  (and *frame* (eikonal.clim:find-pane-named *frame* 'eikonal.editor.base::stuff)))

(defun page-buffer ()
  (and *frame* (eikonal.editor.base::editor-page-buffer *frame*)))

(defun cursor-position ()
  (let ((point (eikonal.text.editing:point (page-buffer))))
    (list (eikonal.cluffer:line-number point)
          (eikonal.cluffer:cursor-position point))))

(defun click-at (x y)
  (let ((port (eikonal.clim:find-port))
        (pane (text-pane)))
    ;; 合成事件走 native（窗口）坐标；这里的 X/Y 是窗格坐标，先换算。
    (multiple-value-bind (nx ny)
        (eikonal.clim:transform-position
         (eikonal.clim:sheet-native-transformation pane) x y)
      (setf x (round nx) y (round ny)))
    ;; 发给窗口（顶层 sheet），与后端真实事件一致：port 再找包含该 native
    ;; 点的最内层 sheet。这是真实点击走的那条路。
    (eikonal.clim:distribute-event
     port
     (make-instance 'eikonal.clim:pointer-motion-event
                    :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                    :x x :y y
                    :pointer (eikonal.clim:port-pointer port)
                    :modifier-state 0))
    (dolist (class '(eikonal.clim:pointer-button-press-event
                     eikonal.clim:pointer-button-release-event))
      (eikonal.clim:distribute-event
       port
       (make-instance class
                      :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                      :x x :y y
                      :pointer (eikonal.clim:port-pointer port)
                      :button eikonal.clim:+pointer-left-button+
                      :modifier-state 0))))
  (sleep 0.5))

(defun press-key (character &key key-name (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name (or key-name
                                (intern (string-upcase (string character)) :keyword))
                  :key-character character))
  (sleep 0.35))

(defun press-control (character)
  (press-key character
             :modifier-state eikonal.clim.internals::+control-key+))

(defun press-backspace ()
  (press-key #\Backspace :key-name :backspace))

(defun formula-left-top (formula line column)
  "Where FORMULA is drawn, as (values left top), in pane coordinates."
  (let* ((pane (text-pane))
         (view (eikonal.clim:stream-default-view pane))
         (formula-ascent (nth-value 1 (eikonal.math:formula-size formula pane))))
    (multiple-value-bind (x y ascent descent)
        (eikonal.editor.base:view-position-pixels view line column)
      (declare (ignore descent))
      (values x
              (+ (eikonal.editor.base:view-line-top view line)
                 y ascent (- formula-ascent))))))

(defun local-center (formula path)
  "The pixel center of the source box for PATH, from the formula's top-left."
  (let* ((box (eikonal.math:formula-box formula))
         (scale (eikonal.math::formula-effective-scale formula (text-pane))))
    (multiple-value-bind (node x baseline)
        (eikonal.math:formula-source-box box path)
      (values (* scale (+ x (/ (eikonal.math:formula-box-width node) 2)))
              (- (* scale (eikonal.typesetting:n-height box))
                 (* scale (+ baseline
                             (/ (- (eikonal.math:formula-box-depth node)
                                   (eikonal.math:formula-box-height node))
                                2))))))))

(defun click-path (formula path)
  (multiple-value-bind (left top)
      (formula-left-top formula 0 2)
    (multiple-value-bind (x y) (local-center formula path)
      (click-at (round (+ left x)) (round (+ top y))))))

(unwind-protect
     (progn
       (wait-until (lambda () (typep *frame* 'eikonal.clim:application-frame))
                   :seconds 30)
       (sleep 1)
       (eikonal.editor.base::set-editor-visible *frame* t)
       (sleep 1)

       (check "离屏窗口里文本窗格存在" (not (null (text-pane)))
              (format nil "~s" (text-pane)))

       (let ((formula (eikonal.math:make-math-formula
                       '(frac (+ a b) c) :style :inline)))
         (eikonal.editor.base:erase-buffer-document (page-buffer))
         (eikonal.api:insert-document (page-buffer)
                                      (list "x=" formula "y"))
         (let* ((pane (text-pane))
                (view (eikonal.clim:stream-default-view pane)))
           (eikonal.editor.base::update-view pane view)
           (eikonal.clim:redisplay-frame-pane *frame* pane :force-p t)
           (sleep 1)

           ;; 第一次点击先把输入焦点交给文本窗格（真实用户也是先点进编辑区）；
           ;; 这一下不要求移动光标，之后的点击才走对象/光标。
           (click-at 100 100)
           (sleep 1)

           ;; 布局命中：公式在 (0,2)，点分子里的 b 的中心。
           (multiple-value-bind (left top) (formula-left-top formula 0 2)
             (multiple-value-bind (x y) (local-center formula '(0 1))
               (multiple-value-bind (object line column local-x local-y)
                   (eikonal.editor.base:view-inline-object-at-pixel
                    view (round (+ left x)) (round (+ top y)))
                 (check "布局把点击解析回公式对象"
                        (eq object formula)
                        (format nil "~s" object))
                 (check "命中的行/列是公式自己的 item"
                        (and (= line 0) (= column 2))
                        (format nil "line=~a column=~a" line column))
                 (check "局部坐标落在公式框内"
                        (and (<= 0 local-x) (<= 0 local-y))
                        (format nil "~a,~a" local-x local-y)))))

           ;; 点分子里的 b：结构焦点应当是 (0 1)。
           (click-path formula '(0 1))
           (check "点分子里的 b 聚焦 (0 1)"
                  (and (eikonal.math:formula-editor-active-p formula)
                       (equal (eikonal.math:formula-editor-path formula) '(0 1)))
                  (format nil "active=~s path=~s"
                          (eikonal.math:formula-editor-active-p formula)
                          (eikonal.math:formula-editor-path formula)))
           (check "焦点框在当前编辑视图可见"
                  (eikonal.math::formula-editor-visible-p formula (page-buffer)))

           ;; 直接键入：点中的 b 变成 z，再敲 y 接成 text "zy"。
           (press-key #\z)
           (check "在分子里直接敲 z 替换 b"
                  (equal (eikonal.math:formula-expression formula)
                         '(frac (+ a z) c))
                  (format nil "~s" (eikonal.math:formula-expression formula)))
           (press-key #\y)
           (check "继续敲 y 接成 text \"zy\""
                  (equal (eikonal.math:formula-expression formula)
                         '(frac (+ a (text "zy")) c))
                  (format nil "~s" (eikonal.math:formula-expression formula)))
           (press-backspace)
           (check "退格缩回 z"
                  (equal (eikonal.math:formula-expression formula)
                         '(frac (+ a z) c))
                  (format nil "~s" (eikonal.math:formula-expression formula)))
           (press-backspace)
           (check "再退格留一个可见空槽，不拆掉分数的参数"
                  (equal (eikonal.math:formula-expression formula)
                         '(frac (+ a (empty)) c))
                  (format nil "~s" (eikonal.math:formula-expression formula)))

           ;; 点分母：焦点改到 (1)，直接敲数字。
           (click-path formula '(1))
           (check "点分母聚焦 (1)"
                  (equal (eikonal.math:formula-editor-path formula) '(1))
                  (format nil "path=~s"
                          (eikonal.math:formula-editor-path formula)))
           (press-key #\1)
           (press-key #\2)
           (check "分母里敲 12 变成数字"
                  (equal (eikonal.math:formula-expression formula)
                         '(frac (+ a (empty)) 12))
                  (format nil "~s" (eikonal.math:formula-expression formula)))

           ;; 公式自己的撤销栈先于缓冲区：C-_ 把分母的 12 退回 1，C-? 再重做。
           (press-control #\_)
           (check "C-_ 一次撤销整段 12，回到分母 c"
                  (equal (eikonal.math:formula-expression formula)
                         '(frac (+ a (empty)) c))
                  (format nil "~s" (eikonal.math:formula-expression formula)))
           (press-control #\?)
           (check "C-? 重做回 12"
                  (equal (eikonal.math:formula-expression formula)
                         '(frac (+ a (empty)) 12))
                  (format nil "~s" (eikonal.math:formula-expression formula)))

           ;; 真实按键走一遍中缀：a+b 直接长成加法，C-_ 一次撤掉整段。
           (click-path formula '(0 0))
           (press-key #\a)
           (press-key #\+)
           (press-key #\b)
           (check "直接敲 a+b 长成加法结构"
                  (equal (eikonal.math:formula-expression formula)
                         '(frac (+ (+ a b) (empty)) 12))
                  (format nil "~s" (eikonal.math:formula-expression formula)))
           (press-control #\_)
           (check "C-_ 一次撤掉 a+b 整段"
                  (equal (eikonal.math:formula-expression formula)
                         '(frac (+ a (empty)) 12))
                  (format nil "~s" (eikonal.math:formula-expression formula)))

           ;; 公式编辑也进 document 事务：清掉公式自己的栈，document undo/redo
           ;; 仍然能还原/重放同一个公式对象。
           (press-key #\m)
           (check "公式编辑后 document 有可撤销事务"
                  (eikonal.document:document-undoable-p (page-buffer)))
           (setf (eikonal.math::formula-editor-undo-stack formula) '()
                 (eikonal.math::formula-editor-redo-stack formula) '())
           (eikonal.document:document-undo (page-buffer))
           (check "document-undo 还原公式对象"
                  (equal (eikonal.math:formula-expression formula)
                         '(frac (+ a (empty)) 12))
                  (format nil "~s" (eikonal.math:formula-expression formula)))
           (eikonal.document:document-redo (page-buffer))
           (check "document-redo 重放公式对象"
                  (equal (eikonal.math:formula-expression formula)
                         '(frac (+ m (empty)) 12))
                  (format nil "~s" (eikonal.math:formula-expression formula)))

           ;; 点在文字上：对象不参与，普通光标/输入仍然可用。
           (click-at 10 18)
           (check "点文字把光标挪出公式"
                  (< (second (cursor-position)) 2)
                  (format nil "cursor=~s" (cursor-position)))
           (let ((before (eikonal.math:formula-expression formula)))
             (press-key #\q)
             (check "点文字后敲 q 进正文，公式不变"
                    (and (search "q" (eikonal.base:buffer-text (page-buffer)))
                         (equal (eikonal.math:formula-expression formula) before))
                    (format nil "text=~s expr=~s"
                            (eikonal.base:buffer-text (page-buffer))
                            (eikonal.math:formula-expression formula)))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*)))

(report-audit :label "检查")
(finish-output)
