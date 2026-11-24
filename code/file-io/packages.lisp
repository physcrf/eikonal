;;; EIKONAL.FILE-IO：文件后缀 → 外部表示的注册表（PB1 Phase C）。
(cl:defpackage #:eikonal.file-io
  (:use #:common-lisp)
  (:export
   #:+document-file-type+
   #:+document-format-version+
   #:*file-formats*
   #:register-file-format
   #:unregister-file-format
   #:file-format-for-path
   #:document-file-p))
