;;; 审计 22：折叠行上那句**总结语句**的调度层（code/chat/summary.lisp）—— 无窗、不连模型。
;;;
;;; 真正的句子由登记进来的提供方现生成（默认没有；本仓库原来那个本地模型提供方已按用户
;;; 要求删掉）。这一份把**语言中立**的那一半钉死：提供方
;;; 登记、本机预览、按消息缓存、待办去重、失败节流、生成好之后的回调、以及「绝不在调用方
;;; 线程里生成」。用假提供方，不碰网络。
;;;
;;;   sbcl --non-interactive --load check-chat-summary.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun message (kind text &key (role :assistant) (tool-name nil))
  (eikonal.chat:make-chat-message role text :kind kind :tool-name tool-name))

(defun poll-until (predicate &key (seconds 5))
  "轮询等 PREDICATE 为真，最多等 SECONDS 秒；超时返回 NIL。"
  (let ((deadline (+ (get-internal-real-time)
                     (* seconds internal-time-units-per-second))))
    (loop
      (let ((value (ignore-errors (funcall predicate))))
        (when value (return value)))
      (when (> (get-internal-real-time) deadline) (return nil))
      (sleep 0.01))))

(defun await-summary (message)
  "等这条消息的总结落进缓存，返回那句（超时返回 NIL）。"
  (poll-until (lambda () (eikonal.chat:chat-summary-cached message))))

;;; 每条用例开始前把上一次的账清干净（后台线程留着重用）。
(defun reset-summaries ()
  (eikonal.chat:chat-register-summary-provider nil)
  (eikonal.chat:chat-register-summary-updated-hook nil)
  (eikonal.chat:chat-summary-clear))

;;; ---------------------------------------------------------------------------
;;; 1. 本机预览：正文第一句，压缩空白、超长截断
;;; ---------------------------------------------------------------------------

(check "预览：只有一个字也原样给出"
       (string= "想" (eikonal.chat:chat-summary-preview (message :reasoning "想"))))

(check "预览：取第一个非空行（开头的空行与空白都跳过）"
       (string= "第一句"
                (eikonal.chat:chat-summary-preview
                 (message :reasoning (format nil "~%~%   第一句~%第二句")))))

(check "预览：只取第一句，句末标点算进这一句（后面的丢掉）"
       (string= "第一句。"
                (eikonal.chat:chat-summary-preview
                 (message :reasoning "第一句。第二句。第三句。"))))

(check "预览：换行也断句（第一句不跨行）"
       (string= "第一句"
                (eikonal.chat:chat-summary-preview
                 (message :reasoning (format nil "第一句~%第二句。")))))

(check "预览：中文的问号叹号也是句末"
       (and (string= "真的吗？" (eikonal.chat:chat-summary-preview
                                (message :reasoning "真的吗？后面还有")))
            (string= "太好了！" (eikonal.chat:chat-summary-preview
                                (message :reasoning "太好了！然后呢")))))

(check "预览：store.lisp 里的句点不算句末（后面不是空白）"
       (string= "读 store.lisp, 看看写入"
                (eikonal.chat:chat-summary-preview
                 (message :reasoning "   读   store.lisp,   看看写入  "))))

(check "预览：英文句点后面跟空白才算句末"
       (string= "Read store.lisp."
                (eikonal.chat:chat-summary-preview
                 (message :reasoning "Read store.lisp. Then continue."))))

(check "预览：超过上限截断并补省略号"
       (let* ((limit eikonal.chat:+chat-summary-preview-limit+)
              (long (make-string (* 3 limit) :initial-element #\x))
              (preview (eikonal.chat:chat-summary-preview (message :reasoning long))))
         (and (= limit (length preview))
              (char= #\… (char preview (1- limit))))))

(check "预览：空正文是空串、NIL 消息也是空串"
       (and (string= "" (eikonal.chat:chat-summary-preview (message :reasoning "")))
            (string= "" (eikonal.chat:chat-summary-preview (message :reasoning
                                                                    (format nil "  ~%  "))))
            (string= "" (eikonal.chat:chat-summary-preview nil))))

;;; ---------------------------------------------------------------------------
;;; 2. 没登记提供方：什么都不做（无窗审计、没装本地模型的机器照常跑）
;;; ---------------------------------------------------------------------------

(reset-summaries)
(let ((m (message :reasoning "没有提供方时")))
  (check "没提供方：CHAT-MESSAGE-SUMMARY 给 NIL、不缓存"
         (and (null (eikonal.chat:chat-message-summary m))
              (null (eikonal.chat:chat-summary-cached m))))
  (sleep 0.1)
  (check "没提供方：也不会悄悄起那条后台线程"
         (null eikonal.chat::*chat-summary-worker*)))

;;; ---------------------------------------------------------------------------
;;; 3. 有提供方：先返回 NIL（排队），生成好之后缓存 + 回调
;;; ---------------------------------------------------------------------------

(reset-summaries)
(let* ((m (message :tool-result "工具输出一大堆"))
       (provider-calls 0)
       (provider-thread nil)
       (updated nil))
  (eikonal.chat:chat-register-summary-provider
   (lambda (msg)
     (declare (ignore msg))
     (incf provider-calls)
     (setf provider-thread (bt:current-thread))
     "一句话总结"))
  (eikonal.chat:chat-register-summary-updated-hook
   (lambda (context msg summary)
     (setf updated (list context msg summary))))
  (check "第一次调：还没生成好，给 NIL（绝不阻塞在调用方线程里）"
         (null (eikonal.chat:chat-message-summary m :context :ctx)))
  (check "生成好之后：缓存拿得到那句总结" (equal "一句话总结" (await-summary m))
         (format nil "~s" (eikonal.chat:chat-summary-cached m)))
  (check "回调收到 (CONTEXT MESSAGE SUMMARY) 三样"
         (equal (list :ctx m "一句话总结") updated)
         (format nil "~s" updated))
  (check "提供方是在**别的线程**上跑的（不是请求它的那条）"
         (and provider-thread (not (eq provider-thread (bt:current-thread))))
         (format nil "~s" provider-thread))
  (check "已经有缓存：再问不再调提供方，直接给那句"
         (and (equal "一句话总结" (eikonal.chat:chat-message-summary m :context :ctx))
              (= 1 provider-calls))
         (format nil "provider-calls=~d" provider-calls)))

;;; ---------------------------------------------------------------------------
;;; 4. 待办去重：同一条消息在生成期间被问很多次，只排一次队
;;; ---------------------------------------------------------------------------

(reset-summaries)
(let* ((m (message :tool-result "去重"))
       (provider-calls 0)
       (release nil))
  (eikonal.chat:chat-register-summary-provider
   (lambda (msg)
     (declare (ignore msg))
     (incf provider-calls)
     ;; 卡住第一条，让后面几条请求都撞在「pending」上。
     (loop until (eq release :go) do (sleep 0.01))
     "去重总结"))
  (dotimes (i 20) (eikonal.chat:chat-message-summary m))
  (sleep 0.2)
  (check "生成期间连问 20 次：提供方只被调一次"
         (= 1 provider-calls) (format nil "provider-calls=~d" provider-calls))
  (setf release :go)
  (await-summary m)
  (check "放行之后缓存里就是那句" (string= "去重总结" (eikonal.chat:chat-summary-cached m))))

;;; ---------------------------------------------------------------------------
;;; 5. 失败：不缓存空串，按重试节流不把 GPU 打满；CLEAR 之后恢复
;;; ---------------------------------------------------------------------------

(reset-summaries)
(let* ((m (message :tool-result "失败"))
       (provider-calls 0))
  (eikonal.chat:chat-register-summary-provider
   (lambda (msg) (declare (ignore msg)) (incf provider-calls) nil))
  (eikonal.chat:chat-message-summary m)
  (sleep 0.2)
  (check "提供方返回 NIL：缓存里什么都没有" (null (eikonal.chat:chat-summary-cached m)))
  (eikonal.chat:chat-message-summary m)
  (sleep 0.2)
  (check "失败后短时间内再问：不再重排（提供方还是只调了一次）"
         (= 1 provider-calls) (format nil "provider-calls=~d" provider-calls)))

(reset-summaries)
(let* ((m (message :tool-result "抛错"))
       (provider-calls 0))
  (eikonal.chat:chat-register-summary-provider
   (lambda (msg) (declare (ignore msg)) (incf provider-calls) (error "模型没起来")))
  (eikonal.chat:chat-message-summary m)
  (sleep 0.2)
  (check "提供方抛错：按「这次失败」处理，不把错误抛给界面、也不缓存"
         (and (null (eikonal.chat:chat-summary-cached m)) (= 1 provider-calls))))

(reset-summaries)
(let* ((m (message :tool-result "恢复"))
       (provider-calls 0))
  (eikonal.chat:chat-register-summary-provider
   (lambda (msg) (declare (ignore msg)) (incf provider-calls) nil))
  (eikonal.chat:chat-message-summary m)
  (sleep 0.15)
  (eikonal.chat:chat-register-summary-provider
   (lambda (msg) (declare (ignore msg)) (incf provider-calls) "这次成了"))
  (eikonal.chat:chat-summary-clear)
  (eikonal.chat:chat-message-summary m)
  (check "CLEAR 清掉失败记录之后能重新生成"
         (string= "这次成了" (await-summary m))
         (format nil "~s" (eikonal.chat:chat-summary-cached m))))

;;; ---------------------------------------------------------------------------
;;; 6. 几条消息：按排队顺序一条条生成（串行，不并发抢 GPU）
;;; ---------------------------------------------------------------------------

(reset-summaries)
(let* ((messages (list (message :reasoning "甲") (message :reasoning "乙")
                       (message :reasoning "丙")))
       (order '()))
  (eikonal.chat:chat-register-summary-provider
   (lambda (msg)
     (push (eikonal.chat:chat-message-text msg) order)
     (format nil "总结 ~a" (eikonal.chat:chat-message-text msg))))
  (dolist (m messages) (eikonal.chat:chat-message-summary m))
  (poll-until (lambda () (every #'eikonal.chat:chat-summary-cached messages)))
  (check "三条都生成好了、顺序就是排队顺序（先进先出、串行）"
         (equal '("甲" "乙" "丙") (nreverse order))
         (format nil "~s" order))
  (check "每条各拿各的总结（没串台）"
         (and (string= "总结 甲" (eikonal.chat:chat-summary-cached (first messages)))
              (string= "总结 丙" (eikonal.chat:chat-summary-cached (third messages))))))

;;; ---------------------------------------------------------------------------
;;; 7. 提供方接口本身
;;; ---------------------------------------------------------------------------

(reset-summaries)
(check "没登记时 CHAT-SUMMARY-PROVIDER 是 NIL"
       (null (eikonal.chat:chat-summary-provider)))
(let ((fn (lambda (m) (declare (ignore m)) "x")))
  (eikonal.chat:chat-register-summary-provider fn)
  (check "登记之后读得回来" (eq fn (eikonal.chat:chat-summary-provider))))
(eikonal.chat:chat-register-summary-provider nil)
(check "再登记 NIL 就撤掉" (null (eikonal.chat:chat-summary-provider)))

(reset-summaries)
(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
