;;; check-math-mnsymbol-mode.lisp -- optional MnSymbol mode: simple slice.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-math-mnsymbol-mode.lisp
;;;
;;; Verifies the data/font/outline integration for the first slice.  Default
;;; CM formulas must remain unchanged; a mode formula must use its own font
;;; copies with MnSymbol TFM metrics and outlines.  The big-op/fence/radical/
;;; composite/alphabet slices are not installed yet.
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.math" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun box-chars (formula)
  (let ((result '()))
    (labels ((walk (node)
               (let ((type (eikonal.math.typesetting:n-type node)))
                 (cond
                   ((member type '(:char :wide-char))
                    (let* ((font (eikonal.math.typesetting:n-font node)))
                      (push (list font
                                  (eikonal.math.typesetting::math-font-name font)
                                  (eikonal.math.typesetting::math-font-family font)
                                  (eikonal.math.typesetting:n-character node))
                            result)))
                   ((member type '(:hlist :vlist))
                    (let ((child (eikonal.math.typesetting:n-list node)))
                      (loop while child
                            do (walk child)
                               (setf child
                                     (eikonal.math.typesetting:n-link
                                      child)))))))))
      (walk (eikonal.math::formula-box formula)))
    (nreverse result)))

(defun find-char (chars name family code)
  (find-if (lambda (entry)
             (and (equal (second entry) name)
                  (= (third entry) family)
                  (= (fourth entry) code)))
           chars))

(defun count-char (chars name family code)
  (count-if (lambda (entry)
              (and (equal (second entry) name)
                   (= (third entry) family)
                   (= (fourth entry) code)))
            chars))

(defun mf-width (font code)
  (eikonal.math.typesetting::math-font-char-width font code))
(defun mf-height (font code)
  (eikonal.math.typesetting::math-font-char-height font code))
(defun mf-depth (font code)
  (eikonal.math.typesetting::math-font-char-depth font code))
(defun mf-italic (font code)
  (eikonal.math.typesetting::math-font-char-italic font code))
(defun mf-metrics (font code)
  (list (mf-width font code) (mf-height font code)
        (mf-depth font code) (mf-italic font code)))
(defun font-optical-size (font)
  (case (eikonal.math.typesetting::math-font-design-size font)
    (458752 7)
    (327680 5)
    (t 10)))

(defun expected-path (font mn-family slot glyph)
  (eikonal.math.typesetting::mnsymbol-path-name
   (font-optical-size font) mn-family slot glyph))

(defun mode-formula (source &key scale style)
  (let ((eikonal.math::*math-mnsymbol-p* t))
    (if scale
        (eikonal.math:make-math-formula
         (eikonal.math:latex-string->node source)
         :scale scale :style (or style :display))
        (eikonal.math:make-math-formula
         (eikonal.math:latex-string->node source)
         :style (or style :display)))))

(defun cm-formula (source)
  (let ((eikonal.math::*math-mnsymbol-p* nil))
    (eikonal.math:make-math-formula
     (eikonal.math:latex-string->node source))))

(defun node-font (formula name family code)
  (let ((entry (find-char (box-chars formula) name family code)))
    (and entry (first entry))))

(defun bigop-entry (formula)
  (find-if (lambda (entry)
             (and (equal (second entry) "cmex")
                  (= (third entry) 3)))
           (box-chars formula)))

(defun check-mapped-node (label formula name family code mn-family slot glyph)
  (let* ((entry (find-char (box-chars formula) name family code))
         (font (and entry (first entry)))
         (size (and font (font-optical-size font)))
         (path (and font (expected-path font mn-family slot glyph)))
         (overrides (and font
                         (eikonal.math.typesetting::math-font-mnsymbol-outlines
                          font))))
    (check (format nil "~a：找到 ~a ~a ~a 节点" label name family code)
           (not (null entry)))
    (when font
      (check (format nil "~a：~a ~a ~a 的 TFM 度量已换成 MnSymbol ~a/#~a"
                     label name family code mn-family slot)
             (equal (mf-metrics font code)
                    (eikonal.math::mnsymbol-glyph-metrics mn-family size slot)))
      (check (format nil "~a：~a ~a ~a 的绘制轮廓指向 ~a" label name family code path)
             (and (equal (gethash code overrides) path)
                  (not (null (eikonal.math.typesetting::math-glyph-path path))))))))

(let* ((cm (eikonal.math::cm-fonts))
       (cm-cmr (aref cm 0))
       (cm-plus (mf-metrics cm-cmr 43))
       (cm-equal (mf-metrics cm-cmr 61))
       (cm-cmex (aref cm 3))
       (cm-sum (mf-metrics cm-cmex 80))
       (cm-sum-disp (mf-metrics cm-cmex 88))
       (cm-plus-overrides
         (eikonal.math.typesetting::math-font-mnsymbol-outlines cm-cmr))
       (cm-cmex-overrides
         (eikonal.math.typesetting::math-font-mnsymbol-outlines cm-cmex))
       (cm-formula (cm-formula "a+b=c"))
       (cm-plus-node (node-font cm-formula "cmr" 0 43))
       (cm-equal-node (node-font cm-formula "cmr" 0 61))
       (mode-formula (mode-formula "a+b=c"))
       (mode-plus-node (node-font mode-formula "cmr" 0 43))
       (mode-equal-node (node-font mode-formula "cmr" 0 61))
       (mode (eikonal.math::mnsymbol-fonts)))
  (check "默认 *math-mnsymbol-p* 为 NIL" (null eikonal.math::*math-mnsymbol-p*))
  (check "默认 CM 公式仍是 CM 模式"
         (not (eikonal.math::formula-mnsymbol-p cm-formula)))
  (check "CM 公式 + 使用 CM cmr 字体（不是模式副本）"
         (and cm-plus-node (eq cm-plus-node cm-cmr)))
  (check "CM 公式 + 的度量未被模式改动"
         (and cm-plus-node (equal (mf-metrics cm-plus-node 43) cm-plus)))
  (check "CM 公式 + 的轮廓映射仍为空"
         (and cm-plus-node (null (gethash 43 cm-plus-overrides))))
  (check "模式公式标记为 MnSymbol 模式"
         (eikonal.math::formula-mnsymbol-p mode-formula))
  (check "模式公式使用独立的 cmr 字体副本"
         (and mode-plus-node (not (eq mode-plus-node cm-cmr))))
  (check "模式公式 + 节点使用 MnSymbol 字体"
         (and mode-plus-node
              (not (eq mode-plus-node cm-cmr))
              (eikonal.math::formula-mnsymbol-p mode-formula)))
  (check "模式公式 + 度量是 MnSymbolC plus 10pt"
         (and mode-plus-node
              (equal (mf-metrics mode-plus-node 43)
                     (eikonal.math::mnsymbol-glyph-metrics "MnSymbolC" 10 20))))
  (check "模式公式 + 轮廓为 mn10-C-20-plus"
         (and mode-plus-node
              (equal (gethash 43
                              (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               mode-plus-node))
                     "mn10-C-20-plus")))
  (check "模式公式 = 度量是 MnSymbolD equal 10pt"
         (and mode-equal-node
              (equal (mf-metrics mode-equal-node 61)
                     (eikonal.math::mnsymbol-glyph-metrics "MnSymbolD" 10 0))))
  (check "模式公式 = 轮廓为 mn10-D-0-equal"
         (and mode-equal-node
              (equal (gethash 61
                              (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               mode-equal-node))
                     "mn10-D-0-equal")))
  (check "CM 向量本身未被改写：字体对象、度量、轮廓、文档"
         (and (eq (aref (eikonal.math::cm-fonts) 0) cm-cmr)
              (equal (mf-metrics cm-cmr 43) cm-plus)
              (equal (mf-metrics cm-cmr 61) cm-equal)
              (null (gethash 43 cm-plus-overrides))
              (null (gethash 43 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                 cm-cmr)))))
  (check "模式向量 10/7/5 的 cmr 均安装 + 映射"
         (and (equal (gethash 43 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 0)))
                     "mn10-C-20-plus")
              (equal (gethash 43 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 4)))
                     "mn7-C-20-plus")
              (equal (gethash 43 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 8)))
                     "mn5-C-20-plus")))
  (check "模式向量保留 CM 数字 family"
         (and (eq (aref mode 12) (aref cm 12))
              (eq (aref mode 13) (aref cm 13))
              (eq (aref mode 14) (aref cm 14))))
  (check "模式向量复制了 cmex 字体，CM cmex 未被改写"
         (and (not (eq (aref mode 3) (aref cm 3)))
              (not (eq (aref mode 7) (aref cm 7)))
              (not (eq (aref mode 11) (aref cm 11)))
              (eq (aref (eikonal.math::cm-fonts) 3) cm-cmex)
              (equal (mf-metrics cm-cmex 80) cm-sum)
              (equal (mf-metrics cm-cmex 88) cm-sum-disp)
              (null (gethash 80 cm-cmex-overrides))))
  (check "模式向量 10/7/5 的 cmex 安装大算子映射"
         (and (equal (gethash 80 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 3)))
                     "mn10-F-80-summation")
              (equal (gethash 81 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 3)))
                     "mn10-F-76-product")
              (equal (gethash 82 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 3)))
                     "mn10-F-82-integral")
              (equal (gethash 88 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 3)))
                     "mn10-F-81-summation.disp")
              (equal (gethash 89 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 3)))
                     "mn10-F-77-product.disp")
              (equal (gethash 90 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 3)))
                     "mn10-F-83-integral.disp")
              (equal (gethash 80 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 7)))
                     "mn7-F-80-summation")
              (equal (gethash 88 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 7)))
                     "mn7-F-81-summation.disp")
              (equal (gethash 80 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 11)))
                     "mn5-F-80-summation")
              (equal (gethash 88 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 11)))
                     "mn5-F-81-summation.disp")))
  (check "模式向量 cmex 的度量是 MnSymbolF 10/7/5"
         (and (equal (mf-metrics (aref mode 3) 80)
                     (eikonal.math::mnsymbol-glyph-metrics "MnSymbolF" 10 80))
              (equal (mf-metrics (aref mode 3) 88)
                     (eikonal.math::mnsymbol-glyph-metrics "MnSymbolF" 10 81))
              (equal (mf-metrics (aref mode 7) 80)
                     (eikonal.math::mnsymbol-glyph-metrics "MnSymbolF" 7 80))
              (equal (mf-metrics (aref mode 11) 88)
                     (eikonal.math::mnsymbol-glyph-metrics "MnSymbolF" 5 81))))
  (check "模式向量脚本字体的 ten-point 指向模式 text 字体"
         (and (eq (eikonal.math.typesetting::math-font-ten-point (aref mode 4))
                  (aref mode 0))
              (eq (eikonal.math.typesetting::math-font-ten-point (aref mode 8))
                  (aref mode 0))))
  (multiple-value-bind (entry px py)
      (eikonal.math::outline-geometry mode-plus-node 43 1.0d0)
    (declare (ignore px py))
    (check "CLIM outline-geometry 选中 MnSymbol + 轮廓"
           (and entry (equal (first entry) "mn10-C-20-plus")))
    (check "MnSymbol 轮廓按自然原点绘制"
           (eikonal.math.typesetting::cm-outline-natural-origin-p
            mode-plus-node 43 "mn10-C-20-plus")))
  (let ((out (make-string-output-stream))
        (ctx (eikonal.math.typesetting::make-svg-ctx
              :out nil :scale 1/65536)))
    (setf (eikonal.math.typesetting::svg-out ctx) out)
    (eikonal.math.typesetting::svg-draw-char
     ctx 0 0 mode-plus-node 43
     (mf-width mode-plus-node 43) (mf-height mode-plus-node 43)
     (mf-depth mode-plus-node 43))
    (let ((svg (get-output-stream-string out)))
      (check "SVG 使用 MnSymbol + 轮廓"
             (search "data-glyph=\"mn10-C-20-plus\"" svg))
      (let ((out2 (make-string-output-stream))
            (ctx2 (eikonal.math.typesetting::make-svg-ctx
                   :out nil :scale 1/65536)))
        (setf (eikonal.math.typesetting::svg-out ctx2) out2)
        (let ((unmapped (node-font mode-formula "cmmi" 1 97)))
          (eikonal.math.typesetting::svg-draw-char
           ctx2 0 0 unmapped 97
           (mf-width unmapped 97) (mf-height unmapped 97)
           (mf-depth unmapped 97))
          (check "未映射的 cmmi a 仍走 CM 轮廓"
                 (search "data-glyph=\"cm-cmmi-a\"" (get-output-stream-string out2))))))))

(let* ((prime-formula (mode-formula "x'"))
       (prime-entry (find-char (box-chars prime-formula) "cmsy" 2 48))
       (prime-font (and prime-entry (first prime-entry)))
       (prime-size (and prime-font (font-optical-size prime-font)))
       (prime-path (and prime-font
                        (eikonal.math.typesetting::mnsymbol-path-name
                         prime-size "MnSymbolC" 156 "minute"))))
  (check "模式公式 x' 找到 cmsy 48 prime 节点" (not (null prime-entry)))
  (when prime-font
    (check "prime 映射到 MnSymbolC minute"
           (equal (gethash 48 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               prime-font))
                  prime-path))
    (check "prime 度量是 MnSymbolC minute 对应光学设计"
           (equal (mf-metrics prime-font 48)
                  (eikonal.math::mnsymbol-glyph-metrics
                   "MnSymbolC" prime-size 156)))
    (multiple-value-bind (entry px py)
        (eikonal.math::outline-geometry prime-font 48 1.0d0)
      (declare (ignore px py))
      (check "prime 的 CLIM 轮廓选中 MnSymbol minute"
             (and entry (equal (first entry) prime-path))))
    (let ((out (make-string-output-stream))
          (ctx (eikonal.math.typesetting::make-svg-ctx
                :out nil :scale 1/65536)))
      (setf (eikonal.math.typesetting::svg-out ctx) out)
      (eikonal.math.typesetting::svg-draw-char
       ctx 0 0 prime-font 48
       (mf-width prime-font 48) (mf-height prime-font 48)
       (mf-depth prime-font 48))
      (check "prime 的 SVG 轮廓是 MnSymbol minute"
             (search (format nil "data-glyph=\"~a\"" prime-path)
                     (get-output-stream-string out))))))

(let* ((fallback-formula (mode-formula "a \\lesssim b"))
       (fallback-entry (find-char (box-chars fallback-formula) "cmr" 0 8818))
       (fallback-font (and fallback-entry (first fallback-entry))))
  (check "模式公式 \\lesssim 找到 cmr 8818 fallback 节点"
         (not (null fallback-entry)))
  (when fallback-font
    (check "\\lesssim 映射到 MnSymbolC uni2272"
           (equal (gethash 8818 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                 fallback-font))
                  "mn10-C-223-uni2272"))
    (check "\\lesssim 度量是 MnSymbolC uni2272 10pt"
           (equal (mf-metrics fallback-font 8818)
                  (eikonal.math::mnsymbol-glyph-metrics "MnSymbolC" 10 223)))))

(let* ((long-formula (mode-formula "A \\Longleftrightarrow B"))
       (left (find-char (box-chars long-formula) "cmsy" 2 40))
       (right (find-char (box-chars long-formula) "cmsy" 2 41)))
  (check "\\Longleftrightarrow 的两个 cmsy 组件节点都存在"
         (and left right))
  (when left
    (check "cmsy 40 映射到 arrowdblleft"
           (equal (gethash 40 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               (first left)))
                  "mn10-A-10-arrowdblleft")))
  (when right
    (check "cmsy 41 映射到 arrowdblright"
           (equal (gethash 41 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               (first right)))
                  "mn10-A-8-arrowdblright"))))

(let* ((digit-formula (mode-formula "1+2"))
       (digit-entry (find-if (lambda (entry) (= (third entry) 4))
                             (box-chars digit-formula))))
  (check "模式公式的数字仍使用 CM 数字 family"
         (and digit-entry
              (eq (first digit-entry) (aref (eikonal.math::cm-fonts) 12))))
  (check "模式公式数字节点的轮廓映射为空"
         (and digit-entry
              (null (gethash (fourth digit-entry)
                             (eikonal.math.typesetting::math-font-mnsymbol-outlines
                              (first digit-entry)))))))

(let* ((scaled-formula (mode-formula "1+2" :scale 1.0d0))
       (digit-entry (find-if (lambda (entry) (= (third entry) 4))
                             (box-chars scaled-formula)))
       (plus-entry (find-char (box-chars scaled-formula) "cmr" 0 43)))
  (check "显式 SCALE 模式公式仍是 MnSymbol 模式"
         (eikonal.math::formula-mnsymbol-p scaled-formula))
  (check "显式 SCALE 模式公式使用未缩放的数字字体"
         (and digit-entry
              (eq (first digit-entry)
                  (aref (eikonal.math::cm-fonts-unscaled-digits) 12))))
  (check "显式 SCALE 模式公式 + 仍安装 MnSymbol 映射"
         (and plus-entry
              (equal (gethash 43 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (first plus-entry)))
                     "mn10-C-20-plus"))))

(let* ((formula (mode-formula "a+b"))
       (sibling (eikonal.math::formula-from-sibling
                 formula (eikonal.math:latex-string->node "c+d")))
       (sibling-plus (node-font sibling "cmr" 0 43)))
  (check "formula-from-sibling 保留 MnSymbol 模式"
         (eikonal.math::formula-mnsymbol-p sibling))
  (check "formula-from-sibling 的新 + 仍是 MnSymbol"
         (and sibling-plus
              (equal (gethash 43
                              (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               sibling-plus))
                     "mn10-C-20-plus")))
  (eikonal.math:retypeset-formula
   formula (eikonal.math:latex-string->node "e+f"))
  (let ((plus (node-font formula "cmr" 0 43)))
    (check "retypeset-formula 保留 MnSymbol 模式"
           (eikonal.math::formula-mnsymbol-p formula))
    (check "retypeset-formula 的新 + 仍是 MnSymbol"
           (and plus
                (equal (gethash 43
                                (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                 plus))
                       "mn10-C-20-plus"))))
  (let ((numbered (eikonal.math::formula-with-number formula "1")))
    (check "formula-with-number 保留 MnSymbol 模式"
           (eikonal.math::formula-mnsymbol-p numbered)))
  (let* ((form (make-load-form formula))
         (loaded (handler-case (eval form)
                   (error (condition)
                     (format t "~&@@@ load-form 失败：~a~%" condition)
                     nil)))
         (loaded-plus (and loaded (node-font loaded "cmr" 0 43))))
    (check "make-load-form 读回后仍是 MnSymbol 模式"
           (and loaded (eikonal.math::formula-mnsymbol-p loaded)))
    (check "make-load-form 读回后 + 仍是 MnSymbol"
           (and loaded-plus
                (equal (gethash 43
                                (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                 loaded-plus))
                       "mn10-C-20-plus")))))

(let* ((times-formula (mode-formula "a \\times b"))
       (times-entry (find-char (box-chars times-formula) "cmsy" 2 2))
       (times-font (and times-entry (first times-entry))))
  (check "模式公式 \\times 找到 cmsy 2 节点" (not (null times-entry)))
  (when times-font
    (check "\\times 映射到 MnSymbolC multiply"
           (equal (gethash 2 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                              times-font))
                  "mn10-C-21-multiply"))
    (check "\\times 度量是 MnSymbolC multiply 10pt"
           (equal (mf-metrics times-font 2)
                  (eikonal.math::mnsymbol-glyph-metrics "MnSymbolC" 10 21)))))

(let* ((less-formula (mode-formula "a < b"))
       (less-entry (find-char (box-chars less-formula) "cmmi" 1 60))
       (less-font (and less-entry (first less-entry))))
  (check "模式公式 < 找到 cmmi 60 节点" (not (null less-entry)))
  (when less-font
    (check "< 映射到 MnSymbolD less"
           (equal (gethash 60 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               less-font))
                  "mn10-D-64-less"))
    (check "< 度量是 MnSymbolD less 10pt"
           (equal (mf-metrics less-font 60)
                  (eikonal.math::mnsymbol-glyph-metrics "MnSymbolD" 10 64)))))

(let* ((mode (eikonal.math::mnsymbol-fonts))
       (unit (/ (float (eikonal.math.typesetting::math-font-size
                        (aref mode 0))
                       1d0)
                1000.0d0)))
  (dolist (name '("mn10-C-20-plus" "mn10-C-103-uni2205"
                  "mn10-C-88-circle" "mn10-C-56-union"
                  "mn10-C-170-infinity" "mn10-C-97-circlemultiply"))
    (let ((ok (handler-case
                  (not (null
                        (eikonal.math::outline-design-polygons
                         (eikonal.math::outline-design-for
                          name unit unit))))
                (error (condition)
                  (format t "~&@@@ outline-design 错误 ~a: ~a~%" name condition)
                  nil))))
      (check (format nil "MnSymbol 轮廓 ~a 能解析并构建多边形" name) ok))))

(let ((svg (eikonal.math.typesetting::render-to-svg
            (eikonal.math::formula-box
             (mode-formula "a+b=c")))))
  (check "完整模式公式 SVG 含 MnSymbol + 轮廓"
         (search "data-glyph=\"mn10-C-20-plus\"" svg))
  (check "完整模式公式 SVG 含 MnSymbol = 轮廓"
         (search "data-glyph=\"mn10-D-0-equal\"" svg))
  (check "完整模式公式 SVG 的未映射字母仍为 CM"
         (search "data-glyph=\"cm-cmmi-a\"" svg)))

(let ((svg (eikonal.math.typesetting::render-to-svg
            (eikonal.math::formula-box
             (mode-formula "1+2")))))
  (check "完整模式公式 SVG 的数字仍为 CM"
         (search "data-glyph=\"cm-cmr-one\"" svg)))

(let* ((display (mode-formula "\\sum a"))
       (inline (mode-formula "\\sum a" :style :inline))
       (disp-entry (bigop-entry display))
       (inline-entry (bigop-entry inline))
       (disp-font (and disp-entry (first disp-entry)))
       (inline-font (and inline-entry (first inline-entry))))
  (check "display \\sum 使用 cmex 88"
         (and disp-entry (= (fourth disp-entry) 88)))
  (when disp-font
    (check "display \\sum 映射到 MnSymbolF summation.disp"
           (equal (gethash 88 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               disp-font))
                  "mn10-F-81-summation.disp"))
    (check "display \\sum 度量是 MnSymbolF summation.disp 10pt"
           (equal (mf-metrics disp-font 88)
                  (eikonal.math::mnsymbol-glyph-metrics "MnSymbolF" 10 81)))
    (multiple-value-bind (entry px py)
        (eikonal.math::outline-geometry disp-font 88 1.0d0)
      (declare (ignore px py))
      (check "display \\sum 的 CLIM 轮廓是 MnSymbolF"
             (and entry
                  (equal (first entry) "mn10-F-81-summation.disp")))))
  (check "inline \\sum 使用 cmex 80"
         (and inline-entry (= (fourth inline-entry) 80)))
  (when inline-font
    (check "inline \\sum 映射到 MnSymbolF summation"
           (equal (gethash 80 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               inline-font))
                  "mn10-F-80-summation"))
    (check "inline \\sum 度量是 MnSymbolF summation 10pt"
           (equal (mf-metrics inline-font 80)
                  (eikonal.math::mnsymbol-glyph-metrics "MnSymbolF" 10 80))))
  (let ((svg (eikonal.math.typesetting::render-to-svg
              (eikonal.math::formula-box display))))
    (check "完整 display \\sum SVG 含 MnSymbolF summation.disp"
           (search "data-glyph=\"mn10-F-81-summation.disp\"" svg)))
  (let* ((cm-sum (cm-formula "\\sum a"))
         (entry (bigop-entry cm-sum)))
    (check "CM display \\sum 仍用 CM cmex"
           (and entry
                (null (gethash 88
                               (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                (first entry))))
                (equal (mf-metrics (first entry) 88)
                       (mf-metrics (aref (eikonal.math::cm-fonts) 3) 88))))))

(let* ((display (mode-formula "\\int_a^b f"))
       (inline (mode-formula "\\int_a^b f" :style :inline))
       (disp-entry (bigop-entry display))
       (inline-entry (bigop-entry inline))
       (disp-font (and disp-entry (first disp-entry)))
       (inline-font (and inline-entry (first inline-entry))))
  (check "display \\int 使用 cmex 90"
         (and disp-entry (= (fourth disp-entry) 90)))
  (check "inline \\int 使用 cmex 82"
         (and inline-entry (= (fourth inline-entry) 82)))
  (when disp-font
    (check "display \\int 映射到 MnSymbolF integral.disp"
           (equal (gethash 90 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               disp-font))
                  "mn10-F-83-integral.disp"))
    (check "display \\int 度量是 MnSymbolF integral.disp 10pt"
           (equal (mf-metrics disp-font 90)
                  (eikonal.math::mnsymbol-glyph-metrics "MnSymbolF" 10 83))))
  (when inline-font
    (check "inline \\int 映射到 MnSymbolF integral"
           (equal (gethash 82 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               inline-font))
                  "mn10-F-82-integral"))
    (check "inline \\int 度量是 MnSymbolF integral 10pt"
           (equal (mf-metrics inline-font 82)
                  (eikonal.math::mnsymbol-glyph-metrics "MnSymbolF" 10 82)))))

(let* ((display (mode-formula "\\prod a"))
       (inline (mode-formula "\\prod a" :style :inline))
       (disp-entry (bigop-entry display))
       (inline-entry (bigop-entry inline))
       (disp-font (and disp-entry (first disp-entry)))
       (inline-font (and inline-entry (first inline-entry))))
  (check "display \\prod 使用 cmex 89"
         (and disp-entry (= (fourth disp-entry) 89)))
  (check "inline \\prod 使用 cmex 81"
         (and inline-entry (= (fourth inline-entry) 81)))
  (when disp-font
    (check "display \\prod 映射到 MnSymbolF product.disp"
           (equal (gethash 89 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               disp-font))
                  "mn10-F-77-product.disp"))
    (check "display \\prod 度量是 MnSymbolF product.disp 10pt"
           (equal (mf-metrics disp-font 89)
                  (eikonal.math::mnsymbol-glyph-metrics "MnSymbolF" 10 77))))
  (when inline-font
    (check "inline \\prod 映射到 MnSymbolF product"
           (equal (gethash 81 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               inline-font))
                  "mn10-F-76-product"))
    (check "inline \\prod 度量是 MnSymbolF product 10pt"
           (equal (mf-metrics inline-font 81)
                  (eikonal.math::mnsymbol-glyph-metrics "MnSymbolF" 10 76)))))

(let* ((formula (mode-formula "x^{\\sum a}"))
       (entry (bigop-entry formula))
       (font (and entry (first entry)))
       (code (and entry (fourth entry)))
       (path (and font
                  (gethash code
                           (eikonal.math.typesetting::math-font-mnsymbol-outlines
                            font)))))
  (check "scriptstyle \\sum 使用 7pt 模式字体"
         (and entry
              (eql (eikonal.math.typesetting::math-font-size font) 458752)
              (and path (search "mn7-" path)))))

(let* ((formula (mode-formula "x^{y^{\\sum a}}"))
       (entry (bigop-entry formula))
       (font (and entry (first entry)))
       (code (and entry (fourth entry)))
       (path (and font
                  (gethash code
                           (eikonal.math.typesetting::math-font-mnsymbol-outlines
                            font)))))
  (check "scriptscriptstyle \\sum 使用 5pt 模式字体"
         (and entry
              (eql (eikonal.math.typesetting::math-font-size font) 327680)
              (and path (search "mn5-" path)))))

(let* ((formula (mode-formula "\\mathcal{A}"))
       (entry (find-char (box-chars formula) "cmr" 0 119964))
       (font (and entry (first entry)))
       (mode (eikonal.math::mnsymbol-fonts))
       (cm (cm-formula "\\mathcal{A}"))
       (cm-entry (find-char (box-chars cm) "cmr" 0 119964)))
  (check "模式公式 \\mathcal{A} 找到 cmr 119964 节点"
         (not (null entry)))
  (when font
    (check "\\mathcal{A} 映射到 MnSymbolS A"
           (equal (gethash 119964
                           (eikonal.math.typesetting::math-font-mnsymbol-outlines
                            font))
                  "mn10-S-65-A"))
    (check "\\mathcal{A} 度量是 MnSymbolS A 10pt"
           (equal (mf-metrics font 119964)
                  (eikonal.math::mnsymbol-glyph-metrics "MnSymbolS" 10 65)))
    (multiple-value-bind (entry px py)
        (eikonal.math::outline-geometry font 119964 1.0d0)
      (declare (ignore px py))
      (check "\\mathcal{A} 的 CLIM 轮廓是 MnSymbolS"
             (and entry (equal (first entry) "mn10-S-65-A")))))
  (check "模式向量 10/7/5 的 \\mathcal 映射"
         (and (equal (gethash 119964
                              (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               (aref mode 0)))
                     "mn10-S-65-A")
              (equal (gethash 119964
                              (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               (aref mode 4)))
                     "mn7-S-65-A")
              (equal (gethash 119964
                              (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               (aref mode 8)))
                     "mn5-S-65-A")))
  (let ((svg (eikonal.math.typesetting::render-to-svg
              (eikonal.math::formula-box formula))))
    (check "完整模式公式 SVG 含 MnSymbolS A"
           (search "data-glyph=\"mn10-S-65-A\"" svg)))
  (check "CM \\mathcal{A} 的字体映射仍为空"
         (and cm-entry
              (null (gethash 119964
                             (eikonal.math.typesetting::math-font-mnsymbol-outlines
                              (first cm-entry))))))
  (check "CM \\mathcal{A} 仍画 CM cal-A"
         (search "data-glyph=\"cal-A\""
                 (eikonal.math.typesetting::render-to-svg
                  (eikonal.math::formula-box cm)))))

(let* ((formula (mode-formula "x_{\\mathcal{K}}"))
       (entry (find-char (box-chars formula) "cmr" 0 119974))
       (font (and entry (first entry))))
  (check "scriptstyle \\mathcal{K} 使用 7pt 模式字体"
         (and entry
              (eql (eikonal.math.typesetting::math-font-size font) 458752)
              (equal (gethash 119974
                              (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               font))
                     "mn7-S-75-K")))
  (check "scriptstyle \\mathcal{K} 度量是 MnSymbolS K 7pt"
         (and font
              (equal (mf-metrics font 119974)
                     (eikonal.math::mnsymbol-glyph-metrics "MnSymbolS" 7 75)))))

(let* ((formula (mode-formula "a \\neq b"))
       (entry (find-char (box-chars formula) "cmsy" 2 54))
       (font (and entry (first entry)))
       (cm (cm-formula "a \\neq b"))
       (cm-chars (box-chars cm))
       (cm-entry (find-char cm-chars "cmsy" 2 54)))
  (check "模式 \\neq 只有一个 cmsy54 组件"
         (and entry
              (null (find-char (box-chars formula) "cmr" 0 61))))
  (check "模式 \\ne 别名同样得到单字形"
         (let* ((ne (mode-formula "a \\ne b"))
                (ne-entry (find-char (box-chars ne) "cmsy" 2 54)))
           (and ne-entry
                (null (find-char (box-chars ne) "cmr" 0 61)))))
  (when font
    (check "\\neq 映射到 MnSymbolD notequal"
           (equal (gethash 54
                           (eikonal.math.typesetting::math-font-mnsymbol-outlines
                            font))
                  "mn10-D-120-notequal"))
    (check "\\neq 度量是 MnSymbolD notequal 10pt"
           (equal (mf-metrics font 54)
                  (eikonal.math::mnsymbol-glyph-metrics
                   "MnSymbolD" 10 120)))
    (multiple-value-bind (entry px py)
        (eikonal.math::outline-geometry font 54 1.0d0)
      (declare (ignore px py))
      (check "\\neq 的 CLIM 轮廓是 MnSymbolD"
             (and entry (equal (first entry) "mn10-D-120-notequal")))))
  (check "CM \\neq 仍是 cmr61 + cmsy54 复合"
         (and (find-char cm-chars "cmr" 0 61) cm-entry))
  (check "CM \\neq 的 cmsy54 映射为空"
         (and cm-entry
              (null (gethash 54
                             (eikonal.math.typesetting::math-font-mnsymbol-outlines
                              (first cm-entry))))))
  (check "完整模式 \\neq SVG 含 MnSymbolD notequal"
         (search "data-glyph=\"mn10-D-120-notequal\""
                 (eikonal.math.typesetting::render-to-svg
                  (eikonal.math::formula-box formula))))
  (check "模式 \\neq 公式 cell index 可构建"
         (not (null (eikonal.math:formula-cell-index formula)))))

(let* ((formula (mode-formula "a \\cdots b"))
       (entry (find-char (box-chars formula) "cmsy" 2 127))
       (font (and entry (first entry)))
       (cm (cm-formula "a \\cdots b"))
       (cm-chars (box-chars cm))
       (dot (mode-formula "a \\cdot b"))
       (dot-entry (find-char (box-chars dot) "cmsy" 2 1)))
  (check "模式 \\cdots 只有一个 cmsy127 组件"
         (and entry
              (= 1 (count-char (box-chars formula) "cmsy" 2 127))
              (zerop (count-char (box-chars formula) "cmsy" 2 1))))
  (when font
    (check "\\cdots 映射到 MnSymbolC uni22EF"
           (equal (gethash 127
                           (eikonal.math.typesetting::math-font-mnsymbol-outlines
                            font))
                  "mn10-C-5-uni22EF"))
    (check "\\cdots 度量是 MnSymbolC uni22EF 10pt"
           (equal (mf-metrics font 127)
                  (eikonal.math::mnsymbol-glyph-metrics
                   "MnSymbolC" 10 5))))
  (check "CM \\cdots 仍是三个 cmsy1"
         (= 3 (count-char cm-chars "cmsy" 2 1)))
  (check "模式 \\cdot 仍用 cmsy1 dotmath"
         (and dot-entry
              (equal (gethash 1
                              (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               (first dot-entry)))
                     "mn10-C-0-dotmath")))
  (check "完整模式 \\cdots SVG 含 MnSymbolC uni22EF"
         (search "data-glyph=\"mn10-C-5-uni22EF\""
                 (eikonal.math.typesetting::render-to-svg
                  (eikonal.math::formula-box formula))))
  (check "模式 \\cdots 公式 cell index 可构建"
         (not (null (eikonal.math:formula-cell-index formula)))))

(let* ((formula (mode-formula "a \\mapsto b"))
       (entry (find-char (box-chars formula) "cmsy" 2 126))
       (font (and entry (first entry)))
       (cm (cm-formula "a \\mapsto b"))
       (cm-chars (box-chars cm))
       (to (mode-formula "a \\to b"))
       (to-entry (find-char (box-chars to) "cmsy" 2 33)))
  (check "模式 \\mapsto 只有一个 cmsy126 组件"
         (and entry
              (zerop (count-char (box-chars formula) "cmsy" 2 33))))
  (when font
    (check "\\mapsto 映射到 MnSymbolA uni21A6"
           (equal (gethash 126
                           (eikonal.math.typesetting::math-font-mnsymbol-outlines
                            font))
                  "mn10-A-40-uni21A6"))
    (check "\\mapsto 度量是 MnSymbolA uni21A6 10pt"
           (equal (mf-metrics font 126)
                  (eikonal.math::mnsymbol-glyph-metrics
                   "MnSymbolA" 10 40))))
  (check "CM \\mapsto 仍有 cmsy55 + cmsy33"
         (and (find-char cm-chars "cmsy" 2 55)
              (find-char cm-chars "cmsy" 2 33)))
  (check "模式 \\to 仍用 cmsy33 arrowright"
         (and to-entry
              (equal (gethash 33
                              (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               (first to-entry)))
                     "mn10-A-0-arrowright")))
  (check "完整模式 \\mapsto SVG 含 MnSymbolA uni21A6"
         (search "data-glyph=\"mn10-A-40-uni21A6\""
                 (eikonal.math.typesetting::render-to-svg
                  (eikonal.math::formula-box formula))))
  (check "模式 \\mapsto 公式 cell index 可构建"
         (not (null (eikonal.math:formula-cell-index formula)))))

(let* ((formula (mode-formula "a \\longmapsto b"))
       (chars (box-chars formula))
       (left (find-char chars "cmsy" 2 125))
       (right (find-char chars "cmsy" 2 33))
       (left-font (and left (first left)))
       (right-font (and right (first right)))
       (cm (cm-formula "a \\longmapsto b"))
       (cm-chars (box-chars cm)))
  (check "模式 \\longmapsto 用 cmsy125 + cmsy33 且无 cmsy0"
         (and left right
              (zerop (count-char chars "cmsy" 2 0))))
  (when left-font
    (check "\\longmapsto 左组件映射到 leftfootline"
           (equal (gethash 125
                           (eikonal.math.typesetting::math-font-mnsymbol-outlines
                            left-font))
                  "mn10-A-122-leftfootline"))
    (check "\\longmapsto 左组件度量是 MnSymbolA leftfootline 10pt"
           (equal (mf-metrics left-font 125)
                  (eikonal.math::mnsymbol-glyph-metrics
                   "MnSymbolA" 10 122))))
  (when right-font
    (check "\\longmapsto 右组件映射到 arrowright"
           (equal (gethash 33
                           (eikonal.math.typesetting::math-font-mnsymbol-outlines
                            right-font))
                  "mn10-A-0-arrowright"))
    (check "\\longmapsto 右组件度量是 MnSymbolA arrowright 10pt"
           (equal (mf-metrics right-font 33)
                  (eikonal.math::mnsymbol-glyph-metrics
                   "MnSymbolA" 10 0))))
  (check "CM \\longmapsto 仍有 cmsy55/cmsy0/cmsy33"
         (and (find-char cm-chars "cmsy" 2 55)
              (find-char cm-chars "cmsy" 2 0)
              (find-char cm-chars "cmsy" 2 33)))
  (check "模式 \\longmapsto 公式 cell index 可构建"
         (not (null (eikonal.math:formula-cell-index formula)))))

(let* ((formula (mode-formula "\\iint f"))
       (inline (mode-formula "\\iint f" :style :inline))
       (entry (bigop-entry formula))
       (font (and entry (first entry)))
       (inline-entry (bigop-entry inline))
       (cm (cm-formula "\\iint f")))
  (check "模式 display \\iint 只有单个 cmex84"
         (and entry
              (= 1 (count-char (box-chars formula) "cmex" 3 84))
              (zerop (count-char (box-chars formula) "cmex" 3 90))))
  (check "模式 inline \\iint 也使用单个 cmex84"
         (and inline-entry
              (= 1 (count-char (box-chars inline) "cmex" 3 84))))
  (when font
    (check "\\iint 映射到 MnSymbolF uni222C"
           (equal (gethash 84
                           (eikonal.math.typesetting::math-font-mnsymbol-outlines
                            font))
                  "mn10-F-84-uni222C"))
    (check "\\iint 度量是 MnSymbolF uni222C 10pt"
           (equal (mf-metrics font 84)
                  (eikonal.math::mnsymbol-glyph-metrics
                   "MnSymbolF" 10 84)))
    (check "模式 cmex84 不再有 84->92 larger variant"
           (null (eikonal.math.typesetting::math-font-char-larger-variant
                  font 84)))
    (multiple-value-bind (entry px py)
        (eikonal.math::outline-geometry font 84 1.0d0)
      (declare (ignore px py))
      (check "\\iint 的 CLIM 轮廓是 MnSymbolF"
             (and entry (equal (first entry) "mn10-F-84-uni222C")))))
  (check "CM display \\iint 仍是两个 cmex90 积分"
         (= 2 (count-char (box-chars cm) "cmex" 3 90)))
  (check "完整模式 \\iint SVG 含 MnSymbolF uni222C"
         (search "data-glyph=\"mn10-F-84-uni222C\""
                 (eikonal.math.typesetting::render-to-svg
                  (eikonal.math::formula-box formula))))
  (check "模式 \\iint 公式 cell index 可构建"
         (not (null (eikonal.math:formula-cell-index formula)))))

(let* ((formula (mode-formula "a \\neq b"))
       (sibling (eikonal.math::formula-from-sibling
                 formula (eikonal.math:latex-string->node "a \\cdots b")))
       (sibling-entry (find-char (box-chars sibling) "cmsy" 2 127)))
  (check "formula-from-sibling 复合公式仍走模式替换"
         (and (eikonal.math::formula-mnsymbol-p sibling)
              sibling-entry))
  (eikonal.math:retypeset-formula
   formula (eikonal.math:latex-string->node "a \\mapsto b"))
  (check "retypeset-formula 复合公式仍走模式替换"
         (and (eikonal.math::formula-mnsymbol-p formula)
              (find-char (box-chars formula) "cmsy" 2 126)))
  (let* ((form (make-load-form formula))
         (loaded (handler-case (eval form)
                   (error (condition)
                     (format t "~&@@@ load-form 失败：~a~%" condition)
                     nil)))
         (entry (and loaded
                     (find-char (box-chars loaded) "cmsy" 2 126))))
    (check "make-load-form 复合公式读回后仍走模式替换"
           (and loaded
                (eikonal.math::formula-mnsymbol-p loaded)
                entry))))

(let ((formula (mode-formula "(x)")))
  (check-mapped-node "模式 (x) 左括号" formula
                     "cmr" 0 40 "MnSymbolE" 136 "parenleft")
  (check-mapped-node "模式 (x) 右括号" formula
                     "cmr" 0 41 "MnSymbolE" 141 "parenright"))

(let ((formula (mode-formula "[x]")))
  (check-mapped-node "模式 [x] 左方括号" formula
                     "cmr" 0 91 "MnSymbolE" 0 "bracketleft")
  (check-mapped-node "模式 [x] 右方括号" formula
                     "cmr" 0 93 "MnSymbolE" 5 "bracketright"))

(let ((formula (mode-formula "\\{x\\}")))
  (check-mapped-node "模式 \\{x\\} 左花括号" formula
                     "cmsy" 2 102 "MnSymbolE" 152 "braceleft")
  (check-mapped-node "模式 \\{x\\} 右花括号" formula
                     "cmsy" 2 103 "MnSymbolE" 157 "braceright"))

(let ((formula (mode-formula "\\langle x \\rangle")))
  (check-mapped-node "模式 \\langle" formula
                     "cmsy" 2 104 "MnSymbolE" 96 "uni27E8")
  (check-mapped-node "模式 \\rangle" formula
                     "cmsy" 2 105 "MnSymbolE" 101 "uni27E9"))

(let ((formula (mode-formula "|x|")))
  (check-mapped-node "模式 | 单竖线" formula
                     "cmsy" 2 106 "MnSymbolE" 83 "divides.alt0"))

(let ((formula (mode-formula "\\|x\\|")))
  (check-mapped-node "模式 \\| 双竖线" formula
                     "cmsy" 2 107 "MnSymbolE" 89 "parallel.alt1"))

(let ((formula (mode-formula "a/b")))
  (check-mapped-node "模式 / 斜杠" formula
                     "cmmi" 1 61 "MnSymbolE" 126 "slash.left"))

(let ((formula (mode-formula "\\sqrt{x}")))
  (check-mapped-node "模式 \\sqrt{x} 根号基础" formula
                     "cmsy" 2 112 "MnSymbolE" 186 "radical"))

(let ((formula (mode-formula "\\bigl( x \\bigr)")))
  (check-mapped-node "模式 \\bigl(" formula
                     "cmex" 3 0 "MnSymbolE" 137 "parenleft.alt1")
  (check-mapped-node "模式 \\bigr)" formula
                     "cmex" 3 1 "MnSymbolE" 142 "parenright.alt1"))

(let ((formula (mode-formula "\\Bigl( x \\Bigr)")))
  (check-mapped-node "模式 \\Bigl(" formula
                     "cmex" 3 16 "MnSymbolE" 138 "parenleft.alt2")
  (check-mapped-node "模式 \\Bigr)" formula
                     "cmex" 3 17 "MnSymbolE" 143 "parenright.alt2"))

(let ((formula (mode-formula "\\bigl[ x \\bigr]")))
  (check-mapped-node "模式 \\bigl[" formula
                     "cmex" 3 2 "MnSymbolE" 1 "bracketleft.alt1")
  (check-mapped-node "模式 \\bigr]" formula
                     "cmex" 3 3 "MnSymbolE" 6 "bracketright.alt"))

(let ((formula (mode-formula "\\Bigl[ x \\Bigr]")))
  (check-mapped-node "模式 \\Bigl[" formula
                     "cmex" 3 104 "MnSymbolE" 2 "bracketleft.alt2")
  (check-mapped-node "模式 \\Bigr]" formula
                     "cmex" 3 105 "MnSymbolE" 7 "bracketright.alt2"))

(let ((formula (mode-formula "\\bigl\\langle x \\bigr\\rangle")))
  (check-mapped-node "模式 \\bigl\\langle" formula
                     "cmex" 3 10 "MnSymbolE" 97 "uni27E8.alt")
  (check-mapped-node "模式 \\bigr\\rangle" formula
                     "cmex" 3 11 "MnSymbolE" 102 "uni27E9.alt1"))

(let ((formula (mode-formula "\\Bigl\\langle x \\Bigr\\rangle")))
  (check-mapped-node "模式 \\Bigl\\langle" formula
                     "cmex" 3 68 "MnSymbolE" 98 "uni27E8.alt2")
  (check-mapped-node "模式 \\Bigr\\rangle" formula
                     "cmex" 3 69 "MnSymbolE" 103 "uni27E9.alt2"))

(let ((formula (mode-formula "\\Bigl\\{ x \\Bigr\\}")))
  (check-mapped-node "模式 \\Bigl\\{" formula
                     "cmex" 3 8 "MnSymbolE" 154 "braceleft.alt2")
  (check-mapped-node "模式 \\Bigr\\}" formula
                     "cmex" 3 9 "MnSymbolE" 159 "braceright.alt2"))

(let ((formula (mode-formula "\\bigl| x \\bigr|")))
  (check-mapped-node "模式 \\bigl| 单竖线" formula
                     "cmex" 3 12 "MnSymbolE" 84 "divides.alt1")
  (check "模式 \\bigl| 有两个重复拼片"
         (= 2 (count-char (box-chars formula) "cmex" 3 12))))

(let ((formula (mode-formula
                "\\left( \\frac{\\frac{a}{b}}{\\frac{c}{d}} \\right)")))
  (check-mapped-node "模式 tall \\left( 左括号 alt4" formula
                     "cmex" 3 32 "MnSymbolE" 140 "parenleft.alt4")
  (check-mapped-node "模式 tall \\right) 右括号 alt4" formula
                     "cmex" 3 33 "MnSymbolE" 145 "parenright.alt4"))

(let ((formula (mode-formula
                "\\left[ \\frac{\\frac{a}{b}}{\\frac{c}{d}} \\right]")))
  (check-mapped-node "模式 tall bracket 左 top" formula
                     "cmex" 3 50 "MnSymbolE" 60 "uni23A1")
  (check-mapped-node "模式 tall bracket 左 repeat" formula
                     "cmex" 3 54 "MnSymbolE" 64 "uni23A2")
  (check-mapped-node "模式 tall bracket 左 bottom" formula
                     "cmex" 3 52 "MnSymbolE" 62 "uni23A3")
  (check-mapped-node "模式 tall bracket 右 top" formula
                     "cmex" 3 51 "MnSymbolE" 61 "uni23A4")
  (check-mapped-node "模式 tall bracket 右 repeat" formula
                     "cmex" 3 55 "MnSymbolE" 65 "uni23A5")
  (check-mapped-node "模式 tall bracket 右 bottom" formula
                     "cmex" 3 53 "MnSymbolE" 63 "uni23A6"))

(let ((formula (mode-formula
                "\\left\\{ \\frac{\\frac{a}{b}}{\\frac{c}{d}} \\right\\}")))
  (check-mapped-node "模式 tall brace 左 top" formula
                     "cmex" 3 56 "MnSymbolE" 162 "uni23A7")
  (check-mapped-node "模式 tall brace 左 mid" formula
                     "cmex" 3 60 "MnSymbolE" 166 "uni23A8")
  (check-mapped-node "模式 tall brace 左 bottom" formula
                     "cmex" 3 58 "MnSymbolE" 164 "uni23A9")
  (check-mapped-node "模式 tall brace 左 repeat" formula
                     "cmex" 3 62 "MnSymbolE" 168 "uni23AA"))

(let ((formula (mode-formula "\\sqrt{\\frac{a}{b}}")))
  (check-mapped-node "模式 \\sqrt{\\frac{a}{b}} 根号 alt2" formula
                     "cmex" 3 113 "MnSymbolE" 188 "radical.alt2")
  (check "模式 \\sqrt{\\frac{a}{b}} 无 CM 根号拼片"
         (and (zerop (count-char (box-chars formula) "cmex" 3 116))
              (zerop (count-char (box-chars formula) "cmex" 3 118)))))

(let ((formula (mode-formula
                "\\sqrt{\\frac{\\frac{a}{b}}{\\frac{c}{d}}}")))
  (check-mapped-node "模式 tall \\sqrt 根号 alt2" formula
                     "cmex" 3 113 "MnSymbolE" 188 "radical.alt2")
  (check "模式 tall \\sqrt 无 CM 根号拼片"
         (and (zerop (count-char (box-chars formula) "cmex" 3 116))
              (zerop (count-char (box-chars formula) "cmex" 3 118)))))

(let ((formula (mode-formula "x_{(a)}")))
  (check-mapped-node "scriptstyle ( 基础括号" formula
                     "cmr" 0 40 "MnSymbolE" 136 "parenleft")
  (check-mapped-node "scriptstyle ) 基础括号" formula
                     "cmr" 0 41 "MnSymbolE" 141 "parenright"))

(let ((formula (mode-formula "x_{\\sqrt{a}}")))
  (check-mapped-node "scriptstyle \\sqrt{a} 根号基础" formula
                     "cmsy" 2 112 "MnSymbolE" 186 "radical"))

(let* ((formula (mode-formula "x_{\\Bigl( a \\Bigr)}"))
       (entry (find-char (box-chars formula) "cmex" 3 16))
       (font (and entry (first entry))))
  (check "scriptstyle \\Bigl( 使用 7pt 大链"
         (and entry
              (eql (eikonal.math.typesetting::math-font-size font) 458752)
              (equal (gethash 16
                              (eikonal.math.typesetting::math-font-mnsymbol-outlines
                               font))
                     "mn7-E-138-parenleft.alt2"))))

(let ((mode (eikonal.math::mnsymbol-fonts)))
  (check "模式向量 cmr/cmsy 基础定界符 10/7/5"
         (and (equal (gethash 40 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 0)))
                     "mn10-E-136-parenleft")
              (equal (gethash 40 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 4)))
                     "mn7-E-136-parenleft")
              (equal (gethash 40 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 8)))
                     "mn5-E-136-parenleft")
              (equal (gethash 112 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                   (aref mode 2)))
                     "mn10-E-186-radical")
              (equal (gethash 112 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                   (aref mode 6)))
                     "mn7-E-186-radical")
              (equal (gethash 112 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                   (aref mode 10)))
                     "mn5-E-186-radical")))
  (check "模式向量 cmex 大链/拼片 10/7/5"
         (and (equal (gethash 16 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 3)))
                     "mn10-E-138-parenleft.alt2")
              (equal (gethash 16 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 7)))
                     "mn7-E-138-parenleft.alt2")
              (equal (gethash 16 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 11)))
                     "mn5-E-138-parenleft.alt2")
              (equal (gethash 48 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 3)))
                     "mn10-E-146-uni239B")
              (equal (gethash 48 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 7)))
                     "mn7-E-146-uni239B")
              (equal (gethash 48 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 11)))
                     "mn5-E-146-uni239B")
              (equal (gethash 50 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 3)))
                     "mn10-E-60-uni23A1")
              (equal (gethash 56 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                  (aref mode 3)))
                     "mn10-E-162-uni23A7")
              (equal (gethash 116 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                                   (aref mode 3)))
                     "mn10-E-188-radical.alt2")))
  (check "模式 cmex116 的 CM extensible recipe 已清除"
         (every (lambda (slot)
                  (null (eikonal.math.typesetting::math-font-char-extensible-parts
                         (aref mode slot) 116)))
                '(3 7 11)))
  (check "模式向量 7pt 的 radical alt2 映射"
         (equal (gethash 113 (eikonal.math.typesetting::math-font-mnsymbol-outlines
                              (aref mode 7)))
                "mn7-E-188-radical.alt2")))

(let* ((cm (cm-formula "\\Bigl( x \\Bigr)"))
       (entry (find-char (box-chars cm) "cmex" 3 16)))
  (check "CM \\Bigl( 的 cmex16 映射为空"
         (and entry
              (null (gethash 16
                             (eikonal.math.typesetting::math-font-mnsymbol-outlines
                              (first entry)))))))

(let* ((cm (cm-formula
            "\\left[ \\frac{\\frac{a}{b}}{\\frac{c}{d}} \\right]"))
       (entry (find-char (box-chars cm) "cmex" 3 20)))
  (check "CM tall bracket 的 cmex20 映射为空"
         (and entry
              (null (gethash 20
                             (eikonal.math.typesetting::math-font-mnsymbol-outlines
                              (first entry)))))))

(let* ((cm (cm-formula "\\sqrt{\\frac{a}{b}}"))
       (entry (find-char (box-chars cm) "cmex" 3 114)))
  (check "CM radical 的 cmex114 映射为空"
         (and entry
              (null (gethash 114
                             (eikonal.math.typesetting::math-font-mnsymbol-outlines
                              (first entry)))))))

(format t "~&@@@ ~d/~d checks passed~%" (- *checks* *failures*) *checks*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
