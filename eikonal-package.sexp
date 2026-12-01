(:name "markdown"
 :version "1.0.0"
 :api-version 13
 :kind :runtime
 :summary "Markdown major mode for eikonal"
 :description "Markdown 主模式：源保真树、块内编辑与渲染（`.md` 以树文档打开）"
 :systems ("eikonal.markdown")
 :entry-system "eikonal.markdown"
 :requires ()
 :provides (:modes ("markdown-mode")
            :file-types ("md" "markdown" "mdown" "mkd"))
 :commands (com-markdown-normalize-buffer
            com-markdown-preview
            com-markdown-toggle-task
            com-markdown-tree-cycle-align
            com-markdown-tree-delete-column
            com-markdown-tree-delete-row
            com-markdown-tree-insert-code-block
            com-markdown-tree-insert-column
            com-markdown-tree-insert-heading
            com-markdown-tree-insert-list-item
            com-markdown-tree-insert-quote
            com-markdown-tree-insert-row
            com-markdown-tree-toggle-task
            com-markdown-view-rendered
            markdown-format-buffer
            markdown-preview
            markdown-toggle-task-at-point
            markdown-view-rendered
            normalize-markdown-buffer)
 :hooks (markdown-mode-hook))
