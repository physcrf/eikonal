(cl:in-package #:asdf-user)

(defsystem #:eikonal.cluffer
  :description "Library providing a protocol for text-editor buffers."
  :author "Robert Strandh <robert.strandh@gmail.com>"
  :license "FreeBSD" ; see file LICENSE.text
  :depends-on (#:eikonal.cluffer.base
               #:eikonal.cluffer.standard.line
               #:eikonal.cluffer.standard.buffer
               #:eikonal.cluffer.simple.line
               #:eikonal.cluffer.simple.buffer)
  :in-order-to ((test-op (test-op "eikonal.cluffer.test"))))
