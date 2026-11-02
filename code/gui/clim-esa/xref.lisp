;;; xref：M-. 跳到符号定义。
;;;
;;; 数据层复用 HELP-SYMBOL-SOURCE-INFO（SB-INTROSPECT 的文件/偏移 → 行号；命令走
;;; COMMAND-SOURCE 注册表），跳转复用 HELP-OPEN-SOURCE（打开文件 + 把光标放到行）。
;;; 与 C-h f 的「定义于」是同一份来源，不另建一套索引。
;;;
;;; v1 只做定义；引用（M-?）还没做：它要扫工作区源码，先得定「扫哪些根、多深」，
;;; 见 documentation/platform-roadmap.md 的 P3。
(cl:in-package #:eikonal.editor.base)

(defun xref-definition (symbol)
  "SYMBOL 的定义位置，返回 (VALUES 路径 字符偏移 行号)；没有给 NIL。"
  (when (symbolp symbol)
    (multiple-value-bind (path offset line)
        (help-symbol-source-info symbol :kind :any)
      (when path
        (values path offset line)))))

(defun xref-goto-definition (symbol)
  "打开 SYMBOL 的定义处；返回缓冲区。找不到来源时只提示，不打开任何东西。"
  (multiple-value-bind (path offset line) (xref-definition symbol)
    (declare (ignore offset))
    (cond
      (path
       (let ((buffer (help-open-source path line)))
         (unless buffer
           (mini:display-message "打不开定义文件：~a" (file-namestring path)))
         buffer))
      (t
       (eikonal.clim:beep)
       (mini:display-message "没有记录 ~a 的定义来源" symbol)
       nil))))

(define-user-command (xref-find-definition :name "Find definition"
                     :command-table global-table) ()
  "M-.: 跳到光标下符号的定义；光标下没有符号时在迷你缓冲里读一个。"
  (with-help-errors (:label "找定义失败")
    (let* ((default (help-symbol-at-point))
           (name (or default
                     (help-read-name "Find definition: "
                                     (help-function-name-candidates)))))
      (when name
        (let ((symbol (help-find-symbol name :kind :any)))
          (unless symbol
            (help-out-missing-note name "符号"))
          (when symbol
            (xref-goto-definition symbol)))))))

(define-user-command (xref-find-references :name "Find references"
                     :command-table global-table) ()
  "M-?: 列出光标下符号在已加载系统源码里的引用；结果页可点跳转。"
  (with-help-errors (:label "找引用失败")
    (let* ((default (help-symbol-at-point))
           (name (or default
                     (help-read-name "Find references: "
                                     (help-function-name-candidates)))))
      (when name
        (let ((symbol (help-find-symbol name :kind :any)))
          (unless symbol
            (help-out-missing-note name "符号"))
          (when symbol
            (help-show-topic (list :xref symbol))))))))

(define-user-command (xref-pop :name "Pop xref" :command-table global-table) ()
  "M-,: 回到上一次跳转（M-. / 引用页 RET / 帮助里的 s）之前的位置。"
  (with-help-errors (:label "回跳失败")
    (multiple-value-bind (buffer line column) (help-xref-pop-position)
      (if (and buffer line column)
          (progn
            (show-buffer buffer)
            (edit:move-cursor-to-line (edit:point buffer) line column)
            (mini:display-message "回到上次跳转的位置"))
          (progn
            (eikonal.clim:beep)
            (mini:display-message "没有可回跳的位置"))))))

(tbl:set-key 'xref-find-definition 'global-table '((#\. :meta)))
(tbl:set-key 'xref-find-references 'global-table '((#\? :meta)))
(tbl:set-key 'xref-pop 'global-table '((#\, :meta)))
