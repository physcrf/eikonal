;;; 让 base:buffer 具备 ESCLADOS 的缓冲区协议：用 stealth mixin 把 buf:buffer-mixin
;;; 混入 base:buffer。
(cl:in-package #:eikonal.editor.base)

(eikonal.stealth-mixin:define-stealth-mixin
    buffer (buf:buffer-mixin)
  base:buffer
  ())
