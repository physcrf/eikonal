;;; probe-multi-tabs.lisp — 铺几个名字各不相同、各有内容的缓冲区，留着给真鼠标点标签用。
;;;
;;;   ./repl-eval.sh climacs-tools.lisp
;;;   ./repl-eval.sh probe-multi-tabs.lisp
;;;
;;; 新缓冲区的名字走 `MAKE-NEW-BUFFER`（**不重复**）：ESCLADOS 给每个新缓冲区的默认名字
;;; 都是 `*scratch*`，而菜单栏是按**名字**往 `buffers-table` 里加条目的 —— 两个同名缓冲区
;;; 会让 `ADD-MENU-ITEM-TO-COMMAND-TABLE` 抛 `COMMAND-ALREADY-PRESENT`（实测：REPL 直接
;;; 掉进调试器，frame 里留下两个 `*scratch*`）。现在第二个叫 `*scratch*<2>`，见
;;; `TAB-BAR.LISP` 的 `UNIQUE-BUFFER-NAME`。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(defun in-frame (thunk) (on-frame-result thunk *frame*))
(defun name-of (buffer) (eikonal.esclados.utils:name buffer))

;;; 先把 frame 里**已经重名**的那些改掉：这个坑修掉之前留下的 frame 可能还有两个
;;; `*scratch*`，而不改的话第一次菜单刷新就会报错（REFRESH-BUFFER-MENU 遍历所有缓冲区）。
;;; 得用真访问器 `(SETF EIKONAL.ESCLADOS.UTILS:NAME)` —— NAME-OF 是只读的。
(in-frame
 (lambda ()
   (let ((seen '()))
     (dolist (buffer (eikonal.esclados.frame:buffers *frame*))
       (let ((name (name-of buffer)))
         (if (member name seen :test #'string=)
             (setf (eikonal.esclados.utils:name buffer) (format nil "~a-2" name))
             (push name seen)))))))

;;; 再铺三个。**正文用「合成按键」写**（PUSH-KEY → 命令循环 → COM-INSERT-ITEM）——
;;; 这是唯一一条既把内容写进缓冲区、又让**分析器的度量布局跟着更新**的路：
;;;   * `INSERT-DOCUMENT` 直接改缓冲区，**不更新布局** → 屏幕上一片空白（实测：标签栏
;;;     上 gamma 是白底、正文全白），见 dev/README「约定与坑」第 3 条；
;;;   * `INSERT-TEXT`（climacs-tools）走 `EXECUTE-FRAME-COMMAND`，而从**别的进程**推的
;;;     命令不会立刻执行 —— 实测 `ON-FRAME-RESULT 超时`（30 秒），还把 REPL 打进调试器。
;;; 每块只敲三个小写字母，够在标签之间一眼区分就行。
(dolist (pair '(("alpha" . "aaa") ("beta" . "bbb") ("gamma" . "ggg")))
  (in-frame (lambda ()
              (eikonal.clim.base::show-buffer
               (eikonal.clim.base::make-new-buffer *frame* (car pair)) *frame*)))
  (sleep 1)
  (loop for char across (cdr pair)
        do (push-key char 0 *frame*)
           (sleep 0.5))
  (sleep 1))

;; 推一次重绘，把光标也画上。
(push-key #\l eikonal.clim:+control-key+ *frame*)
(sleep 2)

(format t "~&@@@ 标签：~s~%" (mapcar #'name-of (eikonal.esclados.frame:buffers *frame*)))
(format t "~&@@@ 窗格上显示：~a~%"
        (name-of (in-frame (lambda () (eikonal.esclados.frame:current-buffer)))))
(format t "~&@@@ 每个标签的位置（名字 x1 y1 x2 y2）：~s~%"
        (mapcar (lambda (region) (cons (name-of (first region)) (rest region)))
                (in-frame (lambda () (eikonal.clim.base::tab-regions (find-tab-bar *frame*))))))
(format t "~&@@@ DONE~%")
(finish-output)
