;;;; harness-capability.lisp --- 按「越不越界」决定要不要问，而不是按工具类别。
;;;;
;;;; 现状：approval 只看工具的 :safety —— `:write' / `:execute' / `:network' /
;;;; `:unknown' 在 `:ask' 策略下一律弹问题。对 eikonal 这种把效果关进沙箱的部署，
;;;; 这是噪音：bash 跑在 bwrap 的 `workspace-write' 里（宿主只读、只有工作区 +
;;;; 一次性 /tmp 可写，并且 `--unshare-net'），bwrap 起不来时 harness **失败即拒绝**、
;;;; 绝不无沙箱地跑（native/sandbox/src/sandbox-policy-local-index.lisp 的说明）。
;;;; 也就是说：沙箱内的 execute 已经越不出边界，问也挡不住什么，只是打断人。
;;;;
;;;; 所以这里按**能力**判：一个调用只有在它可能越出当前权限边界时才需要问。
;;;;
;;;;   * 沙箱内的 execute（BASH）：不问 —— 边界就是沙箱本身；
;;;;   * fs 沙箱罩住的写（WRITE / EDIT）：不问 —— 工作区外的写在沙箱里被拒，
;;;;     真要越界得走 `sandbox_permissions' 那条单独的升级审批；
;;;;   * `danger-full-access' / 非 workspace-write：沙箱不在，照旧问；
;;;;   * 网络与未知工具：不在沙箱里（web/MCP 走编辑器进程），照旧问；
;;;;   * live 写（lisp-*）：仍由 LIVE-GRANT / 运行时写闸那条路管，这里不重复判。
;;;;
;;;; 落地成一条 `tools/pre-execute' listener：返回
;;;; `(:kind :allow :source :capability)' 的调用不会再落到 harness 的 safety 表
;;;; （那条表只重读 `:source :default' 的答案，见 native/tools/src/execution-pipeline.lisp）。
;;;; 它排在 `%EDITOR-COMMAND-GATE' 之后：破坏性编辑器命令、guarded 模式、动作空间
;;;; 拒绝都在前面先说话，到这里还没被拦下的才会被「能力」放行。

(in-package #:eikonal.chat.harness)

(defparameter *capability-approval-p* t
  "T 时按能力放行沙箱内的 execute 工具（见 +SANDBOX-CONFINED-TOOLS+）。

NIL 退回旧行为：bash 每次弹审批。用户 2026-12-10：「审批太频繁，bash 应该免审批」，
并要求按能力而不是按工具名做，所以默认开。")

(defparameter +sandbox-confined-tools+ '("bash")
  "哪些工具的效果**确实**被 OS 沙箱罩住。

加名字等于断言：它在这台部署里走 harness 的 sandbox，沙箱不可用时调用失败而不是
无沙箱执行。bash 的一次性与常驻两种工具同名（都是 \"bash\"）。网络工具、MCP、
`run-code` 都不在这里：前者走编辑器进程，后者的沙箱档由运行时决定。")

(defparameter +sandbox-confined-write-tools+ '("write" "edit")
  "哪些写工具的效果被 **fs 沙箱**罩住（工作区外的写由沙箱拒绝，要越界得走
`sandbox_permissions' 那条单独的升级审批，见 native/tool-bundle/src/tool-fs-write.lisp）。

`EDITOR-EDIT' 不在这里：它走编辑器自己的文档面（revision / READ-ONLY），由
`%EDITOR-COMMAND-GATE' 那条路放行。`DANGER-FULL-ACCESS' 下 fs 沙箱不再限制路径，
所以这两条只在 `WORKSPACE-WRITE' / `READ-ONLY' 下才算「越不出边界」。")

(defun capability-allow-p (tool mode)
  "TOOL 在权限模式 MODE 下是不是「越不出边界、不需要问」。

纯函数（工具名 + 模式），探针/审计可以直接验。MODE 是
`status-permission-mode' 解出来的关键字（`:WORKSPACE-WRITE' / `:READ-ONLY' /
`:DANGER-FULL-ACCESS'）。"
  (and *capability-approval-p*
       (stringp tool)
       (member mode '(:workspace-write :read-only) :test #'eq)
       (or (member tool +sandbox-confined-tools+ :test #'string=)
           (member tool +sandbox-confined-write-tools+ :test #'string=))
       t))

(defun %capability-permission-mode (agent)
  "AGENT 这条会话此刻真正生效的权限模式；拿不到就给 NIL（→ 照旧问）。"
  (and agent
       ; swallow-ok: 权限模式探测失败回落 NIL，gate 会走普通询问
       (ignore-errors (status-permission-mode nil nil agent))))

(defun %capability-gate (exec next)
  "tools/pre-execute listener：边界内的 execute 直接放行，其余交给下一个 listener。"
  ; swallow-ok: 权限/执行名探测失败时回落普通审批/询问路径，不自动放行
  (let ((tool (ignore-errors
                (eikonal.harness.api.values:execution-name exec)))
        ; swallow-ok: 权限/执行名探测失败时回落普通审批/询问路径，不自动放行
        (agent (ignore-errors
                 (eikonal.harness.api.values:execution-agent exec))))
    (if (capability-allow-p tool (%capability-permission-mode agent))
        (list :kind :allow :source :capability)
        (funcall next))))
