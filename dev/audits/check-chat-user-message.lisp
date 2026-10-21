;;; 审计 21：你自己发的那条消息（发送时间 + 「靠右画」的判定）。
;;;
;;; 用户 2026-10-15 要的：我发的消息在面板上靠右显示，并且带上发送时间。这一份验的是
;;; **不开窗就能验的**那一半：
;;;
;;;   1. 时间戳：新消息缺省带「现在」，显式传的值原样保留，显式 NIL 就真的没有时间；
;;;   2. 时间写法：`HH:MM`（本机时区），没有时间戳就不写；
;;;   3. 哪些消息靠右画：只有 `:USER` 的正文 —— 助手正文、用户的非正文（过程/系统类）
;;;      都不该靠右；
;;;   4. 面板宽度量不到时退回 600（不是 NIL），靠右的排版不至于因为量不到宽度就崩。
;;;
;;; 「字真的画在右边、时间真的带上了」要真窗口，在 dev/repl/probe-chat-panel.lisp 里。
;;;
;;;   sbcl --non-interactive --load check-chat-user-message.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

;;; ---------------------------------------------------------------------------
;;; 1. 时间戳：缺省现在 / 显式保留 / 显式 NIL
;;; ---------------------------------------------------------------------------

(let ((before (get-universal-time)))
  (let ((stamp (eikonal.chat:chat-message-timestamp
                (eikonal.chat:make-chat-message :user "你好"))))
    (check "新造的消息带发送时间，缺省就是「现在」"
           (and (integerp stamp) (<= before stamp (+ before 2)))
           (format nil "~s" stamp))))

(check "显式传的时间戳原样保留"
       (let ((stamp (encode-universal-time 0 30 8 1 1 2024)))
         (eql stamp (eikonal.chat:chat-message-timestamp
                     (eikonal.chat:make-chat-message :user "旧事" :timestamp stamp))))
       (format nil "~s"
               (eikonal.chat:chat-message-timestamp
                (eikonal.chat:make-chat-message
                 :user "旧事" :timestamp (encode-universal-time 0 30 8 1 1 2024)))))

(check "显式 NIL 就是没有时间（不会被缺省顶掉）"
       (null (eikonal.chat:chat-message-timestamp
              (eikonal.chat:make-chat-message :user "无时间" :timestamp nil))))

;;; ---------------------------------------------------------------------------
;;; 2. 时间写法：HH:MM
;;; ---------------------------------------------------------------------------

(check "时间写成 HH:MM（本机时区的墙上时间）"
       (string= "09:45"
                (eikonal.editor.base::chat-format-message-time
                 (eikonal.chat:make-chat-message
                  :user "x" :timestamp (encode-universal-time 30 45 9 1 1 2024))))
       (eikonal.editor.base::chat-format-message-time
        (eikonal.chat:make-chat-message
         :user "x" :timestamp (encode-universal-time 30 45 9 1 1 2024))))

(check "个位小时 / 分钟补零（8:05 写成 08:05）"
       (string= "08:05"
                (eikonal.editor.base::chat-format-message-time
                 (eikonal.chat:make-chat-message
                  :user "x" :timestamp (encode-universal-time 0 5 8 1 1 2024)))))

(check "没有时间戳就不写时间（旧会话）"
       (null (eikonal.editor.base::chat-format-message-time
              (eikonal.chat:make-chat-message :user "x" :timestamp nil))))

;;; ---------------------------------------------------------------------------
;;; 3. 哪些消息靠右画
;;; ---------------------------------------------------------------------------

(check "你的正文是靠右画的那条"
       (eikonal.editor.base::chat-user-message-p
        (eikonal.chat:make-chat-message :user "我说的")))

(check "助手的正文不靠右（仍靠左）"
       (not (eikonal.editor.base::chat-user-message-p
             (eikonal.chat:make-chat-message :assistant "它说的"))))

(check "用户的非正文（过程 / 系统类）不靠右"
       (not (eikonal.editor.base::chat-user-message-p
             (eikonal.chat:make-chat-message :user "过程" :kind :reasoning))))

;;; ---------------------------------------------------------------------------
;;; 3b. 谁之前空一行（CHAT-BLANK-LINE-BEFORE-P）：用户 2026-10-16 / 2026-10-17 要的
;;; ---------------------------------------------------------------------------
;;;
;;; 上一回合的回答与这一问之间原来始终连着，蓝框像贴在回答尾巴上；现在只要前面画过东西
;;; 就先空一行（会话第一句之前没东西，不空）。折叠行 → 助手正文那道空行照旧。2026-10-17
;;; 又补第三条：**回合最后那段正文之前也空一行** —— 收尾那句总结不再只管「上一项是折叠
;;; 行」，上一项是中间叙述时同样空，正式回答自成一段。

(let* ((ask (eikonal.chat:make-chat-message :user "我问一句"))
       (answer (eikonal.chat:make-chat-message :assistant "回答"))
       (narration (eikonal.chat:make-chat-message
                   :assistant "先说一句" :kind :text :final-p nil))
       (reasoning (eikonal.chat:make-chat-message :assistant "想" :kind :reasoning))
       (failure (eikonal.chat:make-chat-message
                 :assistant "出错了" :kind :error :error-p t))
       (interrupt (eikonal.chat:make-chat-message
                   :assistant "这一回合被打断了。" :kind :interrupt))
       (blank-p (lambda (previous item)
                  (eikonal.editor.base::chat-blank-line-before-p previous item))))
  (check "上一项是助手回答时，你那条之前空一行"
         (funcall blank-p answer ask))
  (check "会话第一句（前面没东西）不空行"
         (not (funcall blank-p nil ask)))
  (check "上一项也是你那条时照旧空一行（连着问也不粘）"
         (funcall blank-p ask ask))
  (check "折叠行 → 助手正文：照旧空一行（2026-10-16 那条）"
         (funcall blank-p reasoning answer))
  (check "中间叙述 → 正式回答：也空一行（2026-10-17 补的那条）"
         (funcall blank-p narration answer))
  (check "你自己那条 → 正式回答（这一问直接得到回答）：同样空一行"
         (funcall blank-p ask answer))
  (check "正式回答之前若是会话开头（前面没东西）不空行"
         (not (funcall blank-p nil answer)))
  (check "正式回答 → 中间叙述不空：那还是同一段正文"
         (not (funcall blank-p answer narration)))
  (check "中间叙述 → 中间叙述不空（助手连着写下来的两段说明）"
         (not (funcall blank-p narration narration)))
  (check "收尾的出错说明 / 打断说明前面也空一行（它们不折、带标签整段显示）"
         (and (funcall blank-p narration failure)
              (funcall blank-p reasoning failure)
              (funcall blank-p narration interrupt)
              (funcall blank-p ask interrupt)))
  (check "反方向（你那条 / 正文 → 折叠行）不空：折叠行自带那道缝"
         (and (not (funcall blank-p ask reasoning))
              (not (funcall blank-p answer reasoning)))))

;;; ---------------------------------------------------------------------------
;;; 3b. 你那条的正文字重：不是粗体（用户 2026-10-16 要的「字体不用黑体」）
;;; ---------------------------------------------------------------------------
;;;
;;; 面板原来把你自己那条画成粗体，用它跟回答分开；用户看过之后说「字体不用黑体」（指的是
;;; 自己那条的字重，别的都不动）。现在与别的消息同一档常规字重，身份只靠靠右 + 浅蓝框 +
;;; 下面的时间。这里钉住「不是 :BOLD」；框与靠右的排版在真窗口探针里。

(check "你那条的正文是常规字重（不是粗体）"
       (let ((style (eikonal.editor.base::chat-message-text-style
                     (eikonal.chat:make-chat-message :user "我说的"))))
         (eq (eikonal.clim:text-style-face style) :roman))
       (format nil "~s"
               (eikonal.editor.base::chat-message-text-style
                (eikonal.chat:make-chat-message :user "我说的"))))

(check "助手正文没被牵连（仍是窗格默认那一档）"
       (eq (eikonal.editor.base::chat-message-text-style
            (eikonal.chat:make-chat-message :assistant "它说的"))
           eikonal.editor.base::*info-pane-text-style*))

;;; ---------------------------------------------------------------------------
;;; 4. 宽度量不到时的兜底
;;; ---------------------------------------------------------------------------

(check "面板宽度量不到（不是扩展输出流）时退回 600，不是 NIL"
       (eql 600 (eikonal.editor.base::chat-page-width (make-string-output-stream))))

(check "用户气泡的尺寸照 dsh：内边距 14/5、最大宽度 82%"
       (and (= 14 eikonal.editor.base::+chat-user-message-border-padding-x+)
            (= 5 eikonal.editor.base::+chat-user-message-border-padding-y+)
            (= 0.82 eikonal.editor.base::+chat-user-message-max-width-fraction+))
       (format nil "~s / ~s / ~s"
               eikonal.editor.base::+chat-user-message-border-padding-x+
               eikonal.editor.base::+chat-user-message-border-padding-y+
               eikonal.editor.base::+chat-user-message-max-width-fraction+))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
