;;;; 窗格视图导出：把编辑窗格**当前显示的那份 layout** 原样写成 SVG。
;;;;
;;;; EX2 的最小可用版本：与 EX1 的 A4 重排导出不同，这里不重新排版——layout 来自
;;;; `eikonal.editor.surface:document-surface-layout`，页面几何来自窗格的尺寸/滚动/inset，所以断行与窗口
;;;; 同源，可用于逐像素对比。光标、选区、焦点框、presentation 高亮不导出（它们不在
;;;; layout 里）。
;;;;
;;;; `eikonal.export` 是懒加载的可选系统：本文件在读取期不能出现 `eikonal.export:`
;;;; 符号（否则没装导出层时 eikonal.editor 直接编译失败），一律用 FIND-SYMBOL 现找。
(cl:in-package #:eikonal.editor.surface)

;;; ---------------------------------------------------------------------------
;;; eikonal.export 延迟加载
;;; ---------------------------------------------------------------------------

(defun %load-export-system ()
  (unless (find-package "EIKONAL.EXPORT")
    (handler-case
        (asdf:load-system "eikonal.export")
      (error (condition)
        (error "无法加载 eikonal.export（窗格 SVG 导出需要它）：~a" condition)))))

(defun %export-function (name)
  (let ((symbol (and (find-package "EIKONAL.EXPORT")
                     (find-symbol name "EIKONAL.EXPORT"))))
    (unless (and symbol (fboundp symbol))
      (error "eikonal.export 没有 ~a；导出系统可能没装好" name))
    (symbol-function symbol)))

;;; ---------------------------------------------------------------------------
;;; 取窗格、layout 与页面几何
;;; ---------------------------------------------------------------------------

(defun %pane-export-target ()
  "导出目标：主编辑窗格（不是焦点窗格）。

焦点常在聊天输入框/帮助页上；`DOCUMENT-SURFACE-CURRENT-PANE` 按焦点找，直接用它
会导出一块没有文档的小窗格。这里固定取 frame 的主 document surface。"
  (let* ((frame (and (boundp 'eikonal.clim:*application-frame*)
                     eikonal.clim:*application-frame*))
         (pane (and frame (eikonal.editor.surface:document-surface-pane-of-frame frame)))
         (session (and pane (eikonal.editor.surface:document-surface-session pane)))
         (document (and session (base:session-document session))))
    (unless (and pane session document)
      (error "当前窗口没有可导出的编辑页"))
    (values pane session document)))

(defun %pane-export-geometry (pane session)
  "窗格可见区的 (values width height scroll layout inset base-style)。"
  (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
         (width (round (eikonal.clim:bounding-rectangle-width pane)))
         (height (eikonal.editor.surface:document-surface-view-height pane))
         (scroll (max 0 (min (base:view-state-scroll (base:session-view-state session))
                             (eikonal.editor.surface:document-surface-scroll-limit pane))))
         (inset (ui-body-padding))
         (base-style (eikonal.clim:medium-text-style pane)))
    (unless (and layout (plusp width) (> height inset))
      (error "窗格还没有可导出的版面（~dx~d，inset ~d）" width height inset))
    (values width height scroll layout inset base-style)))

(defun %pane-export-page (pane session)
  "把窗格可见区做成 eikonal.export 的 page；返回 (values page width height)。"
  (multiple-value-bind (width height scroll layout inset base-style)
      (%pane-export-geometry pane session)
    (declare (ignore base-style))
    (values (funcall (%export-function "MAKE-PAGE")
                     :index 1
                     :width width
                     :height height
                     ;; 上、左留 inset：窗格把 layout 画在 (inset, inset)；
                     ;; 右/下不裁，SVG viewBox 自己截到页宽高。
                     :margins (list inset 0 0 inset)
                     :layout layout
                     :y0 scroll
                     :y1 (+ scroll (- height inset))
                     :document (base:session-document session))
            width height)))

(defun %pane-export-pathname (document)
  "`<文档目录>/<basename>-pane.svg`；重名时加 -2、-3…"
  ; swallow-ok: 导出命令的当前文档路径探测回落
  (let* ((path (ignore-errors (eikonal.document:document-pathname document)))
         (directory (if path
                        (uiop:pathname-directory-pathname path)
                        (user-homedir-pathname)))
         (base (or (and path (pathname-name path)) "pane")))
    (loop for index from 1
          for name = (if (= index 1)
                         (format nil "~a-pane.svg" base)
                         (format nil "~a-pane-~d.svg" base index))
          for candidate = (merge-pathnames name directory)
          unless (probe-file candidate)
            return candidate)))

(defun export-pane-svg-file (&key pathname)
  "把当前主编辑窗格可见的 layout 写成 SVG；返回 (values pathname width height)。

PATHNAME 给定时用它（并确保父目录存在）；否则用 `%PANE-EXPORT-PATHNAME` 的
默认名（不覆盖已有文件）。"
  (%load-export-system)
  (multiple-value-bind (pane session document) (%pane-export-target)
    (multiple-value-bind (page width height) (%pane-export-page pane session)
      (let* ((pathname (or pathname (%pane-export-pathname document)))
             (pathname (uiop:parse-native-namestring (namestring pathname))))
        (when (uiop:directory-pathname-p pathname)
          (error "导出路径是目录：~a" pathname))
        (ensure-directories-exist pathname)
        (funcall (%export-function "RENDER-PAGE-SVG")
                 page pathname
                 ;; 与窗口同源：按窗格的 profile + buffer/mode 解析出的 base
                 ;; text-style；公式号等没有显式 style 的盒也用它。
                 :base-text-style (eikonal.editor.surface:document-surface-base-text-style pane session)
                 ;; 逐像素对比需要轮廓；<text> 会让 rsvg/浏览器各挑一种字体。
                 :text-as-paths t)
        (values pathname width height)))))

;;; ---------------------------------------------------------------------------
;;; M-x export-pane-svg
;;; ---------------------------------------------------------------------------

(define-user-command (export-pane-svg
                      :name "Export pane SVG"
                      :command-table global-table
                      :safety :write :approval :never
                      :agent-callable :yes)
    ()
  "把当前编辑窗格可见的内容原样导出成 SVG（所见即所得；不含光标/选区/高亮）。

与 `export-document :format :svg` 不同：这里不按 A4 重排，断行、位置、页面尺寸
都来自窗格自己缓存的 layout，所以可以和窗口截图逐像素对比。"
  (handler-case
      (let ((prefix eikonal.clim.esa.command-processor:*current-numeric-argument*))
        (multiple-value-bind (pane session document) (%pane-export-target)
          (declare (ignore pane session))
          (let ((pathname
                  (if prefix
                      (uiop:parse-native-namestring
                       (eikonal.clim:accept
                        'string
                        :prompt "SVG 路径"
                        :default (namestring (%pane-export-pathname document))))
                      nil)))
            (multiple-value-bind (written width height)
                (export-pane-svg-file :pathname pathname)
              (display-message "SVG: ~a（~dx~d）" written width height)))))
    (error (condition)
      (display-message "导出窗格 SVG 失败：~a" condition))))
