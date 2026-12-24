;;;; eikonal.export 的公共面。
(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.export
  (:use #:common-lisp)
  (:local-nicknames
   (#:clim #:eikonal.clim)
   (#:doc #:eikonal.document)
   (#:ts #:eikonal.typesetting)
   (#:tsclim #:eikonal.typesetting.clim)
   (#:climi #:eikonal.clim.internals)
   (#:clime #:eikonal.clim.extensions))
  (:export
   ;; 条件
   #:export-error
   #:export-error-message
   #:export-unsupported-format
   #:export-format
   #:export-page-range-error
   #:export-page-index
   #:export-page-count
   #:export-latex-error
   ;; 页面模型
   #:page
   #:page-p
   #:make-page
   #:page-index
   #:page-width
   #:page-height
   #:page-margins
   #:page-layout
   #:page-y0
   #:page-y1
   #:page-document
   #:page-content-width
   #:page-content-height
   #:page-content-x
   #:page-content-y
   #:page-size
   #:page-size-sizes
   #:*default-dpi*
   #:*default-page-size*
   #:*default-margins*
   ;; 排版/分页
   #:layout-document
   #:document-pages
   #:page-count
   ;; 后端
   #:export-backend
   #:export-backend-name
   #:find-export-backend
   #:register-export-backend
   #:backend-page
   #:backend-document
   #:render-page-to-file
   ;; 公共 API
   #:export-page
   #:export-document
   #:export-page-filename
   ;; PNG 低层入口（审计/测试用）
   #:write-png-file
   #:render-page-png
   ;; SVG 低层入口
   #:render-page-svg
   #:svg-for-page
   ;; 公式轮廓记录 → 轮廓坐标（给 SVG/PDF 等记录翻译器共享）
   #:outline-contours-output-record-contours))
