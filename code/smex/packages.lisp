;;; 包 EIKONAL.SMEX：M-x 的增强选择器（core 组件）。
;;;
;;; SM1（2026-12-01）：并入 core 后不再走 eikonal.api / editor.api 的公共包面，
;;; 直接引用下层系统：命令/浮层/状态目录在 editor.base，显示消息在迷你缓冲，
;;; text-run 在 document/rich-text，face 在 theme。选择状态属于每次 M-x 的
;;; frame/session，历史与次数才是共享的。
(cl:defpackage #:eikonal.smex
  (:use #:common-lisp)
  (:import-from #:eikonal.editor.base
                #:command-key-string #:command-line-entries-of-table
                #:command-name #:editor-state-directory
                #:extended-command-overlay-parent #:find-command-by-name
                #:make-render-context #:node-metrics
                #:register-extended-command-provider #:render-node
                #:unregister-extended-command-provider)
  (:import-from #:eikonal.esclados.minibuffer
                #:display-message)
  (:import-from #:eikonal.document
                #:make-text-run)
  (:import-from #:eikonal.theme
                #:theme-face-background-ink
                #:theme-face-ink)

  (:local-nicknames
   (#:clim #:eikonal.clim))

  (:export
   ;; 账本：历史、次数、落盘路径
   #:*smex-save-file*
   #:*smex-history*
   #:*smex-data*
   #:*smex-loaded-p*
   #:*smex-history-limit*
   #:*smex-candidate-limit*
   #:*smex-styles*
   #:smex-load
   #:smex-save
   #:smex-reset
   #:smex-record-invocation

   ;; 候选、匹配与排序
   #:smex-candidate
   #:make-smex-candidate
   #:smex-candidate-name
   #:smex-candidate-command
   #:smex-candidates
   #:smex-rank
   #:smex-match-bonus
   #:smex-history-position
   #:smex-command-name
   #:smex-command-key-string

   ;; 读取循环与 provider
   #:smex-read-command
   #:smex-extended-command-provider
   #:install-smex-provider
   #:uninstall-smex-provider
   #:smex-shutdown

   ;; 每 frame 的会话与浮层
   #:*smex-sessions*
   #:*smex-overlays*
   #:smex-session
   #:make-smex-session
   #:smex-session-frame
   #:smex-session-command-table
   #:smex-session-prompt
   #:smex-session-query
   #:smex-session-candidates
   #:smex-session-selected
   #:smex-session-scroll
   #:smex-session-overlay
   #:smex-session-for-frame
   #:smex-session-reset
   #:smex-session-follow-selection
   #:smex-overlay-pane
   #:smex-overlay-pane-frame
   #:smex-overlay-for-frame
   #:smex-overlay-parent
   #:smex-overlay-show
   #:smex-overlay-hide
   #:smex-overlay-follow-selection
   #:smex-overlay-range
   #:smex-overlay-candidates
   #:smex-overlay-selected
   #:smex-overlay-scroll
   #:smex-overlay-query
   #:smex-overlay-prompt
   #:smex-overlay-command-table))
