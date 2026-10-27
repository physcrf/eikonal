(:name "markdown"
 :version "0.1.0"
 :api-version 4
 :kind :runtime
 :summary "Markdown major mode for eikonal"
 :description "Markdown 主模式：标题、引用、列表、围栏、表格与链接"
 :systems ("eikonal.markdown")
 :entry-system "eikonal.markdown"
 :requires ()
 :provides (:modes ("markdown-mode")
            :file-types ("md" "markdown" "mdown" "mkd"))
 :commands (markdown-preview normalize-markdown-buffer markdown-toggle-task-at-point)
 :hooks (markdown-mode-hook))
