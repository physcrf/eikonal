;;;; chat-list-keys.lisp --- `*Chats*` 的 M-x 入口、用户命令与键位。
;;;;
;;;; 从 CHAT-LIST-COMMANDS 拆出（文件大小 ratchet：顶层定义数 35 > 25）：那边只留实现
;;;; （函数 + 内部命令），这边是给人用的那层 —— M-x 名字、C-x l、RET/n/r/a/d/u/TAB/g/q。
(cl:in-package #:eikonal.editor.base)

(define-user-command (chats-open :from com-chats-open :name "Chats open"
                                 :command-table chats-table) ()
  "用户入口：打开光标那条对话。")

(define-user-command (chats-new :from com-chats-new :name "Chats new"
                                :command-table chats-table) ()
  "用户入口：在这个工作区开一条新对话。")

(define-user-command (chats-rename :from com-chats-rename :name "Chats rename"
                                   :command-table chats-table) ()
  "用户入口：重命名当前对话。")

(define-user-command (chats-archive :from com-chats-archive :name "Chats archive"
                                    :command-table chats-table) ()
  "用户入口：归档当前对话。")

(define-user-command (chats-delete :from com-chats-delete :name "Chats delete"
                                   :command-table chats-table) ()
  "用户入口：软删除当前对话（进废纸篓）。")

(define-user-command (chats-restore :from com-chats-restore :name "Chats restore"
                                    :command-table chats-table) ()
  "用户入口：把当前对话恢复回正常清单。")

(define-internal-command (com-chats-next :name "Chats next"
                            :command-table chats-table) ()
  "↓：下一条对话（跳过展开出来的子行）。"
  (chats-move-heading :down))

(define-internal-command (com-chats-previous :name "Chats previous"
                                :command-table chats-table) ()
  "↑：上一条对话（跳过展开出来的子行）。"
  (chats-move-heading :up))

(define-internal-command (com-chats-toggle-fold :name "Chats toggle fold"
                             :command-table chats-table) ()
  "TAB：展开/收起光标那条对话（org 那样）。"
  (chats-toggle-fold-current))

(define-internal-command (com-chats-fold-all :name "Chats fold all"
                            :command-table chats-table) ()
  "S-TAB：全部收起 / 全部展开。"
  (chats-fold-all-current))

(define-user-command (chats-toggle-fold :from com-chats-toggle-fold
                          :name "Chats expand/collapse" :command-table chats-table) ()
  "用户入口：展开/收起光标那条对话。")

(define-user-command (chats-fold-all :from com-chats-fold-all
                       :name "Chats fold all" :command-table chats-table) ()
  "用户入口：全部收起 / 全部展开。")

(define-user-command (chats-scope :from com-chats-scope :name "Chats scope"
                                  :command-table chats-table) ()
  "用户入口：切换清单范围。")

(define-user-command (chats-refresh :from com-chats-refresh :name "Chats refresh"
                                    :command-table chats-table) ()
  "用户入口：刷新对话清单。")

(define-user-command (chats-quit :from com-chats-quit :name "Chats quit"
                                 :command-table chats-table) ()
  "用户入口：关闭对话清单。")

;;; 入口：M-x list-chats / C-x l。原来的迷你缓冲版本还在（M-x chat-switch-minibuffer），
;;; 只是不再占 C-x l。
(define-internal-command (com-list-chats
                          :name "Switch to another chat in this workspace"
                          :command-table global-table) ()
  "列出对话清单（本工作区 / 全部 / 归档），RET 把那条交给左侧面板。"
  (chats-show))

(define-user-command (list-chats :from com-list-chats
                                 :name "Switch to another chat in this workspace"
                                 :command-table global-table) ()
  "用户入口：打开对话清单。")

;;; C-x l：列对话（l = list）。C-x 那一族里 l 还空着（b 切缓冲区、e 收放编辑区、
;;; f/n/t/u/x 与 C-f/C-n/C-s/C-w 都已有主）。
(tbl:set-key 'list-chats 'global-table '((#\x :control) (#\l)))

(bind-key 'chats-table '(#\Return) 'com-chats-open)
(bind-key 'chats-table '(:return) 'com-chats-open)
(bind-key 'chats-table '(#\n) 'com-chats-new)
(bind-key 'chats-table '(#\r) 'com-chats-rename)
(bind-key 'chats-table '(#\a) 'com-chats-archive)
(bind-key 'chats-table '(#\d) 'com-chats-delete)
(bind-key 'chats-table '(#\u) 'com-chats-restore)
(bind-key 'chats-table '(:down) 'com-chats-next)
(bind-key 'chats-table '(:up) 'com-chats-previous)
(bind-key 'chats-table '(:tab) 'com-chats-toggle-fold)
(bind-key 'chats-table '(#\Tab) 'com-chats-toggle-fold)
(bind-key 'chats-table '(:backtab) 'com-chats-fold-all)
(bind-key 'chats-table '(#\Tab :shift) 'com-chats-fold-all)
(bind-key 'chats-table '(#\s) 'com-chats-scope)
(bind-key 'chats-table '(#\g) 'com-chats-refresh)
(bind-key 'chats-table '(#\q) 'com-chats-quit)
;; Esc 也关清单：父表（DOCUMENT-SURFACE-TABLE）那个键是「退出编辑器」，清单是
;; 一次性整页视图，关掉就该销毁并还原布局。两种键形都绑（SDL2 编辑键只报键名）。
(bind-key 'chats-table '(:escape) 'com-chats-quit)
(bind-key 'chats-table '(#\Escape) 'com-chats-quit)
