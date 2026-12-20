;;; 手动压缩当前会话的模型上下文（M-x chat-compact 的后端实现）。
;;;
;;; 与自动压缩共用 compaction-basic 的 `compactNow'：即使没到压力阈值，也把一段
;;; 有用历史换成一条摘要。它是一次模型请求（生成摘要），所以调用方在后台线程里
;;; 跑；这里只负责把 agent 的 compaction 服务找出来并翻译结果。
(cl:in-package #:eikonal.chat.harness)

(defun %manual-compaction-error-text (condition)
  "把 manual-compaction-error 翻成给人看的一句结果。"
  ; swallow-ok: 手动压缩错误文案提取回落；原条件仍在
  (let ((message (or (ignore-errors
                       (eikonal.harness.native.compaction:manual-compaction-error-message
                        condition))
                     (princ-to-string condition))))
    ; swallow-ok: 手动压缩错误文案提取回落；原条件仍在
    (case (ignore-errors
            (eikonal.harness.native.compaction:manual-compaction-error-code condition))
      (:busy "上一回合还在跑，或上一次压缩还没结束。")
      (:cancelled (format nil "压缩被取消：~a" message))
      (:changed "压缩期间上下文变化了，请重试。")
      (:summary (format nil "摘要生成失败：~a" message))
      (:commit (format nil "摘要提交失败：~a" message))
      (:persistence (format nil "压缩结果保存失败：~a" message))
      (t (format nil "压缩失败：~a" message)))))

(defmethod chat:chat-backend-compact ((backend harness.chat.backend) session)
  "手动压缩 SESSION 的模型上下文；返回 (values TEXT ERROR-P)。"
  (multiple-value-bind (agent reason) (%command-agent backend session)
    (cond
      ((null agent)
       (values (case reason
                 (:running "上一回合还在跑，等它结束再压缩。")
                 (t "没有可压缩的会话。"))
               t))
      (t
       (let ((service
               (or (%root-service
                    agent
                    eikonal.harness.native.compaction:+compaction-service-name+)
                   (%preset-reflect-service
                    agent
                    eikonal.harness.native.compaction:+compaction-service-name+))))
         (if (null service)
             (values "这个部署没有挂上下文压缩服务。" t)
             (handler-case
                 (let ((result
                         (eikonal.harness.native.compaction:compaction-engine-compact-now
                          service agent
                          (eikonal.harness.util.timeout:make-abort-signal))))
                   (if (null result)
                       (values "当前没有可压缩的历史（上下文已经足够短）。" nil)
                       (values
                        (format nil "已压缩上下文：合并 ~d 条记录，释放约 ~:d tokens。"
                                (length
                                 (eikonal.harness.native.compaction:compaction-result-shadowed-seqs
                                  result))
                                (or (eikonal.harness.native.compaction:compaction-result-shadowed-token-count
                                     result)
                                    0))
                        nil)))
               (eikonal.harness.native.compaction:manual-compaction-error (condition)
                 (values (%manual-compaction-error-text condition) t))
               (error (condition)
                 (values (format nil "压缩失败：~a" condition) t)))))))))
