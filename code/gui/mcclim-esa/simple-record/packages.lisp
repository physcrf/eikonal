;;; 定义 eikonal.clim.simple.editor.record 包并导出其输出记录接口。
(cl:defpackage #:eikonal.clim.simple.editor.record
  (:use
   #:common-lisp)

  (:export
   #:relative-coordinates-output-record-mixin
   #:record
   #:line-count))
