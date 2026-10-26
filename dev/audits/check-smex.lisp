;;; 审计：M-x 的 smex 选择器（历史/计数、fuzzy 匹配、按键显示、持久化）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-smex.lisp
;;;
;;; 纯函数部分不需要窗口；最后一段用离屏 frame 走真实的 M-x 读取循环，确认
;;; M-x、TAB、RET、C-g、空查询 RET 都接在命令循环上。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-smex-audit/")
(handler-bind ((warning #'muffle-warning)) (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

(defun candidate-names (candidates)
  (mapcar #'eikonal.editor.base::smex-candidate-name candidates))

(let* ((table (eikonal.clim:find-command-table
               'eikonal.editor.base::global-table))
       (save (merge-pathnames "smex-audit.sexp" "/tmp/eikonal-smex-audit/")))
  (let ((eikonal.editor.base::*smex-save-file* save))
    (eikonal.editor.base:smex-reset)

    (check "命令表里有 Save buffer（显示名）"
           (member "Save buffer"
                   (eikonal.editor.base::command-line-names-of-table table)
                   :test #'string=))
    (check "M-x 候选名是 Emacs 函数名，不是显示名"
           (and (member "save-buffer"
                        (candidate-names
                         (eikonal.editor.base::smex-candidates table ""))
                        :test #'string=)
                (not (member "Save buffer"
                             (candidate-names
                              (eikonal.editor.base::smex-candidates table ""))
                             :test #'string=))))
    (check "M-x 名字去掉 com- 前缀（chat set-mark）"
           (string= "chat-transcript-set-mark"
                    (eikonal.editor.base::smex-command-name
                     'eikonal.editor.base::com-chat-transcript-set-mark)))
    (check "M-x 候选里没有 com- 前缀"
           (loop for name in (candidate-names
                              (eikonal.editor.base::smex-candidates table ""))
                 never (search "com-" name :test #'char-equal)))
    (check "符号名 save-buffer 查找"
           (eq (eikonal.editor.base::find-command-by-name "save-buffer" table)
               'eikonal.editor.base::com-save-buffer))
    (check "fuzzy svb 命中 save-buffer"
           (member "save-buffer"
                   (candidate-names
                    (eikonal.editor.base::smex-candidates table "svb"))
                   :test #'string=))
    (check "save-buffer 的按键显示为 C-x C-s"
           (string= "C-x C-s"
                    (eikonal.editor.base::smex-command-key-string
                     'eikonal.editor.base::com-save-buffer table)))

    ;; 最近使用优先：先 find-file 再 save-buffer，空查询第一条应是后者。
    (eikonal.editor.base:smex-reset)
    (eikonal.editor.base::smex-record-invocation "find-file")
    (eikonal.editor.base::smex-record-invocation "save-buffer")
    (check "最近使用的命令排在空查询第一"
           (string= "save-buffer"
                    (first (candidate-names
                            (eikonal.editor.base::smex-candidates table "")))))

    ;; 历史为空时，使用次数决定排序。
    (eikonal.editor.base:smex-reset)
    (setf (gethash "save-buffer" eikonal.editor.base::*smex-data*) 10
          (gethash "set-mode" eikonal.editor.base::*smex-data*) 1)
    (check "历史为空时使用次数高的排前"
           (string= "save-buffer"
                    (first (candidate-names
                            (eikonal.editor.base::smex-candidates table "s")))))

    ;; 持久化：save 后清空内存，再 load 回来。
    (eikonal.editor.base:smex-reset)
    (eikonal.editor.base::smex-record-invocation "save-buffer")
    (eikonal.editor.base::smex-record-invocation "find-file")
    (eikonal.editor.base:smex-save save)
    (eikonal.editor.base:smex-reset)
    (setf eikonal.editor.base::*smex-loaded-p* nil)
    (eikonal.editor.base:smex-load save)
    (check "历史从文件恢复"
           (equal '("find-file" "save-buffer")
                  eikonal.editor.base::*smex-history*))
    (check "使用次数从文件恢复"
           (= 1 (gethash "save-buffer" eikonal.editor.base::*smex-data*))))

  (ignore-errors (delete-file save)))

;;; 真实的 M-x 读取循环 -------------------------------------------------------

(defparameter *frame* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "smex-audit")

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 200)) until (funcall predicate) do (sleep 0.005))
  (funcall predicate))

(wait-until (lambda () (typep *frame* 'eikonal.clim:application-frame)) :seconds 30)
(sleep 2)

(defun push-key (char &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(defun push-meta (char)
  (push-key char (eikonal.clim:make-modifier-state :meta)))

(defun push-control (char)
  (push-key char eikonal.clim.internals::+control-key+))

(defun push-string (string)
  (loop for char across string
        do (push-key char) (sleep 0.06)))

(defun press-return ()
  (push-key #\Return)
  (sleep 0.3))

(defun press-tab ()
  (push-key #\Tab)
  (sleep 0.2))

(defun press-escape ()
  (push-key #\Escape)
  (sleep 0.2))

(defun start-mx ()
  (push-meta #\x)
  (sleep 0.3))

;; M-x 期间迷你缓冲加高：浮层挂在顶层 sheet 上、比原来一行高，候选也真的在里面。
(eikonal.editor.base:smex-reset)
(start-mx)
(let ((overlay eikonal.editor.base::*smex-overlay*))
  (check "M-x 把迷你缓冲临时加高"
         (and overlay
              (eq (eikonal.clim:sheet-parent overlay)
                  (eikonal.editor.base::smex-overlay-parent *frame*))
              (> (eikonal.clim:bounding-rectangle-height overlay)
                 (* 3 eikonal.editor.base::*bottom-bar-height*))
              ;; 贴着窗口最底下那一条：y + 高 = 顶层高度。
              (= (+ (nth-value 1 (eikonal.clim:transform-position
                                  (eikonal.clim:sheet-native-transformation overlay)
                                  0 0))
                    (eikonal.clim:bounding-rectangle-height overlay))
                 (eikonal.clim:bounding-rectangle-height
                  (eikonal.clim:frame-top-level-sheet *frame*))))
         (format nil "overlay=~s height=~a parent-ok=~s y=~a window=~a"
                 (and overlay t)
                 (and overlay
                      (round (eikonal.clim:bounding-rectangle-height overlay)))
                 (and overlay
                      (eq (eikonal.clim:sheet-parent overlay)
                          (eikonal.editor.base::smex-overlay-parent *frame*)))
                 (and overlay
                      (nth-value 1 (eikonal.clim:transform-position
                                    (eikonal.clim:sheet-native-transformation overlay)
                                    0 0)))
                 (eikonal.clim:bounding-rectangle-height
                  (eikonal.clim:frame-top-level-sheet *frame*)))))
(push-string "undo")
(let ((overlay eikonal.editor.base::*smex-overlay*))
  (check "加高的迷你缓冲列出匹配候选"
         (and overlay
              (some (lambda (candidate)
                      (string= "undo"
                               (eikonal.editor.base::smex-candidate-name candidate)))
                    (eikonal.editor.base::smex-overlay-candidates overlay)))))
(press-return)
(check "执行后收起加高的迷你缓冲"
       (null eikonal.editor.base::*smex-overlay*))
(check "M-x 执行 Undo 并记入历史"
       (equal '("undo") eikonal.editor.base::*smex-history*))

;; C-g 取消：历史不变。
(eikonal.editor.base:smex-reset)
(start-mx)
(push-string "undo")
(push-control #\g)
(sleep 0.3)
(check "C-g 取消 M-x 不记历史"
       (null eikonal.editor.base::*smex-history*))
(check "C-g 也收起加高的迷你缓冲"
       (null eikonal.editor.base::*smex-overlay*))

;; ido 的 C-s / C-r：在候选之间前后换，选中项跟着走。
(start-mx)
(push-string "s")
(let* ((overlay eikonal.editor.base::*smex-overlay*)
       (before (and overlay (eikonal.editor.base::smex-overlay-selected overlay))))
  (push-control #\s)
  (sleep 0.2)
  (let ((after-next (and overlay (eikonal.editor.base::smex-overlay-selected overlay))))
    (check "C-s 换到下一个候选" (and before after-next (/= before after-next)))
    (push-control #\r)
    (sleep 0.2)
    (check "C-r 换回上一个候选"
           (and overlay
                (eql before (eikonal.editor.base::smex-overlay-selected overlay))))))
(press-escape)

;; 空查询 RET：执行最近一条。
(eikonal.editor.base:smex-reset)
(eikonal.editor.base::smex-record-invocation "undo")
(start-mx)
(press-return)
(check "空查询 RET 执行最近一条"
       (equal '("undo") eikonal.editor.base::*smex-history*))

;; fuzzy + TAB：svb -> Save buffer，RET 选中；Save buffer 没有文件路径会再问路径，
;; Escape 取消参数读取即可，命令选择本身已经记进历史。
(eikonal.editor.base:smex-reset)
(start-mx)
(push-string "svb")
(press-tab)
(press-return)
(press-escape)
(check "fuzzy + TAB 选中 Save buffer"
       (equal '("save-buffer") eikonal.editor.base::*smex-history*))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(when (plusp *failures*) (uiop:quit 1))
