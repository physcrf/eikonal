;;; 审计：聊天面板里助手回答的标题（「大字」）走黑体，**无窗**。
;;;
;;; 用户 2026-10-13 要求「回复里面的大字应该用黑体」。面板正文的汉字走 McCLIM 那个全局
;;; 回退字体 GBSN00LP（宋体），而标题原来只是放大、族随正文，所以放大的汉字仍是宋体。
;;; 改动把一份纯 .ttf 黑体（LXGW Neo XiHei，简繁都收）注册成 :HEI 族，只给标题用。
;;; 这份审计不开窗就把它钉住：
;;;
;;;   1. :HEI 族真的注册上了，五个 face（roman / bold / italic / 两个 bold+italic）
;;;      都指到那份 .ttf；
;;;   2. 标题 run 的样式族是 :HEI、字号是放大那档；正文 run 不给 FAMILY，族仍是 :FIX
;;;      （没被牵连）；
;;;   3. RasterImage 后端下，同一个「中」用标题样式与正文回退宋体画出来**位图不同**
;;;      （证明确实换了字体，不是悄悄回退），且两边都真有墨迹（不是空框）；
;;;   4. 标题里嵌 `**加粗**`（:BOLD face）也能映射，不会报「can't map the text style」。
;;;
;;;   sbcl --non-interactive --load check-chat-heading-font.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t)
  (ql:quickload "eikonal.mcclim.raster.image" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun hei-entry (face)
  (assoc (list :hei face) eikonal.mcclim.truetype:*families/faces* :test #'equal))

(defun render-glyph (text-style char)
  "把 CHAR 用 TEXT-STYLE 画成一张 60x60 的位图，返回那个 pattern。"
  (eikonal.mcclim.raster.image:with-output-to-rgba-pattern (stream :width 60 :height 60)
    (eikonal.clim:draw-text* stream (string char) 6 46 :text-style text-style)))

(defun pattern-ink-p (pattern)
  "这张位图里有没有不是全透明的像素（证明真画了东西，不是空框）。"
  (let ((array (climi::pattern-array pattern)))
    (loop for i below (array-total-size array)
          thereis (plusp (ldb (byte 8 24) (row-major-aref array i))))))

(defun measure-width (text-style text)
  "用 TEXT-STYLE 量 TEXT 的宽度（RasterImage 后端，量之前会真的做一次字体映射）。"
  (let ((width nil))
    (eikonal.mcclim.raster.image:with-output-to-rgba-pattern (stream :width 200 :height 60)
      (eikonal.clim:with-drawing-options (stream :text-style text-style)
        (setf width (eikonal.clim:stream-string-width stream text))))
    width))

;;; ---------------------------------------------------------------------------
;;; 1. :HEI 族注册上了，五个 face 都指到黑体 .ttf
;;; ---------------------------------------------------------------------------

(check ":HEI 族已注册（*CHAT-HEADING-FONT-FAMILY* 是 :HEI）"
       (eq eikonal.clim.base::*chat-heading-font-family* :hei)
       (format nil "~s" eikonal.clim.base::*chat-heading-font-family*))

(dolist (face '(:roman :bold :italic (:bold :italic) (:italic :bold)))
  (let* ((entry (hei-entry face))
         (path (and entry (cdr entry))))
    (check (format nil ":HEI 的 ~s face 指到黑体 .ttf" face)
           (and path (search "LXGWNeoXiHei" (namestring path)))
           (format nil "~s" path))))

;;; ---------------------------------------------------------------------------
;;; 2. 标题 run 换族、正文 run 不换
;;; ---------------------------------------------------------------------------

(let* ((base (eikonal.clim:make-text-style :fix :roman 26))
       (heading (eikonal.clim.base::chat-markdown-run-style
                 '(:text "标题") base 34 eikonal.clim.base::*chat-heading-font-family*))
       (body (eikonal.clim.base::chat-markdown-run-style
              '(:text "正文") base)))
  (check "标题 run 的族是 :HEI、字号是放大后的 34"
         (and (eq (eikonal.clim:text-style-family heading) :hei)
              (eql (eikonal.clim:text-style-size heading) 34))
         (format nil "~s" heading))
  (check "正文 run（不给 FAMILY）的族仍是 :FIX，没被牵连"
         (eq (eikonal.clim:text-style-family body) :fix)
         (format nil "~s" body)))

;;; ---------------------------------------------------------------------------
;;; 3. 真字体：标题黑体与正文回退宋体画出来的「中」位图不同、都有墨迹
;;; ---------------------------------------------------------------------------

(let* ((body-style (eikonal.clim:make-text-style :fix :roman 34))
       (heading-style (eikonal.clim:make-text-style :hei :roman 34))
       (body-cjk (render-glyph body-style #\中))
       (heading-cjk (render-glyph heading-style #\中)))
  (check "正文的「中」真画出来了（回退宋体有墨迹）"
         (pattern-ink-p body-cjk))
  (check "标题的「中」真画出来了（黑体有墨迹）"
         (pattern-ink-p heading-cjk))
  (check "同一个「中」：标题黑体与正文回退宋体的位图不同"
         (not (equalp (climi::pattern-array body-cjk)
                      (climi::pattern-array heading-cjk)))))

;;; ---------------------------------------------------------------------------
;;; 4. 标题里的 :BOLD / :ITALIC face 都映射得开（`**加粗**` 不炸）
;;; ---------------------------------------------------------------------------

(dolist (face '(:roman :bold :italic (:bold :italic) (:italic :bold)))
  (check (format nil "标题用 ~s face 能映射" face)
         (handler-case
             (progn (measure-width (eikonal.clim:make-text-style :hei face 34) "中") t)
           (error (c) (format t "~&@@@   ~a~%" c) nil))))

(check "标题里嵌 `**加粗**` 的 run 能映射（走的是 :HEI :BOLD）"
       (handler-case
           (let* ((base (eikonal.clim:make-text-style :fix :roman 26))
                  (style (eikonal.clim.base::chat-markdown-run-style
                          '(:text "加粗" :bold t) base 34
                          eikonal.clim.base::*chat-heading-font-family*)))
             (and (eq (eikonal.clim:text-style-family style) :hei)
                  (measure-width style "加粗")
                  t))
         (error (c) (format t "~&@@@   ~a~%" c) nil)))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
