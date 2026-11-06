(:name "markdown"
 :version "0.3.0"
 :api-version 13
 :kind :runtime
 :summary "Markdown major mode for eikonal"
 :description "Markdown 主模式：源保真树、块内编辑与渲染（`.md` 以树文档打开）"
 :systems ("eikonal.markdown")
 :entry-system "eikonal.markdown"
 :requires ()
 :provides (:modes ("markdown-mode")
            :file-types ("md" "markdown" "mdown" "mkd"))
 :commands (markdown-preview
            normalize-markdown-buffer
            markdown-view-rendered
            markdown-toggle-task-at-point
            com-markdown-preview
            com-markdown-normalize-buffer
            com-markdown-view-rendered
            com-markdown-toggle-task)
 :hooks (markdown-mode-hook))
