;;; check-chats-row-fill.lisp --- *Chats* 的行是铺满可用宽的「无限宽的行」。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-chats-row-fill.lisp
;;;
;;; 用户 2026-12-25：「list-chats 的一行按无限宽度的行来，整体观感搞现代化一点」；
;;; 随后要求去掉行首箭头/状态点、行间不留缝、用蓝底显示光标选择，再要求
;;; 「每一行的内容栏宽度对齐，如果太长就用省略号」。
;;; 这里盯六件会回退的事：
;;;   * 行底色铺到工作区的右沿（不是按这行文字宽度截出来的卡片）；
;;;   * 标题/工作区超长时用 `…` 收进固定列宽，各列的起点对齐（跨工作区名）；
;;;   * 时间列完整显示（不被省略号误截）；
;;;   * 对话名称用常规字重（不加粗）；
;;;   * 光标选择的行是 choice-selected 整行蓝底，未选中的行是 surface-1；
;;;   * 所有相邻对话之间没有页面底色的缝。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-chats-fill-~a/" (random 1000000)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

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

(defun pattern-pixel (pattern x y)
  ;; pattern 像素是 0xAARRGGBB；这里只比较 RGB。
  (logand #xFFFFFF (aref (climi::pattern-array pattern) y x)))

(defun ink-pixel (ink)
  (multiple-value-bind (red green blue)
      (eikonal.clim:color-rgb ink)
    (+ (ash (round (* 255 red)) 16)
       (ash (round (* 255 green)) 8)
       (round (* 255 blue)))))

(eikonal.theme:load-theme :eikonal-light)

(let* ((anchor (uiop:ensure-directory-pathname
                "/home/crf/.quicklisp/local-projects/eikonal/"))
       (long-title
         "这是一个很长很长的对话标题，用来确认清单不会把它截断")
       (long-prefix "这是一个很长很长的对话标题")
       (short-title "短标题")
       (long-anchor
         (uiop:ensure-directory-pathname
          "/home/crf/.quicklisp/local-projects/this-is-a-very-long-workspace-name/"))
       (long-workspace-title "长工作区名字的行")
       (sessions
         (list (eikonal.chat:make-chat-session
                :id "row-fill-long" :anchor anchor :last-active-at 200)
               (eikonal.chat:make-chat-session
                :id "row-fill-short" :anchor anchor :last-active-at 100))))
  (dolist (session sessions)
    (setf (eikonal.chat:chat-session-title session)
          (if (eq session (first sessions)) long-title short-title))
    (eikonal.chat:register-chat-session session))
  (let ((session (eikonal.chat:make-chat-session
                  :id "row-fill-long-workspace" :anchor long-anchor
                  :last-active-at 50)))
    (setf (eikonal.chat:chat-session-title session) long-workspace-title)
    (eikonal.chat:register-chat-session session))
  ;; 没有帧时 *APPLICATION-FRAME* 可能是默认应用；清单渲染要看到 NIL。
  (let* ((eikonal.clim:*application-frame* nil)
         (buffer (eikonal.editor.chat::ensure-chats-buffer)))
    (setf (eikonal.editor.chat::chats-list-anchor buffer) anchor
          (eikonal.editor.chat::chats-list-scope buffer) :all)
    (eikonal.editor.chat:chats-render buffer)
    (let ((row-line (eikonal.buffer:text-document-line-text buffer 1)))
      (check "长标题用省略号收进标题列"
             (and (search long-prefix row-line)
                  (search "…" row-line)
                  (not (search long-title row-line)))
             (format nil "line=~s" row-line)))
    ;; 光标放到第一条对话再重画：行底色应换成 choice-selected。
    (eikonal.text.editing:move-cursor-to-line
     (eikonal.text.editing:point buffer) 1 0)
    (eikonal.editor.chat:chats-render buffer)
    (let* ((width 900)
           (draw-x 12)
           (draw-y 12)
           (available-width (- width (* 2 draw-x)))
           (pattern nil)
           (layout nil))
      (setf pattern
            (eikonal.clim.extensions:with-output-to-drawing-stream
                (stream :raster :pattern :width width :height 300)
              (let* ((page-ink (or (eikonal.theme:face-background-ink :default nil)
                                   (eikonal.clim:make-rgb-color 1.0 1.0 1.0)))
                     (foreground
                       (or (eikonal.theme:face-ink :default :foreground nil)
                           (eikonal.clim:make-rgb-color 0.0 0.0 0.0))))
                (eikonal.clim:draw-rectangle* stream 0 0 width 300
                                              :filled t :ink page-ink)
                (setf (eikonal.clim:medium-background stream) page-ink
                      (eikonal.clim:medium-foreground stream) foreground)
                (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
                       (eikonal.editor.surface:*document-surface-style-stream* stream)
                       (eikonal.editor.base::*font-size*
                         (let ((size (eikonal.clim:text-style-size
                                      (eikonal.clim:medium-text-style stream))))
                           (if (numberp size)
                               size
                               eikonal.editor.base::+base-font-size+)))
                       (eikonal.editor.surface:*document-surface-style-base-context*
                         (eikonal.typesetting.clim::make-render-context
                          :text-style
                          (eikonal.editor.surface:document-surface-base-text-style
                           stream)
                          :ink foreground)))
                  (setf layout
                        (eikonal.typesetting:typeset-document
                         buffer metrics :width available-width
                         :style-context
                         #'eikonal.editor.surface:document-surface-style-context
                         :paragraph-style
                         #'eikonal.editor.surface:document-surface-default-paragraph-style))
                  (eikonal.editor.base:paint-typeset-layout
                   layout stream :x draw-x :y draw-y)))))
      (let* ((surface-pixel (ink-pixel
                             (eikonal.theme:face-background-ink :surface-1 nil)))
             (selected-pixel (ink-pixel
                              (eikonal.theme:face-background-ink
                               :choice-selected nil)))
             (page-pixel (ink-pixel
                          (eikonal.theme:face-background-ink :default nil)))
             (lines (coerce (eikonal.typesetting:layout-lines layout) 'list))
             (long-line (find-if (lambda (line)
                                   (search long-prefix (line-text line)))
                                 lines))
             (short-line (find-if (lambda (line)
                                    (search short-title (line-text line)))
                                  lines))
             (long-workspace-line
               (find-if (lambda (line)
                          (search long-workspace-title (line-text line)))
                        lines))
             (checked 0))
        (dolist (entry (list (cons "长标题" long-line)
                             (cons short-title short-line)
                             (cons "长工作区" long-workspace-line)))
          (let* ((label (car entry))
                 (line (cdr entry))
                 (right-x (+ draw-x available-width -8))
                 (mid-y (and line
                             (round (+ draw-y
                                       (eikonal.typesetting:line-box-y line)
                                       (/ (+ (eikonal.typesetting:line-box-ascent
                                              line)
                                             (eikonal.typesetting:line-box-descent
                                              line))
                                          2))))))
            (when (and line mid-y)
              (let ((pixel (pattern-pixel pattern right-x mid-y))
                    (expected (if (eq line long-line)
                                  selected-pixel
                                  surface-pixel)))
                (check (format nil "「~a」的行底色铺到右沿" label)
                       (eql pixel expected)
                       (format nil "x=~d y=~d pixel=~8,'0x expected=~8,'0x page=~8,'0x"
                               right-x mid-y pixel expected page-pixel)))
              (check (format nil "「~a」右沿用页面底色作对照" label)
                     (not (eql page-pixel surface-pixel))
                     (format nil "page=~8,'0x" page-pixel))
              (incf checked))))
        (when long-line
          (let* ((title-box (find-if
                             (lambda (box)
                               (and (eikonal.typesetting:text-box-p box)
                                    (search "这" (eikonal.typesetting:text-box-string
                                                 box))))
                             (eikonal.typesetting:line-box-boxes long-line)))
                 (title-face (and title-box
                                  (eikonal.clim:text-style-face
                                   (eikonal.typesetting:text-box-style
                                    title-box)))))
            (check "对话名称不加粗"
                   (and title-box
                        (not (member title-face '(:bold :bold-italic))))
                   (format nil "face=~s" title-face))))
        (when (and long-line short-line)
          (let* ((last-line (or long-workspace-line short-line))
                 (right-x (+ draw-x available-width -8))
                 (top (round (+ draw-y
                                (eikonal.typesetting:line-box-y long-line))))
                 (bottom (round (+ draw-y
                                   (eikonal.typesetting:line-box-y last-line)
                                   (eikonal.typesetting:line-box-ascent last-line)
                                   (eikonal.typesetting:line-box-descent last-line))))
                 (gaps (loop for y from (+ top 2) below (- bottom 2)
                             for pixel = (pattern-pixel pattern right-x y)
                             when (eql pixel page-pixel)
                               collect (list y pixel))))
            (check "所有相邻对话之间没有页面底色缝"
                   (null gaps)
                   (format nil "x=~d y=~d..~d gaps=~s"
                           right-x top bottom gaps)))
          (when long-workspace-line
            (check "工作区超长时也用省略号"
                   (search "this-is-a-very…" (line-text long-workspace-line))
                   (format nil "line=~s" (line-text long-workspace-line))))
          (let* ((rows (remove nil (list long-line short-line long-workspace-line)))
                 (workspace-xs
                   (mapcar (lambda (line)
                             (line-box-x
                              line
                              (if (eq line long-workspace-line)
                                  "this-is-a-very"
                                  "eikonal")
                              :exact (not (eq line long-workspace-line))))
                           rows))
                 (date-xs
                   (mapcar (lambda (line)
                             (line-box-x line "01-01" :exact t))
                           rows))
                 (count-xs
                   (mapcar (lambda (line)
                             (line-box-x line "0" :exact t))
                           rows)))
            (flet ((aligned-p (xs)
                     (and (every #'numberp xs)
                          (< (apply #'max xs)
                             (+ (apply #'min xs) 0.5))))
                   (show (xs)
                     (format nil "~{~@[~,1f~]~^ ~}" xs)))
              (check "不同工作区名的工区列起点对齐"
                     (aligned-p workspace-xs) (show workspace-xs))
              (check "时间列对齐"
                     (aligned-p date-xs) (show date-xs))
              (check "条数列对齐"
                     (aligned-p count-xs) (show count-xs))))
          (check "时间列完整显示（不被省略号误截）"
                 (and (search (eikonal.editor.chat:chats-time-label 200)
                              (line-text long-line))
                      (search (eikonal.editor.chat:chats-time-label 100)
                              (line-text short-line))
                      (or (null long-workspace-line)
                          (search (eikonal.editor.chat:chats-time-label 50)
                                  (line-text long-workspace-line))))
                 (format nil "长=~s 短=~s"
                         (line-text long-line)
                         (line-text short-line))))
        (check "三条对话的行都检查到了" (= checked 3)
               (format nil "checked=~d" checked))))))

(format t "~&@@@ 对话清单整行底色探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CHATS-ROW-FILL-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHATS-ROW-FILL-FAILED~%") (uiop:quit 1)))
