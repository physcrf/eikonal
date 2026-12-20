;;; IMG-R1/R2/R4：provider seam、SVG 源码字符串、DSL 代码绘图、导出 spec/assets。
;;;
;;;   sbcl --non-interactive --load tests/check-image-provider.lisp
;;;
;;; 不依赖 eikonal.pdf（PDF 只测 spec/复制，不测屏幕 provider）。
(cl:in-package #:cl-user)
(require :asdf)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(defparameter *bootstrap*
  (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))

(unless (probe-file *bootstrap*)
  (format *error-output* "~&找不到 eikonal 的 dev/bootstrap.lisp：~a~%" *bootstrap*)
  (uiop:quit 2))
(load *bootstrap*)
(load (merge-pathnames "test-support.lisp" *tests-directory*))

(let ((fasl (merge-pathnames "_eikonal-fasl/" *root*)))
  (ensure-directories-exist fasl)
  (setf asdf:*user-cache* (merge-pathnames "user-cache/" fasl))
  (asdf:initialize-output-translations
   `(:output-translations
     (,(merge-pathnames "**/*.*" *workspace*) ,(merge-pathnames "**/*.*" fasl))
     :inherit-configuration)))

(asdf:load-asd (merge-pathnames "eikonal.image.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.image"))

;;; ---------------------------------------------------------------------------
;;; 格式推断
;;; ---------------------------------------------------------------------------

(let ((png (eikonal.image:make-image "a.png"))
      (jpg (eikonal.image:make-image "a.jpg"))
      (svg (eikonal.image:make-image "a.svg"))
      (pdf (eikonal.image:make-image "a.pdf" :page 3))
      (markup (eikonal.image:make-image "<svg width=\"10\" height=\"10\"/>" :format :svg))
      (drawing (eikonal.image:make-drawing "(drawing :width 10 :height 10)")))
  (check "路径 .png → :png" (eq (eikonal.image:image-object-format png) :png))
  (check "路径 .jpg → :jpeg" (eq (eikonal.image:image-object-format jpg) :jpeg))
  (check "路径 .svg → :svg" (eq (eikonal.image:image-object-format svg) :svg))
  (check "路径 .pdf → :pdf 且保留页号"
         (and (eq (eikonal.image:image-object-format pdf) :pdf)
              (= 3 (eikonal.image:image-object-page pdf))))
  (check "SVG 源码字符串 → :svg"
         (eq (eikonal.image:image-object-format markup) :svg))
  (check "DSL 对象 → :dsl"
         (eq (eikonal.image:image-object-format drawing) :dsl)))

;;; ---------------------------------------------------------------------------
;;; provider 注册/分发
;;; ---------------------------------------------------------------------------

(unwind-protect
     (progn
       (eikonal.image:register-image-format-provider
        :fake-format
        :name "fake"
        :package "test"
        :intrinsic-size (lambda (object)
                          (declare (ignore object))
                          (values 12 34))
        :render-screen (lambda (object)
                         (declare (ignore object))
                         :fake-pattern)
        :export-spec (lambda (object)
                       (declare (ignore object))
                       (list :format :fake-format :source "fake")))
       (let ((object (eikonal.image:make-image "x.fake-format"
                                               :format :fake-format)))
         (check "自定义 provider 被 image-object 查到"
                (string= "fake"
                         (eikonal.image:image-provider-name
                          (eikonal.image:image-object-provider object))))
         (multiple-value-bind (width height)
             (eikonal.editor.api:inline-object-metrics object nil)
           (check "自定义 provider 的固有尺寸参与排版"
                  (and (= 12 width) (= 34 height))
                  (format nil "~dx~d" width height)))
         (check "自定义 provider 的屏幕 pattern 被采用"
                (eq (eikonal.image:image-object-pattern object) :fake-pattern))
         (check "自定义 provider 的 export spec 被采用"
                (eq :fake-format
                    (getf (eikonal.image:image-object-export-spec object)
                          :format)))))
  (check "provider 可以摘掉"
         (progn
           (eikonal.image:unregister-image-format-provider :fake-format)
           (null (eikonal.image:find-image-format-provider :fake-format)))))

;;; ---------------------------------------------------------------------------
;;; SVG 路径 + 源码字符串
;;; ---------------------------------------------------------------------------

(let* ((directory (merge-pathnames "eikonal-svg-source-test/"
                                   (uiop:temporary-directory)))
       (path (merge-pathnames "one.svg" directory))
       (markup "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"200\" height=\"100\" viewBox=\"0 0 200 100\"><rect x=\"10\" y=\"10\" width=\"20\" height=\"20\"/></svg>"))
  (ensure-directories-exist path)
  (unwind-protect
       (progn
         (with-open-file (out path :direction :output :if-exists :supersede
                                   :external-format :utf-8)
           (write-string markup out))
         (let ((from-string (eikonal.image:make-image markup :format :svg
                                                        :width 100))
               (from-path (eikonal.image:make-image (namestring path)
                                                    :width 100)))
           (multiple-value-bind (width height)
               (eikonal.editor.api:inline-object-metrics from-string nil)
             (check "SVG 源码字符串按固有尺寸排版"
                    (and (= 100 width) (= 50 height))
                    (format nil "~dx~d" width height)))
           (multiple-value-bind (width height)
               (eikonal.editor.api:inline-object-metrics from-path nil)
             (check "SVG 路径与源码同尺寸"
                    (and (= 100 width) (= 50 height))
                    (format nil "~dx~d" width height)))
           (when (eikonal.image::svg-tool-available-p)
             (let ((pattern (eikonal.image:image-object-pattern from-string)))
               (check "SVG 源码字符串能栅格化成 pattern"
                      (and pattern (= 100 (eikonal.clim:pattern-width pattern)))))
             (check "SVG 源码/路径的导出 spec 都是 :svg"
                    (and (eq :svg (getf (eikonal.image:image-object-export-spec
                                         from-string) :format))
                         (eq :svg (getf (eikonal.image:image-object-export-spec
                                         from-path) :format)))))))
    ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
    (ignore-errors (uiop:delete-directory-tree directory :validate t))))
  (let ((directory (merge-pathnames "eikonal-asset-test/"
                                    (uiop:temporary-directory))))
    (unwind-protect
         (let* ((object (eikonal.image:make-image
                         "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"20\" height=\"10\"><rect width=\"20\" height=\"10\" fill=\"#0a0\"/></svg>"
                         :format :svg))
                (asset (eikonal.image:image-object-latex-asset object directory))
                (path (merge-pathnames (getf asset :path) directory))
                (again (eikonal.image:image-object-latex-asset object directory)))
           (check "SVG 源码导出出 assets 文件"
                  (and (probe-file path) (eq :pdf (getf asset :format)))
                  (format nil "~s" asset))
           (check "同一 SVG 两次导出同名（去重）"
                  (equal (getf again :path) (getf asset :path))))
      ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
      (ignore-errors (uiop:delete-directory-tree directory :validate t))))

;;; ---------------------------------------------------------------------------
;;; DSL：解析/校验/编译
;;; ---------------------------------------------------------------------------

(let ((source "(drawing :width 400 :height 240
                  (rect :x 20 :y 20 :width 120 :height 80 :fill \"#eef\")
                  (circle :cx 260 :cy 100 :r 60 :stroke \"#333\")
                  (group (line :x1 20 :y1 220 :x2 380 :y2 220)
                         (text :x 20 :y 30 :text \"hello <world>\" :font-size 14)))"))
  (let ((drawing (eikonal.image:parse-drawing source)))
    (check "DSL 画出画布尺寸"
           (and (= 400 (getf drawing :width)) (= 240 (getf drawing :height))))
    (check "DSL 形状数量（含 group 子形状）"
           (= 3 (length (getf drawing :shapes)))))
  (let* ((object (eikonal.image:make-drawing source :width 420 :alt "示意图")))
    (multiple-value-bind (width height)
        (eikonal.editor.api:inline-object-metrics object nil)
      (check "DSL 对象按显示宽度等比排版"
             (and (= 420 width) (= 252 height))
             (format nil "~dx~d" width height)))
    (check "DSL 对象格式是 :dsl"
           (eq :dsl (eikonal.image:image-object-format object)))
    (check "DSL 导出 spec 带源码"
           (string= source (getf (eikonal.image:image-object-export-spec object)
                                 :source)))
    (when (eikonal.image::svg-tool-available-p)
      (let ((pattern (eikonal.image:image-object-pattern object)))
        (check "DSL 编译成 SVG 后能栅格化"
               (and pattern (= 420 (eikonal.clim:pattern-width pattern)))))))
  (let ((svg (eikonal.image:drawing->svg source)))
    (check "DSL → SVG 有根元素和 XML 转义"
           (and (search "<svg" svg)
                (search "hello &lt;world&gt;" svg)
                (search "</svg>" svg)))))

;; 运行中重载渲染代码时，源码没变但 SVG 输出可能变了；旧代际的 pattern 必须
;; 在下次绘制时自动重算，不能要求重启编辑器。
(let* ((object (eikonal.image:make-drawing "(drawing :width 10 :height 10)"))
       (stale-pattern (list :stale-pattern)))
  (setf (eikonal.image::%pattern-tried-p object) t
        (eikonal.image::%pattern object) stale-pattern
        (eikonal.image::%cache-key object)
        (list :dsl 0 10 eikonal.image::*drawing-render-generation*))
  (eikonal.image::invalidate-drawing-render-cache)
  (check "渲染代际变化后旧 drawing pattern 自动重算"
         (not (eq stale-pattern (eikonal.image:image-object-pattern object)))))

;; 显式 :fill :none 必须落成 fill="none"；被丢掉就会吃 SVG 默认黑填充。
(let ((svg (eikonal.image:drawing->svg
            "(drawing :width 20 :height 20
               (polyline :points \"1,1 10,18 19,1\" :fill :none
                         :stroke \"#101010\" :stroke-width 1.5)
               (polygon :points \"1,1 19,1 10,18\" :fill \"#a0a0a0\" :stroke \"none\"))")))
  (check "DSL 保留显式 :fill :none"
         (search "fill=\"none\"" svg))
  (check "DSL 非 none 填充照常输出"
         (search "fill=\"#a0a0a0\"" svg)))

;; 虚线段是原始 TeXmacs 图形的语言；DSL 直接落成 SVG stroke-dasharray。
(let ((svg (eikonal.image:drawing->svg
            "(drawing :width 30 :height 20
               (line :x1 1 :y1 10 :x2 29 :y2 10 :stroke \"#101010\"
                     :stroke-width 1.5 :stroke-dasharray \"5 4\"))")))
  (check "DSL 保留 stroke-dasharray"
         (search "stroke-dasharray=\"5 4\"" svg)))

(flet ((expect-error (name source)
         (check name
                (handler-case
                    (progn (eikonal.image:parse-drawing source) nil)
                  (eikonal.image:drawing-error () t)
                  (error () nil)))))
  (expect-error "拒绝非白名单形状"
                "(drawing :width 10 :height 10 (system \"echo pwned\"))")
  (expect-error "拒绝未知属性"
                "(drawing :width 10 :height 10 (rect :x 0 :y 0 :width 1 :height 1 :onclick \"x\"))")
  (expect-error "拒绝 #. 读取求值"
                "(drawing :width 10 :height 10 #.(progn (error \"should not run\")))")
  (expect-error "拒绝顶层非 drawing"
                "(circle :cx 1 :cy 1 :r 1)")
  (expect-error "拒绝非法颜色"
                "(drawing :width 10 :height 10 (rect :x 0 :y 0 :width 1 :height 1 :fill \"<script>\"))")
  (expect-error "拒绝缺必填属性"
                "(drawing :width 10 :height 10 (circle :cx 1 :cy 1))")
  (expect-error "拒绝超大源码"
                (format nil "(drawing :width 10 :height 10 ~a)"
                        (make-string (1+ eikonal.image:+drawing-max-source-bytes+)
                                     :initial-element #\Space))))

;;; ---------------------------------------------------------------------------
;;; 导出 spec / assets：PDF 与位图
;;; ---------------------------------------------------------------------------

(let* ((directory (merge-pathnames "eikonal-asset-test2/"
                                   (uiop:temporary-directory)))
       (pdf-path (merge-pathnames "paper.pdf" directory))
       (png-path (merge-pathnames "pixel.png" directory)))
  (ensure-directories-exist pdf-path)
  (unwind-protect
       (progn
         (with-open-file (out pdf-path :direction :output :if-exists :supersede
                                      :element-type '(unsigned-byte 8))
           (write-sequence (map 'vector #'char-code "%PDF-1.4%fake") out))
         (with-open-file (out png-path :direction :output :if-exists :supersede
                                      :element-type '(unsigned-byte 8))
           (write-sequence (map 'vector #'char-code "not-a-real-png") out))
         (let* ((pdf (eikonal.image:make-image (namestring pdf-path) :page 2))
                (spec (eikonal.image:image-object-export-spec pdf))
                (asset (eikonal.image:image-object-latex-asset pdf directory)))
           (check "PDF spec 是 :pdf 且不带页号栅格化"
                  (and (eq :pdf (getf spec :format))
                       (= 2 (getf spec :page))))
           (check "PDF 导出复制原文件并保留 page"
                  (and (eq 2 (getf asset :page))
                       (probe-file (merge-pathnames (getf asset :path)
                                                    directory)))))
         (let* ((png (eikonal.image:make-image (namestring png-path)))
                (asset (eikonal.image:image-object-latex-asset png directory)))
           (check "位图导出复制原扩展名"
                  (and (search ".png" (getf asset :path))
                       (probe-file (merge-pathnames (getf asset :path)
                                                    directory))))
           (check "位图去重：同一来源同名"
                  (equal (getf (eikonal.image:image-object-latex-asset png directory)
                               :path)
                         (getf asset :path)))))
    ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
    (ignore-errors (uiop:delete-directory-tree directory :validate t))))

;;; ---------------------------------------------------------------------------
;;; IMG-R6：编辑入口与源码替换
;;; ---------------------------------------------------------------------------

(let ((object (eikonal.image:make-drawing "(drawing :width 10 :height 10)")))
  (check "insert-drawing / edit-drawing-at-point / reload-drawing-at-point / reload-all-drawings 已定义"
         (and (fboundp (find-symbol "INSERT-DRAWING" "EIKONAL.IMAGE"))
              (fboundp (find-symbol "EDIT-DRAWING-AT-POINT" "EIKONAL.IMAGE"))
              (fboundp (find-symbol "RELOAD-DRAWING-AT-POINT" "EIKONAL.IMAGE"))
              (fboundp (find-symbol "RELOAD-ALL-DRAWINGS" "EIKONAL.IMAGE"))))
  (check "edit-image-page-at-point 已定义"
         (fboundp (find-symbol "EDIT-IMAGE-PAGE-AT-POINT" "EIKONAL.IMAGE")))
  (setf (eikonal.image:image-object-source object)
        "(drawing :width 20 :height 30)")
  (multiple-value-bind (width height)
      (eikonal.editor.api:inline-object-metrics object nil)
    (check "替换 DSL 源码后尺寸重算"
           (and (= 20 width) (= 30 height))
           (format nil "~dx~d" width height))))

(report-audit :label "provider/SVG/DSL 检查")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
