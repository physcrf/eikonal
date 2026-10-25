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

    (check "命令表里有 Save buffer"
           (member "Save buffer"
                   (eikonal.editor.base::command-line-names-of-table table)
                   :test #'string=))
    (check "符号名 save-buffer 查找"
           (eq (eikonal.editor.base::find-command-by-name "save-buffer" table)
               'eikonal.editor.base::com-save-buffer))
    (check "fuzzy svb 命中 Save buffer"
           (member "Save buffer"
                   (candidate-names
                    (eikonal.editor.base::smex-candidates table "svb"))
                   :test #'string=))
    (check "Save buffer 的按键显示为 C-x C-s"
           (string= "C-x C-s"
                    (eikonal.editor.base::smex-command-key-string
                     'eikonal.editor.base::com-save-buffer table)))

    ;; 最近使用优先：先 Find file 再 Save buffer，空查询第一条应是后者。
    (eikonal.editor.base:smex-reset)
    (eikonal.editor.base::smex-record-invocation "Find file")
    (eikonal.editor.base::smex-record-invocation "Save buffer")
    (check "最近使用的命令排在空查询第一"
           (string= "Save buffer"
                    (first (candidate-names
                            (eikonal.editor.base::smex-candidates table "")))))

    ;; 历史为空时，使用次数决定排序。
    (eikonal.editor.base:smex-reset)
    (setf (gethash "Save buffer" eikonal.editor.base::*smex-data*) 10
          (gethash "Set mode" eikonal.editor.base::*smex-data*) 1)
    (check "历史为空时使用次数高的排前"
           (string= "Save buffer"
                    (first (candidate-names
                            (eikonal.editor.base::smex-candidates table "s")))))

    ;; 持久化：save 后清空内存，再 load 回来。
    (eikonal.editor.base:smex-reset)
    (eikonal.editor.base::smex-record-invocation "Save buffer")
    (eikonal.editor.base::smex-record-invocation "Find file")
    (eikonal.editor.base:smex-save save)
    (eikonal.editor.base:smex-reset)
    (setf eikonal.editor.base::*smex-loaded-p* nil)
    (eikonal.editor.base:smex-load save)
    (check "历史从文件恢复"
           (equal '("Find file" "Save buffer")
                  eikonal.editor.base::*smex-history*))
    (check "使用次数从文件恢复"
           (= 1 (gethash "Save buffer" eikonal.editor.base::*smex-data*))))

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

;; M-x Undo RET：命令执行，历史记下 Undo。
(eikonal.editor.base:smex-reset)
(start-mx)
(push-string "Undo")
(press-return)
(check "M-x 执行 Undo 并记入历史"
       (equal '("Undo") eikonal.editor.base::*smex-history*))

;; C-g 取消：历史不变。
(eikonal.editor.base:smex-reset)
(start-mx)
(push-string "Undo")
(push-control #\g)
(sleep 0.3)
(check "C-g 取消 M-x 不记历史"
       (null eikonal.editor.base::*smex-history*))

;; 空查询 RET：执行最近一条。
(eikonal.editor.base:smex-reset)
(eikonal.editor.base::smex-record-invocation "Undo")
(start-mx)
(press-return)
(check "空查询 RET 执行最近一条"
       (equal '("Undo") eikonal.editor.base::*smex-history*))

;; fuzzy + TAB：svb -> Save buffer，RET 选中；Save buffer 没有文件路径会再问路径，
;; Escape 取消参数读取即可，命令选择本身已经记进历史。
(eikonal.editor.base:smex-reset)
(start-mx)
(push-string "svb")
(press-tab)
(press-return)
(press-escape)
(check "fuzzy + TAB 选中 Save buffer"
       (equal '("Save buffer") eikonal.editor.base::*smex-history*))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(when (plusp *failures*) (uiop:quit 1))
