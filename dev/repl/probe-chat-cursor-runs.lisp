;;; 输出面板光标：一行里有行内代码 / 粗体（多条文本 run）时，左右按字走不能卡住。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-chat-cursor-runs.lisp
;;;
;;; 2026-10-20 用户报「有些地方，例如『风格检查0问题』那里左移不动，然后突然飞到前面去」。
;;; 根因在 CHAT-TRANSCRIPT-COLUMN-CELL：它把一行里的文本 run 串起来时，`base` 每段只加 1，
;;; 不是加那一段的字数。于是从第二段 run 起，每个列号都算到「行尾」那一支 —— 方块停在行尾
;;; x 不动；一路按左把列号减到第一段末尾，才终于落进第一段，方块一下跳回前面。
;;; 只有**多段 run**的行会中招（行内代码、粗体、链接），纯文字一行只有一段，所以之前的
;;; probe-chat-transcript-cursor.lisp 没照到。
;;;
;;; 这里造一条与用户那句同形（代码段 + 普通文字交替）的消息，把光标放到行尾，一列一列往
;;; 左走，要求每一步的 x 都严格变小；再往右走回来，要求每一步严格变大。卡住（x 不变）或
;;; 跳回去（后面某列 x 反而更小）都会在这里现形。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-cursor-runs-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.render" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "cursor runs probe")
(loop repeat 80
      until (and *eikonal* (eikonal.editor.base::frame-chat-transcript *eikonal*))
      do (sleep 0.5))
(sleep 3)

(defparameter *pane* (eikonal.editor.base::frame-chat-transcript *eikonal*))
(defparameter *session* (eikonal.editor.base::frame-chat-session *eikonal*))

;;; ---------------------------------------------------------------------------
;;; 一条与用户报的那句同形的消息：代码 → 普通字 → 代码 → 普通字，一行里至少四段 run
;;; ---------------------------------------------------------------------------

(setf (eikonal.chat:chat-session-state *session*) :idle)
(setf (eikonal.chat::%chat-message-list *session*) nil)
(eikonal.chat:chat-append-message
 *session* :assistant
 "`check-chat-status` 26/26、`check-all` 返回 `CHECK-ALL-OK`、风格检查 0 问题。"
 :kind :text)
(eikonal.editor.base::refresh-chat-transcript *eikonal*)
(sleep 1.5)

(defun line-text (line)
  (with-output-to-string (out)
    (dolist (run (eikonal.editor.base::chat-transcript-line-runs line))
      (write-string (eikonal.editor.base::chat-transcript-run-string run) out))))

(defun cursor-cell ()
  (multiple-value-bind (x y height width char)
      (eikonal.editor.base::chat-transcript-cursor-cell *pane* *eikonal*)
    (declare (ignore y height))
    (values x width char)))

(defun cursor-column ()
  (eikonal.editor.base::frame-chat-transcript-cursor-column *eikonal*))

;;; 把光标放到含「风格检查」那一行的行尾。
(multiple-value-bind (index region)
    (eikonal.editor.base::chat-transcript-current-region *eikonal*)
  (declare (ignore index))
  (let* ((lines (eikonal.editor.base::chat-transcript-item-lines
                 *pane* (third region) (fourth region)))
         (target (loop for i below (length lines)
                       when (search "风格检查" (line-text (aref lines i)))
                         return i))
         (line (and target (aref lines target))))
    (check "找到了含「风格检查」的那一行" (not (null target)) target)
    (check "这一行由多段 run 组成（用户中招的前提）"
           (and line (>= (length (eikonal.editor.base::chat-transcript-line-runs line)) 3))
           (and line (length (eikonal.editor.base::chat-transcript-line-runs line))))
    (when line
      (let ((line-length (eikonal.editor.base::chat-transcript-line-length line)))
        (setf (eikonal.editor.base::frame-chat-transcript-cursor-key *eikonal*) (first region)
              (eikonal.editor.base::frame-chat-transcript-cursor-line *eikonal*) target
              (eikonal.editor.base::frame-chat-transcript-cursor-column *eikonal*) line-length)
        (eikonal.editor.base::chat-transcript-focus *eikonal*)
        (sleep 0.5)

        ;; 从行尾一路往左走到行首，记下每一步的 (列 x 字)。
        (let ((seen '()))
          (loop
            (multiple-value-bind (x width char) (cursor-cell)
              (declare (ignore width))
              (push (list (cursor-column) x char) seen))
            (when (zerop (cursor-column)) (return))
            (eikonal.editor.base::chat-transcript-move *eikonal* :left))
          ;; PUSH 出来的已经是「列 0 → 行尾」的顺序（每步更小的列被推到表头），别再反转。
          (let ((bad (loop for (a b) on seen
                           while b
                           when (>= (second a) (second b))
                             collect (list (first a) (second a) (first b) (second b)))))
            (check "从行尾往左，每一步的 x 都严格变小（没有卡住）"
                   (null bad)
                   (format nil "~d 步，坏点 ~d 个（前 3：~s）" (length seen) (length bad)
                           (subseq bad 0 (min 3 (length bad))))))
          (check "一直走得到行首（第 0 列）"
                 (zerop (first (car seen)))
                 (first (car seen)))
          (check "行尾那一步是空格宽的方块（没有字）"
                 (null (third (car (last seen))))
                 (third (car (last seen))))
          (check "除了行尾，每一列都取到了自己的字（不是全 nil）"
                 (every #'third (butlast seen))
                 (count nil (butlast seen) :key #'third)))

        ;; 再往右走回行尾：每一步的 x 也必须严格变大。
        (let ((seen '()))
          (loop
            (multiple-value-bind (x width char) (cursor-cell)
              (declare (ignore width char))
              (push (list (cursor-column) x) seen))
            (when (= (cursor-column) line-length) (return))
            (eikonal.editor.base::chat-transcript-move *eikonal* :right))
          (setf seen (nreverse seen))
          (let ((bad (loop for (a b) on seen
                           while b
                           when (>= (second a) (second b))
                             collect (list (first a) (second a) (first b) (second b)))))
            (check "再往右走回行尾，每一步的 x 都严格变大"
                   (null bad)
                   (format nil "~d 步，坏点 ~d 个" (length seen) (length bad)))))))))

(format t "~&@@@ ~d/~d 通过~%" (- *checks* *failures*) *checks*)
(finish-output)
