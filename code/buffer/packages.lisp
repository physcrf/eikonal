;;; EIKONAL.BUFFER：缓冲区协议（PB1 Phase C 的第一个真实拆包）。
;;;
;;; 这里只放 BUFFER 基类、它的槽访问器和只读/本地值协议；TEXT-BUFFER 等具体
;;; 存储在 EIKONAL.BASE，加载时从这里导入。内部槽访问器 `%BUFFER-PACKAGE` 仍导出，
;;; 因为 base 的 MODE-EVAL 需要它；等 mode 包拆出去后再收。
(cl:defpackage #:eikonal.buffer
  (:use #:common-lisp)
  (:local-nicknames
   (#:edit #:eikonal.text.editing))
  (:export
   #:buffer
   #:buffer-saved-document
   #:buffer-file-format
   #:buffer-name
   #:%buffer-package
   #:buffer-filepath
   #:buffer-file-write-time
   #:buffer-file-saved-p
   #:buffer-change-generation
   #:buffer-read-only-p
   #:buffer-lazy-layout-p
   #:buffer-properties
   #:buffer-local-value
   #:note-whole-buffer-change
   #:*allow-read-only-edit*
   #:check-buffer-writable
      #:add-decoration
   #:adjust-decorations-for-deletion
   #:adjust-decorations-for-insertion
   #:adjust-decorations-for-line-join
   #:adjust-decorations-for-line-split
   #:adjust-decorations-for-region-deletion
   #:adjust-decorations-for-string-insertion
   #:buffer-decorations
   #:clear-decorations
   #:consume-decoration-change
   #:decorated-buffer-mixin
   #:decoration-attributes-at
   #:decoration-change-line
   #:decoration-change-serial
   #:decoration-covers-p
   #:decoration-p
   #:decoration-start-line
   #:decoration-start-column
   #:decoration-end-line
   #:decoration-end-column
   #:decorations
   #:line-decoration-list
   #:make-decoration
   #:map-decorations
   #:map-position-after-line-join
   #:map-position-after-line-split
   #:map-position-after-region-deletion
   #:map-position-after-string-insertion
   #:note-decoration-change
   #:remove-decorations-with-tag
   #:replace-decorations
   ))