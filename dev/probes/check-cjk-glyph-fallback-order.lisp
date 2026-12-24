;;; check-cjk-glyph-fallback-order.lisp --- 缺字回退必须按声明的字体链顺序取字。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-cjk-glyph-fallback-order.lisp
;;;
;;; 用户 2026-12-24：聊天输入框里「居中」的「中」比旁边的字低一截。
;;; 回退链里 Noto Sans CJK 明明排在 Symbola 前面，但 FreeType 主字体的回退
;;; 先把 **zpb-ttf 那一半** 全试完再试 FreeType 那一半；Symbola 只有「中」
;;; 这一个常用汉字，于是 中 从 Symbola 取字（字形位置偏低），其它汉字从
;;; Noto CJK 取。这里用 :ui 族（Inter，拉丁专用主字体）复现：它的 中 必须
;;; 来自链上更靠前的 Noto Sans CJK，而不是 Symbola。
;;;
;;; 手动探针，不进 make test（依赖本机字体）。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  ok)

(defun glyph-info (font char)
  (eikonal.clim.truetype:font-glyph-info font (char-code char) :left-to-right))

(defun glyph-key (info)
  "可比较的字形身份：位图和 origin-y（baseline 相对位置）。"
  (list (eikonal.clim.truetype::glyph-info-origin-y info)
        (eikonal.clim.truetype::glyph-info-origin-x info)
        (eikonal.clim.truetype::glyph-info-pixarray info)))

(defun source-path (source)
  (if (consp source) (car source) source))

(defun find-source (sources needle)
  (find-if (lambda (source)
             (search needle (namestring (source-path source))
                     :test #'char-equal))
           sources))

(defun probe ()
  (let* ((pattern nil))
    ;; 拿到一个带 FreeType 缓存的 port；字体对象按 port 缓存，不画东西也可用。
    (setf pattern
          (eikonal.clim.raster-image:with-output-to-rgba-pattern
              (stream :width 8 :height 8)
            (let* ((port (eikonal.clim:port stream))
                   (profile (eikonal.editor.base::font-profile :ui))
                   (sources (eikonal.editor.base::font-profile-fallback profile))
                   (cjk-source (find-source sources "NotoSansCJK"))
                   (symbola-source (find-source sources "Symbola"))
                   (ui-font (eikonal.clim:text-style-mapping
                             port (eikonal.clim:make-text-style :ui :roman 18)))
                   (cjk-font (and cjk-source
                                  (eikonal.clim.truetype::ensure-freetype-font
                                   port (source-path cjk-source) 18
                                   :index (if (consp cjk-source)
                                              (cdr cjk-source)
                                              0))))
                   (symbola-font (and symbola-source
                                      (eikonal.clim.truetype::ensure-freetype-font
                                       port (source-path symbola-source) 18))))
              (check "回退链里 Noto Sans CJK 排在 Symbola 前面"
                     (and cjk-source symbola-source
                          (let ((a (position cjk-source sources :test #'equal))
                                (b (position symbola-source sources :test #'equal)))
                            (< a b)))
                     (format nil "~s" (mapcar #'source-path sources)))
              (let* ((ui-zhong (glyph-info ui-font #\中))
                     (cjk-zhong (and cjk-font (glyph-info cjk-font #\中)))
                     (symbola-zhong (and symbola-font (glyph-info symbola-font #\中))))
                (check "「中」从 Noto Sans CJK 取字（不是 Symbola）"
                       (and cjk-zhong
                            (equal (glyph-key ui-zhong)
                                   (glyph-key cjk-zhong)))
                       (format nil "ui-origin-y=~d cjk-origin-y=~d symbola-origin-y=~a"
                               (eikonal.clim.truetype::glyph-info-origin-y ui-zhong)
                               (if cjk-zhong
                                   (eikonal.clim.truetype::glyph-info-origin-y cjk-zhong)
                                   :missing)
                               (and symbola-zhong
                                    (eikonal.clim.truetype::glyph-info-origin-y
                                     symbola-zhong))))
                (check "「中」不再取 Symbola 的字形（回归反证）"
                       (and symbola-zhong
                            (not (equal (glyph-key ui-zhong)
                                        (glyph-key symbola-zhong))))
                       (format nil "ui-origin-y=~d symbola-origin-y=~a"
                               (eikonal.clim.truetype::glyph-info-origin-y ui-zhong)
                               (and symbola-zhong
                                    (eikonal.clim.truetype::glyph-info-origin-y
                                     symbola-zhong)))))
              t)))
    pattern))

(handler-case (probe)
  (error (e)
    (incf *failures*)
    (format t "~&@@@ 探针异常：~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ CJK-GLYPH-FALLBACK-ORDER：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CJK-GLYPH-FALLBACK-ORDER-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CJK-GLYPH-FALLBACK-ORDER-FAILED~%") (uiop:quit 1)))
