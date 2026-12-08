;;; UI 字体：状态栏、顶栏、标签、统计行这些「界面文字」的族。
;;;
;;; 正文（编辑器、聊天、迷你缓冲）是等宽网格，靠逐字等宽定位（见 cjk-font.lisp 与
;;; motion-table.lisp），所以 :FIX 不能动。但界面文字没有网格约束 —— 它一直是拿
;;; 正文字体画的，于是状态栏、按钮、提示、占位全都长着「终端」的脸，这是截图里最
;;; 显老的一条。这里给界面文字单独一个族 :UI，指到比例无衬线 Inter。
;;;
;;; Inter 是 OpenType/CFF（.otf 头是 OTTO），zpb-ttf 打不开，所以只能进
;;; *FREETYPE-FAMILIES/FACES*。中文不在 Inter 里，由字体层「FreeType 主字体缺字 →
;;; FreeType 回退」那条链补（*freetype-fallback-font-source* 是 Noto Sans CJK SC，
;;; 见 cjk-font.lisp 与 clim 的 freetype-font.lisp）。
;;;
;;; 机器上没有 Inter 时 fc-match 会挑一个系统 sans（DejaVu Sans 之类）：界面文字
;;; 仍然是比例的，只是没那么「新」；一个字体都没有也不装，行为与从前一样。
(cl:in-package #:eikonal.editor.base)

(defparameter *ui-font-family* "Inter"
  "界面文字（:UI 族）用哪一族。fc-match 找不到就让它退回系统 sans。")

(defparameter *ui-font-faces*
  `(((:ui :roman) . "Inter")
    ((:ui :bold)  . "Inter:weight=bold")
    ((:ui :italic) . "Inter:style=Italic"))
  "(:UI :ROMAN) / (:UI :BOLD) / (:UI :ITALIC) 各用哪个 fc-match 查询。

查询串而不是路径：Inter 在 Fonts 目录里的文件名随发行版变，fc-match 是系统给的
标准答案。取回来的文件必须是 OTTO/CFF 或 glyf 都行 —— FreeType 两条都认。")

(defun install-ui-font ()
  "把 :UI 族的三个 face 注册进 FreeType 字体表，并登记 :UI 的 font profile。

只注册真的取到文件的 face：fc-match 在字体缺失时会退回别的家族，那是可以接受的
（界面仍是比例字体），但取不到文件时不要往表里塞 NIL。"
  ;; TF1.1：用户显式 DEFINE-FONT-PROFILE :UI 时不要用默认族盖回去。
  (when (and (null (ui-ui-font-family))
             (let ((profile (font-profile :ui)))
               (and profile (font-profile-manual profile))))
    (return-from install-ui-font 0))
  (let ((faces '())
        (registered 0))
    (loop for (key . query)
            in (let ((family (ui-ui-font-family)))
                 (if family
                     (list (cons '(:ui :roman) family)
                           (cons '(:ui :bold) (format nil "~a:weight=bold" family))
                           (cons '(:ui :italic) (format nil "~a:style=Italic" family)))
                     *ui-font-faces*))
          ;; TF1.5：用带 index 的解析（.ttc 的 UI 族不再固定拿 index 0，
          ;; 那通常是 JP 脸）。
          do (multiple-value-bind (path index)
                 (%fontconfig-face query)
               (when (and path (probe-file path))
                 (push (cons (second key) (cons path index)) faces)
                 (incf registered))))
    (when faces
      (define-font-profile :ui
        :faces faces
        :fallback (font-fallback-sources)
        :metrics :proportional
        :manual nil))
    registered))

(install-ui-font)
