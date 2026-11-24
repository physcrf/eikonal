;;; EIKONAL.FILE-IO：文件后缀 → 外部表示的注册表（PB1 Phase C）。
(cl:defpackage #:eikonal.file-io
  (:use #:common-lisp)
  (:local-nicknames
   (#:doc #:eikonal.document))
  (:import-from #:eikonal.page
                #:document
                #:document-elements
                #:document-read-only-p
                #:read-page-header-from-string
                #:page-header-requires
                #:page-header-body-start
                #:page-header-read-only-p
                #:eval-page-form)
  (:export
   #:load-document
   #:load-document-from-stream
   #:+document-file-type+
   #:+document-format-version+
   #:*file-formats*
   #:register-file-format
   #:unregister-file-format
   #:file-format-for-path
   #:document-file-p))
