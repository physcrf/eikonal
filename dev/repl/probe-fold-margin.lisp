;;; 量折叠框右沿的临时探针：离屏开窗，扫几个「右侧留白」值，量框右沿落在哪。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-fold-margin.lisp
;;;
;;; **2026-10-15 起这个探针没有目标了**：折叠行不再画边框、也不再拿空格顶到右沿（用户要的
;;; 「不画边框、去掉行尾箭头」，见 chat.lisp 的「折叠行的排版」那一节），而它按类名找的是
;;; 「带边框那条记录」—— 现在找不到（记录还在，但一笔墨都不画）。留着只为记录当时怎么量的；
;;; 哪天折叠行又要贴右沿 / 重画边框，它才用得上。
;;;
;;; 它只打印几何（不做断言）：决定/复核 +CHAT-FOLD-RIGHT-MARGIN+ 时手里有真数字。
;;; 量的是**源码里那个** CHAT-DRAW-FOLD-LINE（这里只 setf 那个常量、不替换函数）。
;;;
;;; 量的对象是**带边框那条记录的外接矩形**，而且要递归找：折叠框的边框记录不一定挂在输出
;;; 历史的顶层。只看「顶层记录里最大的 x2」会被别的记录带偏（2026-10-15 第一版探针就这
;;; 么量的，数出来 1602 —— 比窗格还宽）。
;;;
;;; 右沿一列：STREAM-LINE-WIDTH 是页区**宽**、STREAM-TEXT-MARGIN 是页区右沿的绝对 x；两个
;;; 都印出来，才能分辨「框靠右」是留白不够还是坐标取错。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-fold-margin-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 20)) until (funcall predicate) do (sleep 0.05))
  (funcall predicate))

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "fold margin probe")
(wait-until (lambda () (typep *eikonal* 'eikonal.clim:application-frame)) :seconds 30)
(sleep 4)

(defun record-children (record)
  "RECORD 的孩子，一律给列表（有的记录给的是向量）。"
  (let ((children (ignore-errors (eikonal.clim:output-record-children record))))
    (cond ((vectorp children) (coerce children 'list))
          ((listp children) children)
          (t nil))))

(defun record-tree (record)
  "RECORD 与它底下全部记录的列表（边框记录不一定挂在顶层）。"
  (cons record (loop for child in (record-children record)
                     append (record-tree child))))

(defun fold-boxes (transcript)
  "折叠区间那条 y 上、类名带 BORDER 的记录，按 x2 从大到小给 (类名 x1 x2)。"
  (let* ((region (first (eikonal.editor.base::chat-transcript-folded-regions transcript)))
         (y (and region (/ (+ (second region) (third region)) 2))))
    (when y
      (let ((hits nil))
        (dolist (record (record-tree (eikonal.clim:stream-output-history transcript)))
          (multiple-value-bind (x1 y1 x2 y2)
              (eikonal.clim:bounding-rectangle* record)
            (when (and (<= y1 y) (<= y y2)
                       ;; 类名匹配，绕开这两个类没导出（clim 内部符号）。
                       (search "BORDER" (symbol-name (class-name (class-of record)))))
              (push (list (class-name (class-of record)) x1 x2) hits))))
        (sort hits #'> :key #'third)))))

(defun refresh (frame)
  (eikonal.clim:execute-frame-command frame '(eikonal.editor.base::com-chat-refresh))
  (sleep 0.8))

(let* ((frame *eikonal*)
       (transcript (eikonal.editor.base::frame-chat-transcript frame))
       (top (eikonal.clim:frame-top-level-sheet frame))
       (session (eikonal.editor.base::frame-chat-session frame)))
  (eikonal.chat:chat-append-message session :assistant "正式回答一")
  (eikonal.chat:chat-append-message
   session :assistant "这是一条会被折起来的思考正文，用来量折叠框的右沿究竟落在哪里。"
   :kind :reasoning)
  (eikonal.chat:chat-append-message session :assistant "正式回答二")
  (dolist (state '(:hidden :visible))
    (when (eq state :visible)
      (eikonal.editor.base::set-editor-visible frame t)
      (sleep 1.0))
    (let* ((region (eikonal.clim:sheet-region transcript))
           (native-x (round (nth-value
                             0 (eikonal.clim:transform-position
                                (eikonal.clim:sheet-native-transformation transcript)
                                0 0))))
           (tw (eikonal.clim:bounding-rectangle-width region))
           (win-w (eikonal.clim:bounding-rectangle-width
                   (eikonal.clim:sheet-region top)))
           ;; 面板那条看得见的右沿：窗格右沿与窗口右沿里小的那个。
           (panel-right (min (+ native-x tw) win-w)))
      (format t "~&@@@ ===== 编辑器~a =====~%" (if (eq state :hidden) "藏着" "露出来"))
      (format t "~&@@@ 窗口宽=~s  transcript 区 x=~s 宽=~s  看得见的右沿=~s~%"
              win-w native-x tw panel-right)
      (dolist (margin '(12 24 32 40 48 56 64 72))
        (setf eikonal.editor.base::+chat-fold-right-margin+ margin)
        (refresh frame)
        (let* ((boxes (fold-boxes transcript))
               (page (ignore-errors
                       (eikonal.clim.extensions:stream-line-width transcript)))
               (right (let ((sym (find-symbol "STREAM-TEXT-MARGIN" :eikonal.clim)))
                        (and sym (ignore-errors (funcall sym transcript))))))
          (format t "~&@@@ 留白=~2d  page=~s 右沿(x)=~s  " margin page right)
          (if boxes
              (let ((class (first (first boxes))) (x1 (second (first boxes)))
                    (x2 (third (first boxes))))
                (format t "~a x1=~s x2=~s 宽=~s  离右沿剩=~s~%"
                        class x1 x2 (- x2 x1) (and x2 (- panel-right x2))))
              (format t "没找到带边框的记录~%")))))))
(format t "~&@@@ PROBE-DONE~%")
(finish-output)
(uiop:quit 0)
