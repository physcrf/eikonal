;;; Tier B 的 EIKONAL_CHAT_MODE 解析。
;;;
;;; 口径与产品侧 code/chat/harness/harness-mode.lisp 的 action-space-from-environment 相同：
;;; 空/未设 = :editor-act，四个档名大小写不敏感，别的值报错不回退。plain 臂不加载编辑器，
;;; editor 臂虽然能拿到产品函数，但两个 runner 共用这一份，记录的 mode 字符串才不会分叉。
;;; 改档名时 harness-mode.lisp 与这里一起改。
(cl:in-package #:cl-user)

(defun tier-b-action-space ()
  (let ((value (uiop:getenv "EIKONAL_CHAT_MODE")))
    (cond ((or (null value) (zerop (length value))) :editor-act)
          ((string-equal value "editor-read") :editor-read)
          ((string-equal value "editor-act") :editor-act)
          ((string-equal value "runtime-read") :runtime-read)
          ((string-equal value "runtime-dev") :runtime-dev)
          (t (error "EIKONAL_CHAT_MODE=~s 不是四档之一。" value)))))

(defun tier-b-action-space-name (mode)
  "进 JSONL 与指纹的规范名字（与 harness-mode 的 action-space-name 同口径）。"
  (string-downcase (symbol-name mode)))
