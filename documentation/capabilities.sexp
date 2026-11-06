(:tool_count 14 :tools
 ((:name "chat-interrupt" :kind :command :safety :write :approval :never
   :undo_group nil :description "用户入口：打断当前会话正在跑的回合。")
  (:name "comment-line" :kind :command :safety :write :approval :never
   :undo_group t :description "用户入口：用当前模式的注释前缀注释当前行。")
  (:name "delete-other-windows" :kind :command :safety :write :approval :never
   :undo_group nil :description "用户入口：只留当前窗格（C-M-1）。")
  (:name "delete-window" :kind :command :safety :write :approval :never
   :undo_group nil :description "用户入口：关掉当前窗格（C-M-0）。")
  (:name "new-chat" :kind :command :safety :write :approval :never :undo_group
   nil :description "用户入口：为当前标签页开一条新对话。")
  (:name "redo" :kind :command :safety :write :approval :never :undo_group nil
   :description "用户入口：重做一步。")
  (:name "revert-buffer" :kind :command :safety :destructive :approval :ask
   :undo_group t :description "用户入口：按盘上那份重读当前缓冲区。")
  (:name "save-buffer" :kind :command :safety :write :approval :never
   :undo_group nil :description "用户入口：把当前缓冲区存回它的文件（C-x C-s）。")
  (:name "set-mode" :kind :command :safety :write :approval :never :undo_group
   nil :description "用户入口：把当前缓冲区换到 MODE。")
  (:name "split-window" :kind :command :safety :write :approval :never
   :undo_group nil :description "用户入口：把当前窗格一分为二（C-M-3 并排 / C-M-2 上下）。")
  (:name "toggle-main-document-surface" :kind :command :safety :write :approval
   :never :undo_group nil :description
   "用户入口：主编辑区 surface / line view 切换（C-x C-v）。")
  (:name "toggle-read-only" :kind :command :safety :write :approval :never
   :undo_group nil :description "用户入口：在当前缓冲区上开/关只读。")
  (:name "uncomment-line" :kind :command :safety :write :approval :never
   :undo_group t :description "用户入口：去掉当前行行首的注释前缀。")
  (:name "undo" :kind :command :safety :write :approval :never :undo_group nil
   :description "用户入口：撤销当前缓冲区/行内对象的一步。")))
