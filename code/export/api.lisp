;;;; 公共 API：export-page / export-document。
;;;;
;;;; 两者都只做「document → 已分页 page → 后端」。排版只做一次；多页共用同一份
;;;; layout，页与页之间只差 y0/y1。
(cl:in-package #:eikonal.export)

(defun measure-pages (document &key (page-size *default-page-size*)
                                    (margins *default-margins*) (dpi *default-dpi*)
                                    line-break justify cjk-spacing equation-numbers
                                    base-text-style)
  "用一台小的离屏设备量文字并分页；设备只提供字体映射，不参与绘制。"
  (let ((device (eikonal.clim.raster-image:make-raster-device
                 :width 32 :height 32 :scale 1)))
    (unwind-protect
         (let ((stream (clim:medium-sheet (clim:device-medium device))))
           (declare (ignore dpi))
           ;; 导出层没有窗格；调用方给一个 base text-style（例如 eikonal 的
           ;; document-surface-base-text-style）就能按当前字体 profile 量字。
           (when base-text-style
             (setf (clim:medium-text-style stream) base-text-style))
           (document-pages document
                           :page-size page-size
                           :margins margins
                           :stream stream
                           :line-break line-break
                           :justify justify
                           :cjk-spacing cjk-spacing
                           :equation-numbers equation-numbers))
      ; swallow-ok: 导出测量后关闭 device 的清理
      (ignore-errors (clim:device-end device)))))

(defun select-pages (pages selection)
  "SELECTION（:ALL / 页号 / 页号列表）→ 页列表；越界发 EXPORT-PAGE-RANGE-ERROR。"
  (let* ((total (length pages))
         (indexes (cond ((eq selection :all) (loop for i from 1 to total collect i))
                        ((integerp selection) (list selection))
                        ((listp selection) selection)
                        (t (error 'export-error
                                  :message (format nil ":pages 要是 :all、页号或页号列表，得到 ~s"
                                                   selection))))))
    (loop for index in indexes
          for page = (nth (1- index) pages)
          do (unless page
               (error 'export-page-range-error :index index :count total))
          collect page)))

(defun export-page (document pathname
                    &key (page 1) (format :png)
                      (page-size *default-page-size*) margins
                      (dpi *default-dpi*) scale background
                      (line-break :greedy) justify cjk-spacing
                      equation-numbers)
  "把 DOCUMENT 的第 PAGE 页写到 PATHNAME（单页）。

FORMAT 目前是 :PNG 或 :SVG；:SCALE 优先于 DPI。返回写出的 pathname。"
  (let ((backend (find-export-backend format)))
    (if (eq (export-backend-name backend) :latex)
        ;; 整文档格式：直接给后端，让它发自己的范围错误（不排版）。
        (backend-page backend nil pathname
                      :dpi dpi :scale scale :background background)
        (let* ((pages (measure-pages document
                                     :page-size page-size :margins margins :dpi dpi
                                     :line-break line-break :justify justify
                                     :cjk-spacing cjk-spacing
                                     :equation-numbers equation-numbers))
               (selected (select-pages pages page)))
          (backend-page backend (first selected) pathname
                        :dpi dpi :scale scale :background background)))))

(defun export-document (document directory
                        &key (format :png) (pages :all) (basename "page")
                          (page-size *default-page-size*) margins
                          (dpi *default-dpi*) scale background
                          (line-break :greedy) justify cjk-spacing
                          equation-numbers engine citations base-text-style)
  "把 DOCUMENT 的一页/多页写进 DIRECTORY。

FORMAT 是 :PNG / :SVG（每页一个 `<basename>-<n>.<ext>`）或 :LATEX（一个
`<basename>.tex`，需要先加载 `eikonal.export/latex`）。返回写出的 pathname 列表。"
  (let ((backend (find-export-backend format)))
    (if (eq (export-backend-name backend) :latex)
        ;; 整文档格式：不排版、不分页；语义投影自己读 document。
        (backend-document backend nil directory
                          :document document
                          :basename basename
                          :engine engine
                          :citations citations
                          :dpi dpi :scale scale :background background
                          :page-size page-size :margins margins)
        (let* ((all-pages (measure-pages document
                                         :page-size page-size :margins margins :dpi dpi
                                         :line-break line-break :justify justify
                                         :cjk-spacing cjk-spacing
                                         :equation-numbers equation-numbers
                                         :base-text-style base-text-style))
               (selected (select-pages all-pages pages)))
          (backend-document backend selected directory
                            :document document
                            :basename basename
                            :dpi dpi :scale scale :background background
                            :base-text-style base-text-style
                            :page-size page-size :margins margins)))))
