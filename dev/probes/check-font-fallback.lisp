;;; check-font-fallback.lisp --- CG4.5: multi-level font fallback chain.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-font-fallback.lisp
;;;
;;; Checks the eikonal-side configuration after EIKONAL.EDITOR loads:
;;;   - the zpb-ttf (FreeType-primary) chain has several existing files;
;;;   - the FreeType (zpb-primary) chain is CJK first, then symbols, then emoji;
;;;   - installing emoji appends instead of replacing the CJK levels;
;;;   - the :fix profile records the same ordered chain.
;;; Manual probe, not a gate.  Actual glyph shapes still need the live window.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defun existing (paths)
  (remove-if-not #'probe-file paths))

(defun source-path (source)
  (if (consp source) (car source) source))

(let* ((base eikonal.editor.base)
       (truetype (find-package "EIKONAL.CLIM.TRUETYPE"))
       (zpb-paths (mapcar (lambda (p) (symbol-value p))
                          (list (find-symbol "*BODY-FALLBACK-FONT-PATHNAMES*" "EIKONAL.EDITOR.BASE"))))
       (cjk (symbol-value (find-symbol "*CJK-FALLBACK-FONT-SOURCES*" "EIKONAL.EDITOR.BASE")))
       (single (symbol-value (find-symbol "*FREETYPE-FALLBACK-FONT-SOURCE*"
                                          "EIKONAL.CLIM.TRUETYPE")))
       (rest (symbol-value (find-symbol "*FREETYPE-FALLBACK-FONT-SOURCES*"
                                        "EIKONAL.CLIM.TRUETYPE")))
       (tt-single (symbol-value (find-symbol "*TRUETYPE-FALLBACK-FONT-PATHNAME*"
                                             "EIKONAL.CLIM.TRUETYPE")))
       (tt-rest (symbol-value (find-symbol "*TRUETYPE-FALLBACK-FONT-PATHNAMES*"
                                           "EIKONAL.CLIM.TRUETYPE"))))
  (declare (ignore base truetype))
  (check "zpb-ttf 回退是多文件列表"
         (>= (length (existing (first zpb-paths))) 2)
         (format nil "~s" (existing (first zpb-paths))))
  (check "FreeType 回退源是多级列表"
         (>= (length (remove-if-not (lambda (s) (probe-file (source-path s))) cjk)) 2)
         (format nil "~d 级" (length cjk)))
  (check "FreeType 第一级是 CJK .ttc"
         (and single (search "NotoSansCJK" (namestring (source-path single)))))
  (check "FreeType 后续级含符号/emoji"
         (some (lambda (s)
                 (let ((path (namestring (source-path s))))
                   (or (search "Symbols2" path)
                       (search "Symbola" path)
                       (search "Emoji" path))))
               rest)
         (format nil "~s" (mapcar (lambda (s) (namestring (source-path s))) rest)))
  ;; 再装一次 emoji：只能追加，不能把 CJK 那几级挤掉。
  (let ((before (copy-list rest)))
    (eikonal.editor.base::install-emoji-fallback-fonts)
    (let ((after (symbol-value (find-symbol "*FREETYPE-FALLBACK-FONT-SOURCES*"
                                            "EIKONAL.CLIM.TRUETYPE"))))
      (check "装 emoji 不覆盖已有的 CJK/符号链"
             (every (lambda (s) (member s after :test #'equal)) before)
             (format nil "~d -> ~d" (length before) (length after)))))
  (check "zpb 主字体的 truetype 回退也是列表"
         (and tt-single (or (null tt-rest) (consp tt-rest)))
         (format nil "~a + ~d" tt-single (length tt-rest)))
  (let ((sources (eikonal.editor.base::font-fallback-sources)))
    (check "font-fallback-sources 去重且含三级"
           (and (>= (length sources) 3)
                (= (length sources) (length (remove-duplicates sources :test #'equal))))
           (format nil "~d 项" (length sources)))
    (check "font-fallback-sources 含 CJK 一级"
           (some (lambda (source)
                   (search "NotoSansCJK" (namestring (source-path source))))
                 sources)))
  (let ((profile (eikonal.editor.base::font-profile :fix)))
    (check ":fix profile 记录了回退链"
           (and profile (>= (length (eikonal.editor.base::font-profile-fallback profile)) 2))
           (format nil "~s" (and profile
                                 (eikonal.editor.base::font-profile-fallback profile))))))

(format t "~&@@@ FONT-FALLBACK：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FONT-FALLBACK-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FONT-FALLBACK-FAILED~%") (uiop:quit 1)))
