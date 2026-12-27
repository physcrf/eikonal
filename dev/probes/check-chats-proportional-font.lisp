;;; check-chats-proportional-font.lisp --- 正文用比例字体时，清单仍整页铺满且列对齐。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-chats-proportional-font.lisp
;;;
;;; 用户 2026-12-27 报告：打开清单只占页面中间一列，列也不对齐。复现条件是正文族
;;; 设成比例字体（例如 config 里的 HarmonyOS Sans SC :metrics :proportional）：
;;;   * 清单缓冲区会被 60em 阅读版心居中/封顶，wrap-width 只剩 1080，左边让出
;;;     一大块，看起来只有「中间一点」；
;;;   * :FIX 被正文族换成比例字，按显示列补空格就不再等于像素网格，标题长短不同
;;;     就把后面几列推来推去。
;;; 这里把正文设成 Noto Sans CJK SC 比例族，开真实离屏 frame，确认清单列用独立的
;;; :CHATS-GRID（Noto Sans Mono CJK SC）网格字体、甩开阅读版心、各列对齐。
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-chats-prop-~a/" (random 1000000)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

;; 复现：正文是比例字体，:FIX 不再是等宽网格。
(eikonal.editor.base:set-body-font-family "Noto Sans CJK SC" :metrics :proportional)

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun line-text (line)
  (with-output-to-string (out)
    (dolist (box (eikonal.typesetting:line-box-boxes line))
      (when (eikonal.typesetting:text-box-p box)
        (write-string (eikonal.typesetting:text-box-string box) out)))))

(defun line-box-x (line needle &key exact)
  "LINE 里第一个文字盒（文本为 NEEDLE 或包含它）的左缘 x；找不到给 NIL。"
  (let ((box (find-if (lambda (box)
                        (and (eikonal.typesetting:text-box-p box)
                             (let ((text (eikonal.typesetting:text-box-string box)))
                               (if exact
                                   (string= text needle)
                                   (search needle text)))))
                      (eikonal.typesetting:line-box-boxes line))))
    (and box (eikonal.typesetting:box-x box))))

(defun line-box-family (line needle)
  "LINE 里第一个包含 NEEDLE 的文字盒用的字体族；找不到给 NIL。"
  (let ((box (find-if (lambda (box)
                        (and (eikonal.typesetting:text-box-p box)
                             (search needle
                                     (eikonal.typesetting:text-box-string box))))
                      (eikonal.typesetting:line-box-boxes line))))
    (and box
         (eikonal.clim:text-style-family
          (eikonal.typesetting:text-box-style box)))))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-chats-proportional-font :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (anchor (eikonal.editor.chat::frame-chat-anchor frame))
             (pane-before (eikonal.editor.surface:document-surface-pane-of-frame frame))
             (cap-before (and pane-before
                              (eikonal.editor.surface:document-surface-measure-cap-p
                               pane-before)))
             (long-title "这是一个很长很长的对话标题，用来确认清单不会把它截断")
             (long-prefix "这是一个很长很长的对话标题")
             (short-title "短标题")
             (long-anchor (uiop:ensure-directory-pathname
                           "/home/crf/.quicklisp/local-projects/this-is-a-very-long-workspace-name/"))
             (long-workspace-title "长工作区名字的行"))
        (flet ((add-session (id title last-active anchor)
                 (let ((session (eikonal.chat:make-chat-session
                                 :id id :anchor anchor :last-active-at last-active)))
                   (setf (eikonal.chat:chat-session-title session) title)
                   (eikonal.chat:register-chat-session session)
                   session)))
          (add-session "probe-prop-long" long-title 300 anchor)
          (add-session "probe-prop-short" short-title 200 anchor)
          (add-session "probe-prop-long-ws" long-workspace-title 100 long-anchor))
        (eikonal.clim:execute-frame-command
         frame '(eikonal.editor.chat::com-list-chats))
        (let ((buffer (eikonal.editor.chat:find-chats-buffer frame)))
          (setf (eikonal.editor.chat::chats-list-scope buffer) :all)
          (eikonal.editor.chat:chats-render buffer)
          (eikonal.clim:redisplay-frame-panes frame :force-p t)
          (sleep 0.3)
          (let* ((pane (eikonal.editor.surface:document-surface-pane-of-frame frame))
                 (cap-after (and pane
                                 (eikonal.editor.surface:document-surface-measure-cap-p
                                  pane)))
                 (pane-width (and pane
                                  (round (eikonal.clim:bounding-rectangle-width pane))))
                 (wrap-width (and pane
                                  (eikonal.editor.surface:document-surface-wrap-width pane)))
                 (origin-x (and pane
                                (eikonal.editor.surface:document-surface-content-origin-x
                                 pane)))
                 (layout (and pane
                              (or (eikonal.editor.surface:document-surface-pane-layout pane)
                                  (ignore-errors
                                    (eikonal.editor.surface::document-surface-layout
                                     pane)))))
                 (lines (and layout
                             (coerce (eikonal.typesetting:layout-lines layout) 'list)))
                 (long-line (find-if (lambda (line)
                                       (search long-prefix (cl-user::line-text line)))
                                     lines))
                 (short-line (find-if (lambda (line)
                                        (search short-title (cl-user::line-text line)))
                                      lines))
                 (long-workspace-line
                   (find-if (lambda (line)
                              (search long-workspace-title
                                      (cl-user::line-text line)))
                            lines))
                 (rows (remove nil (list long-line short-line
                                         long-workspace-line))))
            (setf cl-user::*out*
                  (list
                   :cap-before cap-before
                   :cap-after cap-after
                   :profile-metrics
                   (eikonal.editor.base:font-profile-metrics
                    (eikonal.editor.base:font-profile :fix))
                   :grid-family (eikonal.editor.base:chats-grid-font-family)
                   :pane-width pane-width
                   :wrap-width wrap-width
                   :origin-x origin-x
                   :title-family (and short-line
                                      (cl-user::line-box-family short-line "短"))
                   :workspace-family (and short-line
                                          (cl-user::line-box-family short-line "eikonal"))
                   :workspace-xs
                   (mapcar (lambda (line)
                             (cl-user::line-box-x
                              line
                              (if (eq line long-workspace-line)
                                  "this-is-a-very"
                                  "eikonal")
                              :exact (not (eq line long-workspace-line))))
                           rows)
                   :date-xs
                   (mapcar (lambda (line)
                             (cl-user::line-box-x line "01-01" :exact t))
                           rows)
                   :count-xs
                   (mapcar (lambda (line)
                             (cl-user::line-box-x line "0" :exact t))
                           rows)
                   :long-line-text (and long-line (cl-user::line-text long-line))
                   :long-workspace-line-text
                   (and long-workspace-line
                        (cl-user::line-text long-workspace-line)))))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (eikonal.editor.base::restore-window-size-at-startup (list 1424 1021))
                (setf *frame* (eikonal.editor.api:make-editor-frame
                               :width 1424 :height 1021))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chats proportional font probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (sleep 0.5)
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-chats-proportional-font))
       (wait-until (lambda () (or *out* *error*)) :seconds 20)
       (check "对话清单探针无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (let ((cap-before (getf *out* :cap-before))
               (cap-after (getf *out* :cap-after))
               (pane-width (getf *out* :pane-width))
               (wrap-width (getf *out* :wrap-width))
               (origin-x (getf *out* :origin-x)))
           (format t "~&@@@ 状态 = ~s~%" *out*)
           (check "正文 profile 确实是比例字体"
                  (eq :proportional (getf *out* :profile-metrics))
                  (format nil "~s" (getf *out* :profile-metrics)))
           (check "网格字体用的是 :CHATS-GRID"
                  (eq :chats-grid (getf *out* :grid-family))
                  (format nil "~s" (getf *out* :grid-family)))
           (check "打开清单前没有关掉阅读版心"
                  (not (null cap-before))
                  (format nil "before=~s" cap-before))
           (check "打开清单后关掉 60em 阅读版心"
                  (null cap-after)
                  (format nil "after=~s" cap-after))
           (check "清单铺满窗格（不被版心居中）"
                  (and (numberp pane-width)
                       (> pane-width 1300)
                       (numberp wrap-width)
                       (> wrap-width 1200)
                       (numberp origin-x)
                       (< origin-x 100))
                  (format nil "pane=~s wrap=~s origin=~s"
                          pane-width wrap-width origin-x))
           (check "标题和列用 :CHATS-GRID 网格字体"
                  (and (eq :chats-grid (getf *out* :title-family))
                       (eq :chats-grid (getf *out* :workspace-family)))
                  (format nil "title=~s workspace=~s"
                          (getf *out* :title-family)
                          (getf *out* :workspace-family)))
           (flet ((aligned-p (xs)
                    (and (every #'numberp xs)
                         (< (apply #'max xs)
                            (+ (apply #'min xs) 0.5)))))
             (check "不同标题/工作区的工作区列起点对齐"
                    (aligned-p (getf *out* :workspace-xs))
                    (format nil "~s" (getf *out* :workspace-xs)))
             (check "时间列对齐"
                    (aligned-p (getf *out* :date-xs))
                    (format nil "~s" (getf *out* :date-xs)))
             (check "条数列对齐"
                    (aligned-p (getf *out* :count-xs))
                    (format nil "~s" (getf *out* :count-xs))))
           (check "长标题用省略号收进标题列"
                  (and (search "…" (or (getf *out* :long-line-text) ""))
                       t)
                  (format nil "~s" (getf *out* :long-line-text)))
           (check "长工作区用省略号收进工作区列"
                  (and (search "this-is-a-very…"
                               (or (getf *out* :long-workspace-line-text) ""))
                       t)
                  (format nil "~s" (getf *out* :long-workspace-line-text)))))
       (format t "~&@@@ CHATS-PROPORTIONAL-FONT：检查数 = ~d，失败数 = ~d~%"
               *checks* *failures*)
       (finish-output))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))
(uiop:quit (if (zerop *failures*) 0 1))
