;;; EIKONAL.FOCUS --- FM1 焦点模型协议包（FM1.1）。
;;; 设计理由见 documentation/focus-model.md；文中的 FM/UC/DE/EL 等前缀是历史任务标识，不用于定位设计理由。
;;;
;;; 这是协议的**唯一出口**：类型、条件、generic、事务入口与可观测访问器都在这里。
;;; 具体 navigable/cursor/view 适配（文本文档、picker、窗口表）在后续切片里分别
;;; 实现，不往这里堆。eikonal.base 不再新增焦点协议。
;;;
;;; 加载顺序（ASD 写死）：packages -> protocol -> types -> transaction -> projection。
(cl:defpackage #:eikonal.focus
  (:use #:common-lisp)
  ;; CL 有同名的 SPACE 类型；焦点模型的 :device/:pane/:content/:layout 是
  ;; 另一个概念，必须 shadow 成自己的符号，不能往 COMMON-LISP 上挂 deftype。
  (:shadow #:space)
  (:export
   ;; ------------------------------------------------------------------
   ;; 类型词汇（deftype）
   ;; ------------------------------------------------------------------
   #:revision
   #:generation
   #:space
   #:role
   #:unit
   #:reason
   #:focus-mode
   #:focus-boundary
   #:focus-direction

   ;; ------------------------------------------------------------------
   ;; 值类型（immutable struct）
   ;; ------------------------------------------------------------------
   #:location
   #:make-location
   #:location-p
   #:location-navigable
   #:location-position
   #:location-revision
   #:location=

   #:rect
   #:make-rect
   #:rect-p
   #:rect-x
   #:rect-y
   #:rect-width
   #:rect-height
   #:rect=
   #:rect-contains-p

   #:geometry-rect
   #:make-geometry-rect
   #:geometry-rect-p
   #:geometry-rect-rect
   #:geometry-rect-space
   #:geometry-rect-clip
   #:geometry-rect-role
   #:geometry=

   #:damage-rect
   #:make-damage-rect
   #:damage-rect-p
   #:damage-rect-geometry
   #:damage-rect-revision
   #:damage=

   #:focus-plan
   #:focus-plan-from-path
   #:focus-plan-to-path
   #:focus-plan-projection-status
   #:make-focus-plan
   #:focus-plan-p
   #:focus-plan-from
   #:focus-plan-to
   #:focus-plan-reason
   #:focus-plan-generation
   #:focus-plan-stack-operation
   #:focus-plan-cursor-change
   #:focus-plan-damage
   #:focus-plan-effects
   #:focus-plan-scroll
   #:focus-plan-ime
   #:focus-plan-overlays

   #:marker
   #:make-marker
   #:marker-p
   #:marker-location

   #:cursor-delta
   #:make-cursor-delta
   #:cursor-delta-p
   #:cursor-delta-old
   #:cursor-delta-new
   #:cursor-delta-damage
   #:make-cursor-delta-between

   #:binding-snapshot
   #:make-binding-snapshot
   #:binding-snapshot-p
   #:binding-snapshot-kind
   #:binding-snapshot-cursor-id
   #:binding-snapshot-location
   #:binding-snapshot-pane
   #:binding-snapshot-event-target
   #:binding-snapshot-command-table
   #:binding-snapshot-generation
   #:binding-snapshot-anchor
   #:binding-snapshot-selection-active-p
   #:binding-snapshot-goal
   #:binding-snapshot-marks

   ;; ------------------------------------------------------------------
   ;; 有身份的类
   ;; ------------------------------------------------------------------
   #:cursor
   #:cursor-p
   #:cursor-id
   #:cursor-location
   #:cursor-anchor
   #:cursor-selection-active-p
   #:selection-active-p
   #:cursor-marks
   #:copy-cursor
   #:cursor-active-p

   #:text-cursor
   #:cursor-goal
   #:text-cursor-goal
   #:list-cursor
   #:form-cursor

   #:binding
   #:binding-p
   #:binding-kind
   #:binding-cursor
   #:binding-pane
   #:binding-event-target
   #:binding-command-table
   #:binding-generation
   #:binding-anchor
   #:binding-selection-active-p
   #:binding-goal
   #:binding-marks

   #:view
   #:view-p

   #:focus-transition
   #:focus-transition-p
   #:transition-status
   #:transition-plan
   #:transition-journal
   #:transition-generation

   ;; 标准 operation 值（值语义；FM1.1 的默认 cursor 方法用它）
   #:move-operation
   #:make-move-operation
   #:move-operation-p
   #:move-operation-unit
   #:move-operation-direction
   #:move-operation-count

   #:select-operation
   #:make-select-operation
   #:select-operation-p
   #:select-operation-kind
   #:select-operation-position
   #:select-operation-marks

   ;; FM2 §3.5：子环境移动计划（不可变值）
   #:focus-move
   #:make-focus-move
   #:focus-move-p
   #:focus-move-location
   #:focus-move-boundary
   #:focus-move-direction
   #:focus-move-child
   #:focus-move-child-position

   ;; ------------------------------------------------------------------
   ;; L0 / L1 / L3 协议
   ;; ------------------------------------------------------------------
   #:navigable-next
   #:navigable-prev
   #:navigable-item-at
   #:navigable-enter
   #:navigable-capabilities
   #:navigable-at
   #:navigable-document
   #:navigable-identity
   #:navigable-key
   #:navigable=
   #:navigable-focus-summary
   #:register-navigable-scope-provider
   #:navigable-revision
   #:position=
   #:navigable-focus-mode
   #:navigable-default-position
   #:navigable-focus-move
   #:navigable-hit-test
   #:navigable-exit
   #:navigable-focus-state
   #:navigable-restore-focus-state
   #:navigable-clamp-position
   #:navigable-describe-focus

   #:cursor-move
   #:cursor-moved
   #:cursor-select
   #:cursor-selected
   #:cursor-activate
   #:cursor-cancel
   #:cursor-jump
   #:cursor-transaction-active-p
   #:cursor-begin-transaction
   #:cursor-preview
   #:cursor-commit
   #:cursor-rollback

   #:view-location-geometry
   #:view-cursor-geometry
   #:view-cursor-at-point
   #:view-rect->cursor
   #:view-ensure-visible
   #:view-scroll
   #:view-preferred-cell
   #:damage-between

   ;; damage 代数
   #:damage-union
   #:damage-empty-p
   #:damage-contains-p
   #:damage-cover

   ;; ------------------------------------------------------------------
   ;; frame / binding 状态与事务入口
   ;; ------------------------------------------------------------------
   #:focus-frame
   #:focus-frame-p
   #:make-focus-frame
   #:current-binding
   #:frame-binding-stack
   #:frame-focus-state
   #:frame-visibility
   #:frame-focus-generation
   #:frame-last-transition
   #:frame-transition-in-flight
   #:frame-transition-queue
   #:frame-accepts-key-p
   #:handle-frame-focus
   #:register-cursor
   #:find-cursor
   #:unregister-cursor

   #:with-focus-transition
   #:activate-binding
   #:apply-focus-plan
   #:commit-focus-transition
   #:abort-focus-transition

   #:generation-current-p
   #:ensure-current-generation

   ;; ------------------------------------------------------------------
   ;; 条件（focus-error 层级）
   ;; ------------------------------------------------------------------
   #:focus-error
   #:focus-error-message
   #:stale-generation
   #:stale-generation-expected
   #:stale-generation-actual
   #:cursor-detached
   #:cursor-detached-cursor
   #:navigable-boundary
   #:navigable-boundary-navigable
   #:navigable-boundary-position
   #:navigable-boundary-unit
   #:navigable-boundary-direction
   #:projection-error
   #:projection-error-view
   #:projection-error-cursor
   #:invalid-focus-state
   #:invalid-focus-state-operation
   #:invalid-focus-state-transition
   #:unknown-focus-context
   #:unknown-focus-context-id

   ;; ------------------------------------------------------------------
   ;; 类型检查小工具（deftype + check-type；探针/适配器用）
   ;; ------------------------------------------------------------------
   #:check-revision
   #:check-generation
   #:check-space
   #:check-role
   #:check-unit
   #:check-reason

   ;; ------------------------------------------------------------------
   ;; FM1.2：list navigable / list cursor / picker 投影 / async session
   ;; ------------------------------------------------------------------
   #:list-row
   #:make-list-row
   #:list-row-p
   #:list-row-label
   #:list-row-kind
   #:list-row-id
   #:list-row-source-index
   #:list-row-disabled-p

   #:list-navigable
   #:list-navigable-p
   #:make-list-navigable
   #:list-navigable-rows
   #:list-navigable-revision
   #:list-navigable-wrap-p
   #:list-row-at
   #:list-cursor-activate-at

   #:picker-model
   #:picker-model-p
   #:make-picker-model
   #:picker-model-source
   #:picker-model-navigable
   #:picker-model-cursor
   #:picker-model-query
   #:picker-model-row-height
   #:picker-model-viewport-height
   #:picker-model-width
   #:picker-model-scroll
   #:picker-model-async
   #:picker-model-provider-error
   #:picker-refilter
   #:picker-set-query
   #:picker-set-source
   #:picker-type-ahead
   #:picker-type-ahead-backspace
   #:picker-type-ahead-reset
   #:picker-rows
   #:picker-row-count
   #:picker-row-at
   #:picker-row-at-cursor
   #:picker-empty-p
   #:picker-index-row-height
   #:picker-prefix-heights
   #:picker-row-offset
   #:picker-total-height
   #:picker-row-rect
   #:picker-row-at-y
   #:picker-visible-row-indices
   #:picker-scroll-by
   #:picker-ensure-visible
   #:picker-ensure-cursor-visible
   #:picker-placement

   #:char-display-width
   #:string-display-width
   #:truncate-row-label

   #:async-session
   #:async-session-p
   #:async-session-state
   #:async-session-generation
   #:async-session-deadline
   #:async-session-result
   #:async-session-error
   #:async-session-begin
   #:async-session-pending-p
   #:async-session-timeout-p
   #:async-session-cancel
   #:async-session-timeout
   #:async-session-settle
   #:async-session-accept-result

   ;; ------------------------------------------------------------------
   ;; FM2：全局焦点管理器（context registry + modal stack + history）
   ;; ------------------------------------------------------------------
   ;; FM4 F4.1: immutable state/path values
   #:focus-state
   #:make-focus-state
   #:focus-state=
   #:focus-state-cursor-id
   #:focus-state-location
   #:focus-state-anchor
   #:focus-state-selection-active-p
   #:focus-state-goal
   #:focus-state-marks
   #:focus-state-capabilities
   #:focus-state-command-table
   #:focus-state-event-target
   #:focus-state-ime-policy
   #:focus-state-revision
   #:focus-state-projection-state
   #:focus-path
   #:make-focus-path
   #:make-focus-path-plan
   #:focus-plan-from-path-active
   #:focus-plan-to-path-active
   #:apply-focus-path-plan
   #:focus-manager-repair-projection
   #:focus-manager-pending-repair
   #:focus-manager-last-plan
   #:focus-queue-request
   #:make-focus-queue-request
   #:focus-queue-request-context-id
   #:focus-queue-request-scope-key
   #:focus-queue-request-cursor-id
   #:focus-queue-request-reason
   #:focus-queue-request-generation
   #:focus-queue-request-valid-until
   #:focus-queue-request-thunk
   #:focus-queue-request-projection-status
   #:focus-queue-request-expired-p
   #:focus-manager-enqueue-request
   #:focus-path=
   #:focus-path-context-ids
   #:focus-path-active-id
   #:focus-path-generation
   #:focus-path-states
   #:focus-manager-path
   #:focus-context-state
   #:focus-context=
   #:focus-context-key
   #:focus-context-modal-anchor
   #:focus-context-base-path
   #:focus-context-lifetime
   #:focus-context-generation
   #:focus-context-goal
   #:focus-context-capabilities
   #:focus-context-ime-policy
   #:focus-context-pointer-policy
   #:binding-context-id
   #:focus-find-context-by-key
   #:focus-prune-ephemeral
   #:focus-scope-key
   #:focus-enter-scope
   #:focus-exit-scope
   #:focus-suspend-scope
   #:focus-resume-scope
   #:focus-reconcile-scope
   #:focus-scope-context-p
   #:focus-modal-context-p
   #:focus-push-modal
   #:focus-pop-modal
   #:focus-reanchor
   #:focus-path-contexts
   #:focus-path-nearest
   #:focus-path-command-table
   #:focus-path-event-target
   #:focus-path-pane
   #:focus-path-ime-policy
   #:focus-path-pointer-policy
   #:focus-path-owner
   #:focus-path-capabilities
   #:focus-path-policies
   #:focus-path-leaf-binding
   #:focus-manager-binding
   #:binding-snapshot-context-id

   #:focus-context
   #:make-focus-context
   #:focus-context-p
   #:copy-focus-context
   #:focus-context-id
   #:focus-context-kind
   #:focus-context-parent-id
   #:focus-context-children
   #:focus-context-cursor-id
   #:focus-context-location
   #:focus-context-selection
   #:focus-context-selection-active-p
   #:focus-context-focus-state
   #:focus-context-event-target
   #:focus-context-command-table
   #:focus-context-binding-kind
   #:focus-context-owner

   #:focus-manager
   #:focus-manager-p
   #:make-focus-manager
   #:focus-manager-active-id
   #:focus-manager-active-path
   #:focus-manager-modal-stack
   #:focus-manager-root-ids
   #:focus-manager-context
   #:focus-manager-context-count
   #:focus-manager-contexts
   #:focus-manager-history
   #:focus-manager-history-index
   #:focus-manager-history-limit
   #:focus-manager-generation
   #:focus-manager-transition-in-flight
   #:focus-manager-last-transition
   #:focus-manager-cursor-resolver

   #:focus-register-context
   #:focus-unregister-context
   #:focus-active-context
   #:focus-context-path
   #:focus-activate
   #:focus-enter
   #:focus-leave
   #:focus-back
   #:focus-forward
   #:focus-switch-frame
   #:focus-switch-pane
   #:focus-jump
   #:focus-sync-tree
   #:focus-restore-context
   #:focus-snapshot-active
   #:focus-focusable-p
   #:focus-manager-from-frame
   #:focus-manager-audit-frame
   #:call-with-focus-manager-transition
   #:with-focus-manager-transition
   #:focus-manager-generation-current-p
   #:focus-manager-ensure-generation

   ;; restart 名（普通符号；调用方 handler-bind 里 invoke-restart 要用同一个符号）
   #:abort-transition
   #:retry-projection
   #:use-empty-damage
   #:cancel-async-session
   #:continue-with-old-binding
   #:queue-transition))
