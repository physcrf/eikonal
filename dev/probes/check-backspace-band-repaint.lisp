;;; check-backspace-band-repaint.lisp --- 退格只重画变了的行带，不整页重录。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-backspace-band-repaint.lisp
;;;
;;; 用户 2026-12-24：「按 backspace 删除卡顿」。一次退格以前走整块刷新：把当前页的显示
;;; 记录整段重录、再把可见带重放一遍（derivations.eikon 这种长页实测一个键 ~400ms）。
;;; 契约（本探针）：
;;;   * 退格后 pane 的 output history 不被重建（记录对象还是原来那几个）——没有重录整页；
;;;   * 退格后的像素与随后一次整块刷新后的像素完全一致——局域重画没留下残影。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)
(defvar *error* nil)
(defvar *probe-file* nil)
(defvar *before* nil)

(cl:in-package #:eikonal.editor.base)

(defun probe-bs-snapshot ()
  "把窗口后端的帧缓冲拷一份出来（整窗像素）。"
  (let* ((top (eikonal.clim:frame-top-level-sheet eikonal.clim:*application-frame*))
         (mirror (or (eikonal.clim:sheet-direct-mirror top)
                     (eikonal.clim:sheet-mirrored-ancestor top)))
         (image (and mirror (eikonal.clim.render:image-mirror-image mirror)))
         (array (and image (eikonal.clim.extensions:pattern-array image)))
         (width (and array (array-dimension array 1)))
         (height (and array (array-dimension array 0))))
    (when array
      (let ((copy (make-array (list height width))))
        (dotimes (y height)
          (dotimes (x width)
            (setf (aref copy y x) (aref array y x))))
        (list :width width :height height :pixels copy)))))

(defun probe-bs-pixel-diff (first second)
  (let* ((a (getf first :pixels))
         (b (getf second :pixels))
         (width (getf first :width))
         (height (getf first :height))
         (count 0)
         (rows (make-hash-table))
         (x0 nil) (y0 nil) (x1 nil) (y1 nil))
    (dotimes (y height)
      (dotimes (x width)
        (unless (= (logand (aref a y x) #xffffff)
                   (logand (aref b y x) #xffffff))
          (incf count)
          (incf (gethash y rows 0))
          (setf x0 (if x0 (min x0 x) x)
                x1 (if x1 (max x1 x) x)
                y0 (if y0 (min y0 y) y)
                y1 (if y1 (max y1 y) y)))))
    (let ((ys (sort (loop for k being the hash-keys of rows collect k) #'<)))
      (list :count count :bbox (and x0 (list x0 y0 x1 y1))
            :diff-rows (length ys)
            :row-range (and ys (list (first ys) (car (last ys))))
            :first-rows (subseq ys 0 (min 8 (length ys)))))))

(defun probe-bs-pane-rect (pane)
  (ignore-errors
    (multiple-value-bind (rx0 ry0 rx1 ry1)
        (eikonal.clim:bounding-rectangle* (eikonal.clim:sheet-region pane))
      (multiple-value-bind (x0 y0)
          (eikonal.clim:transform-position
           (eikonal.clim:sheet-native-transformation pane) 0 0)
        (declare (ignore rx0 ry0))
        (list (round x0) (round y0)
              (round (+ x0 rx1)) (round (+ y0 ry1)))))))

(defun probe-bs-shift-search (a b rect)
  "在窗格矩形里找让 A、B 最像的竖直位移 DY（抽 3 行/3 列采样）。"
  (destructuring-bind (x0 y0 x1 y1) rect
    (let ((best-dy nil) (best (expt 2 30))
          (pa (getf a :pixels)) (pb (getf b :pixels))
          (ha (getf a :height)) (hb (getf b :height)) (wa (getf a :width)))
      (loop for dy from -40 to 40
            do (let ((diff 0))
                 (loop for y from (+ y0 3) below (- y1 3) by 3
                       for yb = (+ y dy)
                       when (and (< y ha) (>= yb 0) (< yb hb))
                         do (loop for x from (+ x0 3) below (min (- x1 3) wa) by 3
                                  unless (= (logand (aref pa y x) #xffffff)
                                            (logand (aref pb yb x) #xffffff))
                                    do (incf diff)))
                 (when (< diff best)
                   (setf best diff best-dy dy))))
      (list :best-dy best-dy :count best
            :samples (* (/ (- (- y1 3) (+ y0 3)) 3) (/ (- (- x1 3) (+ x0 3)) 3))))))

(defun probe-bs-history-identity (pane)
  "pane 输出历史里第一条记录的个数与对象身份（整页重录会把它整批换掉）。"
  (let ((history (eikonal.clim:stream-output-history pane)))
    (when history
      (let (first)
        (eikonal.clim:map-over-output-records
         (lambda (record) (unless first (setf first record)))
         history)
        (list (eikonal.clim:output-record-count history) first)))))

(define-internal-command (com-probe-bs-setup :command-table global-table) ()
  (setf cl-user::*result* nil cl-user::*error* nil cl-user::*before* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*))
        (open-path (namestring cl-user::*probe-file*))
        (sleep 1.0)
        (let* ((pane (eikonal.editor.api:editor-window frame))
               (session (and pane (eikonal.editor.surface:document-surface-session pane)))
               (document (and session (eikonal.base:session-document session))))
          (if (null (and pane session document))
              (setf cl-user::*result* (list :no-document))
              (progn
                ;; 光标挪到页面中部一行里，别停在页首
                (dotimes (i 14)
                  (eikonal.editor.surface:document-surface-move-caret pane :down))
                (dotimes (i 10)
                  (eikonal.editor.surface:document-surface-move-caret pane :right))
                (sleep 0.1)
                (eikonal.editor.surface::document-surface-refresh pane)
                (sleep 0.2)
                (setf cl-user::*before*
                      (list :ident (probe-bs-history-identity pane)
                            :snap (probe-bs-snapshot)
                            :caret (eikonal.editor.surface:document-surface-caret pane)
                            :text-length (length (eikonal.document:document-plain-text
                                                  document))))
                (setf cl-user::*result*
                      (list :setup-ok (getf cl-user::*before* :text-length)))))))
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-bs-verify :command-table global-table) ()
  (setf cl-user::*result* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.editor.api:editor-window frame))
             (session (eikonal.editor.surface:document-surface-session pane))
             (document (eikonal.base:session-document session))
             (before cl-user::*before*)
             (record-p (eikonal.editor.surface::document-surface-content-record-p pane))
             (imm-snap (probe-bs-snapshot))
             (ident (probe-bs-history-identity pane))
             (after-caret (eikonal.editor.surface:document-surface-caret pane))
             (text-length (length (eikonal.document:document-plain-text document)))
             ;; 父提交上没有这条局域重画路（函数不存在）：跳过，让失败落到「历史被重建」那条断言上。
             (re (let ((sym (find-symbol "DOCUMENT-SURFACE-REPAINT-EDIT"
                                         "EIKONAL.EDITOR.SURFACE")))
                   (and sym (fboundp sym) (funcall sym pane))))
             (re-snap (probe-bs-snapshot))
             (scroll-1 (eikonal.editor.surface::document-surface-scroll-value pane))
             (height-1 (eikonal.editor.surface:document-surface-content-height pane)))
        ;; 等一会儿：看看这期间有没有谁把局域重画的像素又盖回去（比如按旧记录重放）
        (sleep 0.6)
        (let ((late-snap (probe-bs-snapshot)))
          ;; 再整块刷新一次：像素应与刚才的局域重画完全一致
          (eikonal.editor.surface::document-surface-refresh pane)
          (sleep 0.2)
          (let* ((full-snap (probe-bs-snapshot)))
            (setf cl-user::*result*
                  (list :count-before (first (getf before :ident))
                        :count-after (first ident)
                        :same-head (and (getf before :ident) ident
                                        (eq (second (getf before :ident)) (second ident)))
                        :moved (not (equalp (getf before :caret) after-caret))
                        :len-before (getf before :text-length)
                        :len-after text-length
                        :diff-imm (and imm-snap full-snap
                                       (probe-bs-pixel-diff imm-snap full-snap))
                        :diff-pre-imm (and (getf before :snap) imm-snap
                                           (probe-bs-pixel-diff (getf before :snap) imm-snap))
                        :shift (and imm-snap full-snap
                                    (probe-bs-shift-search imm-snap full-snap
                                                           (probe-bs-pane-rect pane)))
                        :record-p record-p
                        :scroll (list scroll-1
                                      (eikonal.editor.surface::document-surface-scroll-value pane))
                        :height (list height-1
                                      (eikonal.editor.surface:document-surface-content-height pane))
                        :re re
                        :diff-re-imm (and re-snap imm-snap
                                          (probe-bs-pixel-diff imm-snap re-snap))
                        :diff-late (and late-snap full-snap
                                        (probe-bs-pixel-diff late-snap full-snap))
                        :diff-imm-late (and imm-snap late-snap
                                            (probe-bs-pixel-diff imm-snap late-snap))
                        :snapshot-p (not (null full-snap)))))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 60))
  (loop repeat (round (* seconds 10))
        until (funcall predicate)
        do (sleep 0.1))
  (funcall predicate))

(setf *probe-file*
      (merge-pathnames ".scratch/probe-backspace-band.txt" (uiop:getcwd)))
(ensure-directories-exist *probe-file*)
(with-open-file (out *probe-file* :direction :output :if-exists :supersede)
  (dotimes (i 200)
    (format out "line ~3,'0d: probe text with a long body that wraps across the editor width when the pane is narrow (~d)~%"
            i i)))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "backspace band repaint probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-bs-setup))
       (wait-until (lambda () (or *result* *error*)))
       (cond
         (*error*
          (check "准备阶段没有报错" nil (princ-to-string *error*))
          (setf *error* nil))
         ((not (getf *result* :setup-ok))
          (check "准备阶段拿到文档" nil (format nil "result=~s" *result*)))
         (t
          (setf *result* nil)
          ;; 真实命令路径：退格，然后立刻（同一队列里）取快照
          (eikonal.clim:execute-frame-command
           *frame* '(eikonal.editor.surface::com-document-editor-backspace))
          (eikonal.clim:execute-frame-command *frame*
                                             '(eikonal.editor.base::com-probe-bs-verify))
          (wait-until (lambda () (or *result* *error*)))
          (cond
            (*error*
             (check "退格后验证没有报错" nil (princ-to-string *error*)))
            ((null *result*)
             (check "退格后拿到结果" nil "timeout"))
            (t
             (destructuring-bind (&key count-before count-after same-head moved
                                       len-before len-after diff-imm diff-late
                                       diff-imm-late snapshot-p scroll pane-rect
                                       diff-pre-imm record-p re diff-re-imm
                                       scroll height shift
                                       &allow-other-keys)
                 *result*
               (format t "~&@@@ record-p=~s repaint-edit=~s pre/imm=~s imm/re=~s scroll=~s height=~s shift=~s~%"
                       record-p re
                       (getf diff-pre-imm :count) (getf diff-re-imm :count)
                       scroll height shift)
               (format t "~&@@@ 记录数 ~s -> ~s，文本长度 ~s -> ~s~%"
                       count-before count-after len-before len-after)
               (format t "~&@@@ 像素差 立刻/整块 = ~s ~%@@@ 像素差 稍后/整块 = ~s ~%@@@ 像素差 立刻/稍后 = ~s~%"
                       diff-imm diff-late diff-imm-late)
               (check "退格真的删掉了一个字符"
                      (and moved (= len-after (1- len-before)))
                      (format nil "caret-moved=~s len ~s -> ~s"
                              moved len-before len-after))
               (check "退格后 pane 输出历史没被重建（没有整页重录）"
                      (and same-head (eql count-before count-after))
                      (format nil "count ~s -> ~s same-head=~s"
                              count-before count-after same-head))
               (check "退格刚画完的像素 == 整块刷新后的像素"
                      (and snapshot-p (zerop (or (getf diff-imm :count) 1)))
                      (format nil "picture diff=~s" diff-imm))
               (check "退格后没人把旧记录盖回去（稍后像素仍 == 整块刷新）"
                      (and snapshot-p (zerop (getf diff-imm-late :count)))
                      (format nil "late diff=~s" diff-imm-late))
               (check "页脚/前景没有残影（稍后 == 整块刷新）"
                      (and snapshot-p (zerop (getf diff-late :count)))
                      (format nil "late diff=~s" diff-late))))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 退格局域重画探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ ~:[BACKSPACE-BAND-FAILED~;BACKSPACE-BAND-OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
