;;; 审计：窗格 SVG 导出（EX2/EX3.4）。
;;;
;;;   sbcl --non-interactive --load check-export-pane-svg.lisp
;;;
;;; 无窗口也能查的部分：命令注册/元数据、页面几何（宽高/margins/y0/y1）、
;;; 无 style 公式号不崩、CFF 轮廓、资源计数、SVG 轮廓。
;;; 真实窗格那一段在 headless 进程里显式 `@@@ 跳过`，不假绿。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.export" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic"))

(defun count-substring (needle text)
  (loop with start = 0
        for position = (search needle text :start2 start)
        while position
        count 1
        do (setf start (+ position (length needle)))))

;;; ---------------------------------------------------------------------------
;;; 1. 命令与元数据
;;; ---------------------------------------------------------------------------

(let ((command (eikonal.editor.api:find-command-by-name
                "export-pane-svg" 'eikonal.editor.api:global-table)))
  (check "export-pane-svg 已登记" (not (null command)))
  (let ((metadata (and command (eikonal.editor.base:command-metadata command))))
    (check "export-pane-svg 元数据：:safety :write"
           (eq :write (getf metadata :safety)) (format nil "~s" metadata))
    (check "export-pane-svg 元数据：:approval :never"
           (eq :never (getf metadata :approval)))
    (check "export-pane-svg 元数据：:agent-callable :yes"
           (eq :yes (getf metadata :agent-callable)))))

;;; ---------------------------------------------------------------------------
;;; 2. 页面几何：margins/y0/y1 原样进 page 与 viewBox
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-block
                                :paragraph
                                (list (eikonal.document:make-text-run
                                       "pane geometry"))))))
       (pages (eikonal.export::measure-pages document))
       (page (eikonal.export:make-page
              :index 1 :width 321 :height 654
              :margins (list 12 0 0 12)
              :layout (eikonal.export:page-layout (first pages))
              :y0 17 :y1 642
              :document document))
       (svg (eikonal.export::svg-for-page page :text-as-paths t)))
  (check "page 宽高" (and (= 321 (eikonal.export:page-width page))
                           (= 654 (eikonal.export:page-height page))))
  (check "page margins 原样" (equal (list 12 0 0 12)
                                    (eikonal.export:page-margins page)))
  (check "page y0/y1 原样" (and (= 17 (eikonal.export:page-y0 page))
                                 (= 642 (eikonal.export:page-y1 page))))
  (check "SVG viewBox 等于窗格尺寸"
         (search "viewBox=\"0 0 321 654\"" svg)))

;;; ---------------------------------------------------------------------------
;;; 3. 无 style 的公式号：base style 回退后仍是合法字号
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "x") #\= 1)
                 :number "1" :style :display :version 1))
       (document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.document:make-block
                                :paragraph
                                (list (eikonal.document:make-text-run "formula ")
                                      (eikonal.document:make-inline-object formula))))))
       (svg (eikonal.export::svg-for-page
             (first (eikonal.export::measure-pages document))
             :text-as-paths t)))
  (check "含公式号的页能导出" (and svg (search "<svg" svg)))
  (check "没有 font-size=NIL"
         (null (search "font-size=\"NIL\"" svg)))
  (check "公式页有 <path> 轮廓" (search "<path " svg)))

;;; ---------------------------------------------------------------------------
;;; 3b. EX3.0：三个固定公式逐字记录，没有多字符 advance 回退
;;; ---------------------------------------------------------------------------

(dolist (case (list (list "superscript"
                          (eikonal.math:sup (eikonal.math:var "x") 2))
                    (list "integral" (eikonal.math:big :int 0 1))
                    (list "fraction"
                          (eikonal.math:frac (eikonal.math:var "a")
                                             (eikonal.math:var "b")))))
  (destructuring-bind (name expression) case
    (let* ((formula (eikonal.math:make-math-formula expression
                                                   :style :inline :version 1))
           (document (eikonal.eikon:make-eikon-document
                      :nodes (list (eikonal.document:make-block
                                    :paragraph
                                    (list (eikonal.document:make-text-run "f ")
                                          (eikonal.document:make-inline-object
                                           formula))))))
           (svg (eikonal.export::svg-for-page
                 (first (eikonal.export::measure-pages document))
                 :text-as-paths t)))
      (check (format nil "~a 公式有 <path>" name) (search "<path " svg))
      (check (format nil "~a 公式没有 <text> 回退" name)
             (null (search "<text " svg)))
      (check (format nil "~a 公式没有失败注释" name)
             (null (search "inline object failed" svg)))
      (check (format nil "~a 公式有逐字 <g> 记录" name)
             (plusp (count-substring "<g" svg))))))

;;; ---------------------------------------------------------------------------
;;; 4. CFF 轮廓（EX3.1）：Noto CJK 的 font-glyph-outline
;;; ---------------------------------------------------------------------------

(let ((font-path "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"))
  (if (not (probe-file font-path))
      (format t "~&@@@ 跳过 CFF 轮廓（没有 ~a）~%" font-path)
      (let* ((device (eikonal.clim.raster-image:make-raster-device
                      :width 32 :height 32))
             (medium (eikonal.clim:device-medium device))
             (port (eikonal.clim:port (eikonal.clim:medium-sheet medium)))
             (font (eikonal.clim.truetype:ensure-freetype-font
                    port font-path 18 :index 0)))
        (unwind-protect
             (dolist (character (list #\中 #\α #\∞))
               (multiple-value-bind (segments advance)
                   (eikonal.clim.truetype:font-glyph-outline font character)
                 (check (format nil "~a 有 CFF 轮廓段" character)
                        (and segments (plusp (length segments))))
                 (check (format nil "~a 的 advance 为正" character)
                        (and advance (plusp advance)))))
          (ignore-errors (eikonal.clim:device-end device))))))

;;; ---------------------------------------------------------------------------
;;; 5. 资源：连续 20 次 svg-for-page，活跃设备回到 0
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-block
                                :paragraph
                                (list (eikonal.document:make-text-run
                                       "resource check"))))))
       (page (first (eikonal.export::measure-pages document)))
       (leaked 0)
       (created eikonal.clim.raster-image:*raster-device-counter*))
  (dotimes (index 20)
    (eikonal.export::svg-for-page page :text-as-paths t)
    (unless (zerop eikonal.clim.raster-image:*raster-device-live-counter*)
      (incf leaked)))
  (check "20 次 svg-for-page 后无活跃设备" (zerop leaked)
         (format nil "leaked=~d live=~d" leaked
                 eikonal.clim.raster-image:*raster-device-live-counter*))
  (check "20 次 svg-for-page 确实创建设备"
         (>= (- eikonal.clim.raster-image:*raster-device-counter* created) 20)))

;;; ---------------------------------------------------------------------------
;;; 6. 真实窗格：headless 进程里显式跳过
;;; ---------------------------------------------------------------------------

;; 审计进程不创建窗口；真实窗格导出（含焦点/滚动/1 帧内可见）由 EX2 §6.2 的
;; 现场验收覆盖，这里显式跳过，不把它算成通过。
(format t "~&@@@ 跳过 真实窗格导出（审计进程无窗口；现场验收见 EX2 §6.2）~%")

(unless (report-audit :label "窗格 SVG 导出检查")
  (uiop:quit 1))
