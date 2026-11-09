;;;; filling.lisp --- Fill operations.
;;;;
;;;; Copyright (C) 2023, 2024 Jan Moringen <jmoringe@techfak.uni-bielefeld.de>
;;;;
;;;; The Cluffer implementation is gone with the backend.  The generics
;;;; INSERT-WORDS-FILL / FILL-WORDS stay in protocol.lisp; the editor has no
;;;; document-cursor implementation yet (M-q is not wired), so there are no
;;;; methods here.

(cl:in-package #:eikonal.text.editing)
