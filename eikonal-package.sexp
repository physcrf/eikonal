(:name "markdown"
 :version "0.3.0"
 :api-version 13
 :kind :runtime
 :summary "Markdown major mode for eikonal"
 :description "Markdown 主模式：标题、引用、列表、围栏、表格结构编辑与链接"
 :systems ("eikonal.markdown")
 :entry-system "eikonal.markdown"
 :requires ()
 :provides (:modes ("markdown-mode")
            :file-types ("md" "markdown" "mdown" "mkd"))
 :commands (markdown-preview
            normalize-markdown-buffer
            markdown-toggle-task-at-point
            markdown-bold
            markdown-italic
            markdown-code
            markdown-promote-heading
            markdown-demote-heading
            markdown-heading-level-1
            markdown-heading-level-2
            markdown-heading-level-3
            markdown-heading-level-4
            markdown-heading-level-5
            markdown-heading-level-6
            markdown-toggle-bullet
            markdown-toggle-quote
            markdown-toggle-fence
            markdown-insert-link
            markdown-table-edit-cell
            markdown-table-next-cell
            markdown-table-previous-cell
            markdown-table-insert-row-above
            markdown-table-insert-row-below
            markdown-table-delete-row
            markdown-table-insert-column-left
            markdown-table-insert-column-right
            markdown-table-delete-column
            markdown-table-cycle-alignment
            com-markdown-preview
            com-markdown-normalize-buffer
            com-markdown-toggle-task
            com-markdown-bold
            com-markdown-italic
            com-markdown-code
            com-markdown-promote-heading
            com-markdown-demote-heading
            com-markdown-heading-level-1
            com-markdown-heading-level-2
            com-markdown-heading-level-3
            com-markdown-heading-level-4
            com-markdown-heading-level-5
            com-markdown-heading-level-6
            com-markdown-toggle-bullet
            com-markdown-toggle-quote
            com-markdown-toggle-fence
            com-markdown-insert-link
            com-markdown-table-edit-cell
            com-markdown-table-next-cell
            com-markdown-table-previous-cell
            com-markdown-table-insert-row-above
            com-markdown-table-insert-row-below
            com-markdown-table-delete-row
            com-markdown-table-insert-column-left
            com-markdown-table-insert-column-right
            com-markdown-table-delete-column
            com-markdown-table-cycle-alignment)
 :hooks (markdown-mode-hook))
