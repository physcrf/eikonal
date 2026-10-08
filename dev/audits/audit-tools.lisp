;;; audits 共用的小工具：把命令表的按键绑定 dump 出来。
;;;
;;; 这段以前在 CHECK-KEYBINDINGS、CHECK-ORPHANS、CHECK-ORPHANS2 里各抄了一份，
;;; 而且已经抄漂了：一份会打命令名、另两份只打 item；截断宽度 60/70 不一。
;;; 这里取各份里最全的写法合一处。
;;;
;;; 用法（audits 里的脚本先 load ../bootstrap.lisp，再 load 本文件）：
;;;   (load (merge-pathnames "audit-tools.lisp" *load-truename*))
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(defun keystroke-string (keystroke)
  "把 CLIM 的按键说明（(:control #\\a) 这种）写成 \"C-A\" 这样的字符串。"
  (format nil "~{~a~}~a"
          (mapcar (lambda (m) (case m
                                (:control "C-") (:meta "M-") (:shift "S-")
                                (:super "s-") (:hyper "h-") (t (string-downcase m))))
                  (rest keystroke))
          (let ((key (first keystroke)))
            (typecase key
              (character (if (member key '(#\Return #\Newline #\Tab #\Backspace
                                           #\Space #\Escape #\Rubout))
                             (string-capitalize
                              (substitute #\- #\Space (string-downcase (char-name key))))
                             (string key)))
              (t (string-downcase key))))))

(defun dump-table (name)
  "把命令表 NAME 的按键绑定按按键排序打印出来（@@@ 前缀，便于抓日志）。"
  (format t "~&@@@ ===== ~a =====" name)
  (let ((rows '()))
    (handler-case
        (eikonal.clim:map-over-command-table-keystrokes
         (lambda (menu-name keystroke item)
           (declare (ignore menu-name))
           (push (cons (keystroke-string keystroke)
                       ;; 按菜单项的类型取值。**不要**用
                       ;; CLIMI::COMMAND-MENU-ITEM-COMMAND-NAME —— 这棵树里没有这个函数
                       ;; （原来那行是 IGNORE-ERRORS 包着的，于是每次都静默掉到
                       ;; PRINC-TO-STRING，打出来是 `#<...>` 而不是命令名）。
                       (case (eikonal.clim:command-menu-item-type item)
                         (:menu (format nil "子命令表 ~a"
                                        (eikonal.clim:command-menu-item-value item)))
                         (:command (prin1-to-string
                                    (eikonal.clim:command-menu-item-value item)))
                         (t (princ-to-string item))))
                 rows))
         (eikonal.clim:find-command-table name))
      (error (c) (format t "~&@@@   出错: ~a" c)))
    (dolist (row (sort rows #'string< :key #'car))
      (format t "~&@@@   ~24a ~a~%" (car row)
              (subseq (cdr row) 0 (min 70 (length (cdr row))))))))
