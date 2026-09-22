(defsystem "second-climacs-clim"
  ;; The core editor: no language extension is listed here.  Language support
  ;; enters through SECOND-CLIMACS-EXTENSIONS (see the repository root), which
  ;; is why this system builds and runs without any syntax analyzer at all.
  :depends-on ("second-climacs-clim-base"
               "second-climacs-clim-fundamental-view"
               "esclados-info-pane")
  :serial t
  :components ((:file "gui")
               ;; 标签栏：浏览器式的一行标签，每个缓冲区一个（见 tab-bar.lisp）
               (:file "tab-bar")
               ;; 窗口分区（分/合窗格）：见 windows.lisp
               (:file "windows")
               (:file "io"))
  ;; Executable
  :build-operation asdf:program-op
  :build-pathname  "second-climacs"
  :entry-point     "second-climacs-clim-base:climacs")
