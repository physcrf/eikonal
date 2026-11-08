;;; 包菜单的命令与按键绑定。
;;; 菜单实现见 PACKAGES-MENU.LISP。
(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-package-menu-install :name "Package menu install"
                                          :command-table package-menu-table) ()
  (package-menu-mark :install))

(define-internal-command (com-package-menu-delete :name "Package menu delete"
                                         :command-table package-menu-table) ()
  (package-menu-mark :delete))

(define-internal-command (com-package-menu-mark-upgrades :name "Package menu mark upgrades"
                                                :command-table package-menu-table) ()
  (package-menu-mark-all-upgrades))

(define-internal-command (com-package-menu-unmark :name "Package menu unmark"
                                         :command-table package-menu-table) ()
  (package-menu-unmark-current))

(define-internal-command (com-package-menu-execute :name "Package menu execute"
                                          :command-table package-menu-table) ()
  (package-menu-execute-current))

(define-internal-command (com-package-menu-refresh :name "Package menu refresh"
                                          :command-table package-menu-table) ()
  (package-menu-refresh-current))

(define-internal-command (com-package-menu-describe :name "Package menu describe"
                                           :command-table package-menu-table) ()
  (package-menu-describe-current))

(define-internal-command (com-package-menu-quit :name "Package menu quit"
                                       :command-table package-menu-table) ()
  (package-menu-quit-current))

(define-user-command (package-menu-install :from com-package-menu-install :name "Package menu install"
                                           :command-table package-menu-table) ()
  "用户入口：标记安装当前行。")

(define-user-command (package-menu-delete :from com-package-menu-delete :name "Package menu delete"
                                          :command-table package-menu-table) ()
  "用户入口：标记删除当前行。")

(define-user-command (package-menu-mark-upgrades :from com-package-menu-mark-upgrades :name "Package menu mark upgrades"
                                                 :command-table package-menu-table) ()
  "用户入口：标记全部可升级包。")

(define-user-command (package-menu-unmark :from com-package-menu-unmark :name "Package menu unmark"
                                          :command-table package-menu-table) ()
  "用户入口：取消当前行的标记。")

(define-user-command (package-menu-execute :from com-package-menu-execute :name "Package menu execute"
                                           :command-table package-menu-table) ()
  "用户入口：执行当前包菜单里的标记。")

(define-user-command (package-menu-refresh :from com-package-menu-refresh :name "Package menu refresh"
                                           :command-table package-menu-table) ()
  "用户入口：刷新包菜单。")

(define-user-command (package-menu-describe :from com-package-menu-describe :name "Package menu describe"
                                            :command-table package-menu-table) ()
  "用户入口：描述当前行的包。")

(define-user-command (package-menu-quit :from com-package-menu-quit :name "Package menu quit"
                                        :command-table package-menu-table) ()
  "用户入口：关闭包菜单。")

(tbl:set-key 'package-menu-install 'package-menu-table '(#\i))
(tbl:set-key 'package-menu-delete 'package-menu-table '(#\d))
(tbl:set-key 'package-menu-mark-upgrades 'package-menu-table '(#\U))
(tbl:set-key 'package-menu-unmark 'package-menu-table '(#\u))
(tbl:set-key 'package-menu-execute 'package-menu-table '(#\x))
(tbl:set-key 'package-menu-refresh 'package-menu-table '(#\g))
(tbl:set-key 'package-menu-describe 'package-menu-table '(#\Return))
(tbl:set-key 'package-menu-quit 'package-menu-table '(#\q))

