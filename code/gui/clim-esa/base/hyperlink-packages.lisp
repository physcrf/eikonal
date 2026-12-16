;;; 包 EIKONAL.HYPERLINK：URI 超链接作为 document 对象（HX1）。
;;;
;;; HX1 把旧的 eikonal.link 收进 core：数据/协议、CLIM 渲染与命令都在
;;; EIKONAL.EDITOR.BASE 的构建里默认加载，不再是独立运行时包/安装清单。
;;; 包只依赖 document 协议与 editor.base 的 UI 胶水，不反向依赖 eikonal.editor。
(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.hyperlink
  (:use #:common-lisp)
  ;; 命令/渲染里的错误提示（2026-12-08 审计补齐；原来写出来是 HYPERLINK 包里的
  ;; 同名未定义符号）。
  (:import-from #:eikonal.clim.esa.minibuffer
                #:display-message)
  (:local-nicknames
   (#:eb #:eikonal.editor.base)
   (#:doc #:eikonal.document)
   (#:base #:eikonal.base)
   (#:clim #:eikonal.clim)
   (#:mini #:eikonal.clim.esa.minibuffer)
   (#:tbl #:eikonal.clim.esa.command-table-manipulation)
   (#:theme #:eikonal.theme))

  (:export
   ;; 数据：纯 data + 序列化，不含视图状态。
   #:hyperlink-object
   #:make-hyperlink
   #:hyperlink
   #:link
   #:hyperlink-object-p
   #:hyperlink-label
   #:hyperlink-url
   #:hyperlink-title
   #:make-hyperlink-node
   #:edit-hyperlink
   ;; 查询与命令边界。
   #:hyperlink-target
   #:hyperlink-at-position
   #:hyperlink-at-point
   #:hyperlinks-in-document
   ;; HX1.4 follow：hyperlink 与 cross-reference 共用的可打开目标协议。
   #:followable-p
   #:follow-target-of
   #:follow-target-at-position
   #:follow-targets-in-document
   #:note-followed
   ;; 每窗状态：命中/选中/编辑草稿/本窗历史；不进 hyperlink 对象，不挂全局变量。
   #:hyperlink-view-state
   #:hyperlink-state
   #:hyperlink-view-state-hit
   #:hyperlink-view-state-selected
   #:hyperlink-view-state-edit
   #:hyperlink-view-state-history
   #:hyperlink-view-state-forward
   #:hyperlink-history-back
   #:hyperlink-history-forward
   #:clear-hyperlink-state
   ;; 命令。
   #:hyperlink-back
   #:hyperlink-forward
   #:hyperlink-goto-next
   #:hyperlink-goto-previous))
