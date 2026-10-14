;;; 审计 23：折叠行总结的**本地模型提供方**（code/chat/qwen/）—— 只验纯函数那几件，
;;; 不连模型（连模型那一趟在 REPL 里手验过；这里用「端点打不通」验失败路径也是 NIL）。
;;;
;;; 调度那一半（排队 / 缓存 / 回调）在 dev/audits/check-chat-summary.lisp。
;;;
;;;   sbcl --non-interactive --load check-chat-qwen.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.qwen" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun message (kind text &key tool-name error-p)
  (eikonal.chat:make-chat-message :assistant text :kind kind
                                  :tool-name tool-name
                                  :error-p (and error-p t)))

;;; ---------------------------------------------------------------------------
;;; 1. JSON 转义
;;; ---------------------------------------------------------------------------

(check "转义：引号与反斜杠"
       (string= "a\\\"b\\\\c" (eikonal.chat.qwen::qwen-json-escape "a\"b\\c")))

(check "转义：换行 / 回车 / 制表 / 退格 / 换页各有名字"
       (string= "a\\nb\\rc\\td\\be\\ff"
                (eikonal.chat.qwen::qwen-json-escape
                 (coerce (list #\a #\Newline #\b #\Return #\c #\Tab
                               #\d #\Backspace #\e #\Page #\f)
                         'string))))

(check "转义：换行真的写成反斜杠 n（不是原样换行）"
       (string= "第一行\\n第二行"
                (eikonal.chat.qwen::qwen-json-escape (format nil "第一行~%第二行"))))

(check "转义：其它控制字符走 \\uXXXX"
       (string= "a\\u0001b" (eikonal.chat.qwen::qwen-json-escape
                             (coerce (list #\a (code-char 1) #\b) 'string))))

;;; ---------------------------------------------------------------------------
;;; 2. JSON 字符串解码
;;; ---------------------------------------------------------------------------

(defun decode (body)
  "从 BODY 里 `response` 字段抠句子（与提供方实际走的那条路一致）。"
  (eikonal.chat.qwen:qwen-summary-parse-response body))

(check "解码：普通字符串 + 下一个下标"
       (let ((pair (eikonal.chat.qwen::qwen-json-decode-string "\"你好\"后面" 0)))
         (and (string= "你好" (car pair))
              (= 4 (cdr pair)))))

(check "解码：反斜杠转义（\\n \\\" \\\\ \\/）"
       (string= (format nil "a~%b\"c\\d/e")
                (car (eikonal.chat.qwen::qwen-json-decode-string
                      "\"a\\nb\\\"c\\\\d\\/e\"" 0))))

(check "解码：\\uXXXX 还原成字符"
       (string= "中A" (car (eikonal.chat.qwen::qwen-json-decode-string "\"\\u4e2dA\"" 0))))

(check "解码：坏输入是 NIL（没开引号 / 中途断了 / 坏转义）"
       (and (null (eikonal.chat.qwen::qwen-json-decode-string "abc" 0))
            (null (eikonal.chat.qwen::qwen-json-decode-string "\"没有收尾" 0))
            (null (eikonal.chat.qwen::qwen-json-decode-string "\"坏\\q转义\"" 0))))

;;; ---------------------------------------------------------------------------
;;; 3. 从 Ollama 的回答里抠 response
;;; ---------------------------------------------------------------------------

(defparameter *ollama-response*
  (concatenate 'string
               "{\"model\":\"qwen3.8:27b\",\"created_at\":\"2026-10-13T20:00:00Z\","
               "\"response\":\"检查会话落盘的原子性\",\"done\":true,"
               "\"done_reason\":\"stop\",\"total_duration\":558000000}"))

(check "解析：拿到 response 那句话"
       (string= "检查会话落盘的原子性" (decode *ollama-response*)))

(check "解析：response 里有转义也能还原"
       (string= (format nil "第一行~%第二行")
                (decode "{\"response\":\"第一行\\n第二行\",\"done\":true}")))

(check "解析：thinking 里出现 response 字样不干扰（找的是顶层那个键）"
       (string= "真正的回答"
                (decode "{\"thinking\":\"用户要我写一个 response 字段\",\"response\":\"真正的回答\",\"done\":true}")))

(check "解析：没有 response / 不是 JSON / 空串都给 NIL"
       (and (null (decode "{\"done\":true}"))
            (null (decode "not json at all"))
            (null (decode ""))
            (null (decode nil))))

;;; ---------------------------------------------------------------------------
;;; 4. 清理模型那句
;;; ---------------------------------------------------------------------------

(check "清理：去首尾空白与换行"
       (string= "一句总结" (eikonal.chat.qwen:qwen-summary-clean
                           (format nil "~%  一句总结  ~%"))))

(check "清理：成对引号剥掉（中英文引号都认）"
       (and (string= "一句总结" (eikonal.chat.qwen:qwen-summary-clean "\"一句总结\""))
            (string= "一句总结" (eikonal.chat.qwen:qwen-summary-clean "“一句总结”"))
            (string= "一句总结" (eikonal.chat.qwen:qwen-summary-clean "「一句总结」"))))

(check "清理：句末句号（中英文）去掉"
       (and (string= "一句总结" (eikonal.chat.qwen:qwen-summary-clean "一句总结。"))
            (string= "一句总结" (eikonal.chat.qwen:qwen-summary-clean "一句总结."))))

(check "清理：空白 / NIL / 非串都给 NIL（按「这次没生成出来」处理）"
       (and (null (eikonal.chat.qwen:qwen-summary-clean "   "))
            (null (eikonal.chat.qwen:qwen-summary-clean nil))
            (null (eikonal.chat.qwen:qwen-summary-clean 42))))

;;; ---------------------------------------------------------------------------
;;; 5. 提示词与请求体
;;; ---------------------------------------------------------------------------

(check "提示词：带上类型与正文（思考）"
       (let ((prompt (eikonal.chat.qwen:qwen-summary-prompt
                      (message :reasoning "我在想一件事"))))
         (and (search "类型：思考" prompt)
              (search "我在想一件事" prompt))))

(check "提示词：工具调用的类型写工具标题"
       (let ((prompt (eikonal.chat.qwen:qwen-summary-prompt
                      (message :tool-call "bash {\"command\":\"ls\"}" :tool-name "bash"))))
         (search "类型：工具调用（Bash）" prompt)))

(check "提示词：工具报错的类型是「工具报错」"
       (search "类型：工具报错"
               (eikonal.chat.qwen:qwen-summary-prompt
                (message :tool-result "boom" :error-p t))))

(check "提示词：超长正文按上限截断"
       (let* ((limit eikonal.chat.qwen:*qwen-summary-input-limit*)
              (long (make-string (* 2 limit) :initial-element #\x))
              (prompt (eikonal.chat.qwen:qwen-summary-prompt (message :reasoning long))))
         (and (search (make-string limit :initial-element #\x) prompt)
              (not (search (make-string (1+ limit) :initial-element #\x) prompt)))))

(check "请求体：是 JSON 对象、带 model / think:false / stream:false"
       (let ((body (eikonal.chat.qwen:qwen-summary-request-body (message :reasoning "想"))))
         (and (char= #\{ (char body 0))
              (char= #\} (char body (1- (length body))))
              (search "\"model\":\"qwen3.8:27b\"" body)
              (search "\"think\":false" body)
              (search "\"stream\":false" body))))

(check "请求体：正文里的引号 / 换行被转义，不会破坏 JSON"
       (let ((body (eikonal.chat.qwen:qwen-summary-request-body
                    (message :reasoning (format nil "他说\"好\"~%然后走了")))))
         (and (search "\\\"好\\\"" body)
              (search "\\n" body)
              ;; 转义之后不该再出现裸换行（JSON 字符串里的换行必须写成 \n）
              (null (position #\Newline body)))))

;;; ---------------------------------------------------------------------------
;;; 6. 提供方登记与失败路径
;;; ---------------------------------------------------------------------------

(eikonal.chat.qwen:qwen-summary-enable)
(check "登记：ENABLE 之后 EIKONAL.CHAT 的提供方表里就是这个提供方"
       (eq (eikonal.chat:chat-summary-provider)
           #'eikonal.chat.qwen:qwen-summary-generate))
(eikonal.chat.qwen:qwen-summary-disable)
(check "撤掉：DISABLE 之后提供方表里什么都没有"
       (null (eikonal.chat:chat-summary-provider)))
(eikonal.chat.qwen:qwen-summary-enable)
(check "再 ENABLE 能回来" (not (null (eikonal.chat:chat-summary-provider))))

(check "失败路径：端点打不通时 GENERATE 返回 NIL（不抛错、不缓存空串）"
       (let ((eikonal.chat.qwen:*qwen-summary-endpoint* "http://127.0.0.1:9/nope")
             (eikonal.chat.qwen:*qwen-summary-timeout-seconds* 3))
         (null (eikonal.chat.qwen:qwen-summary-generate (message :reasoning "想")))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
