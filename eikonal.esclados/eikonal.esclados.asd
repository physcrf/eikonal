(cl:in-package #:asdf-user)

(defsystem "eikonal.esclados"
  :depends-on ("eikonal.clim.core"
               "eikonal.esclados.utilities"
               "eikonal.esclados.minibuffer"
               "eikonal.esclados.command.processing"
               "eikonal.esclados.buffer"
               "eikonal.esclados.command.table.manipulation"
               "eikonal.esclados.pane"
               "eikonal.esclados.frame"
               "eikonal.esclados.top.level"
               "eikonal.esclados.command.parser"
               "eikonal.esclados.standard.key.bindings"
               "eikonal.esclados.keyboard.macros"
               "eikonal.esclados.info.pane")
  :license "BSD 2-clause, see file LICENSE.text"
  :serial t)
