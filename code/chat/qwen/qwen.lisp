;;; 把 ~/.qwen 里的本地模型接成折叠行的**总结提供方**（qwen3.8:27b，Ollama）。
;;;
;;; 用户 2026-10-13 要折叠行上显示一句总结（而不是「N 行 / M 字」），并点明用 ~/.qwen 那个
;;; 本地模型现生成。调度那一半在 EIKONAL.CHAT 里（提供方登记、按消息缓存、一条后台线程
;;; 串行跑，见 code/chat/summary.lisp）；这一层是提供方本体：把消息拼成提示词、打
;;; `POST /api/generate`、从回答里抠出那句话。
;;;
;;; 为什么用 CURL 而不是 Lisp 的 HTTP 客户端：这一层只依赖 UIOP（EIKONAL.CHAT 已经依赖
;;; 它），不必再拉一个 socket/HTTP 库；Ollama 的响应可能是 chunked、也可能带一坨
;;; `context` 字段，交给 curl 收发最省事。命令用**参数表**直接 exec（不经 shell），所以
;;; 提示词里的引号 / 反斜杠 / 换行不会变成 shell 语法。
;;;
;;; 环境变量（都在加载时读进这几个参数；初始化文件里也可以 SETF 覆盖）：
;;;
;;;   EIKONAL_SUMMARY=0            关掉（默认开）；关掉时只是不登记提供方，折叠行照旧显示本机预览
;;;   EIKONAL_SUMMARY_MODEL        模型名（默认 qwen3.8:27b）
;;;   EIKONAL_SUMMARY_URL          /api/generate 的地址（默认 http://127.0.0.1:11434/api/generate）
;;;   EIKONAL_SUMMARY_CURL         curl 可执行文件（默认 curl）
;;;   EIKONAL_SUMMARY_TIMEOUT      秒（默认 120：冷启动要把 16G 权重量进显存，第一次会十几秒）
;;;
;;; 连不上 / 超时 / 模型报错都只是「这次没生成出来」：返回 NIL，由 EIKONAL.CHAT 记一次失败
;;; 并节流重试（+CHAT-SUMMARY-RETRY-SECONDS+），界面那侧继续画本机预览 —— 绝不把错误抛给
;;; 调用方（那是界面线程），也绝不把空串当成一句总结存下来。
(cl:in-package #:eikonal.chat.qwen)

;;; ---------------------------------------------------------------------------
;;; 配置
;;; ---------------------------------------------------------------------------

(defparameter *qwen-summary-enabled*
  (not (equal "0" (uiop:getenv "EIKONAL_SUMMARY")))
  "为 NIL 时不登记提供方（EIKONAL_SUMMARY=0）。

关掉不影响别的：折叠行显示本机预览（正文第一非空行），只是不再请模型生成那句总结。")

(defparameter *qwen-summary-model*
  (or (uiop:getenv "EIKONAL_SUMMARY_MODEL") "qwen3.8:27b")
  "Ollama 里的模型名（EIKONAL_SUMMARY_MODEL，默认 qwen3.8:27b）。")

(defparameter *qwen-summary-endpoint*
  (or (uiop:getenv "EIKONAL_SUMMARY_URL")
      "http://127.0.0.1:11434/api/generate")
  "Ollama 的 /api/generate 地址（EIKONAL_SUMMARY_URL）。")

(defparameter *qwen-summary-curl*
  (or (uiop:getenv "EIKONAL_SUMMARY_CURL") "curl")
  "CURL 可执行文件（EIKONAL_SUMMARY_CURL）。")

(defparameter *qwen-summary-timeout-seconds*
  (or (ignore-errors (parse-integer (uiop:getenv "EIKONAL_SUMMARY_TIMEOUT")))
      120)
  "一次请求最多等多少秒（EIKONAL_SUMMARY_TIMEOUT）。冷启动加载模型要十几秒，别设太小。")

(defparameter *qwen-summary-input-limit* 4000
  "喂给模型的正文最多取多少个字符（从开头取；工具结果可能几万字，全塞进去又慢又没必要）。")

(defparameter *qwen-summary-answer-limit* 30
  "要求模型给出的一句总结最多多少个字（写进提示词；不是硬截断）。")

(defparameter +qwen-summary-max-tokens+ 96
  "生成时最多吐多少个 token（给 ~40 个中文字留了余量，防它长篇大论）。")

;;; ---------------------------------------------------------------------------
;;; JSON 里的字符串：转义与解码（只用得上字符串这一种，不拉 JSON 库）
;;; ---------------------------------------------------------------------------

(defun qwen-json-escape (string)
  "把 STRING 写成 JSON 字符串**内容**（不含两端引号）。"
  (with-output-to-string (out)
    (loop for char across string
          for code = (char-code char)
          do (case char
               (#\" (write-string "\\\"" out))
               (#\\ (write-string "\\\\" out))
               (#\Newline (write-string "\\n" out))
               (#\Return (write-string "\\r" out))
               (#\Tab (write-string "\\t" out))
               (#\Backspace (write-string "\\b" out))
               (#\Page (write-string "\\f" out))
               (t (if (< code 32)
                      (format out "\\u~4,'0x" code)
                      (write-char char out)))))))

(defun qwen-json-decode-string (text start)
  "TEXT 的下标 START 处应当是一个 JSON 字符串的开引号。返回 (解码后的串 . 下一个下标)；
坏输入返回 NIL。

只处理字符串字面量需要的转义。`\\uXXXX` 直接按字符码还原 —— 代理对（emoji 那类）不拼，
ollama 的回答是 UTF-8 直接出的，不走这种转义。"
  (when (and (integerp start)
             (< start (length text))
             (char= #\" (char text start)))
    (let ((out (make-string-output-stream))
          (i (1+ start))
          (n (length text)))
      (block done
        (loop
          (when (>= i n) (return-from done nil))
          (let ((char (char text i)))
            (cond
              ((char= char #\")
               (return-from done (cons (get-output-stream-string out) (1+ i))))
              ((char= char #\\)
               (incf i)
               (when (>= i n) (return-from done nil))
               (let ((esc (char text i)))
                 (case esc
                   (#\" (write-char #\" out))
                   (#\\ (write-char #\\ out))
                   (#\/ (write-char #\/ out))
                   (#\b (write-char #\Backspace out))
                   (#\f (write-char #\Page out))
                   (#\n (write-char #\Newline out))
                   (#\r (write-char #\Return out))
                   (#\t (write-char #\Tab out))
                   (#\u (let ((hex (and (<= (+ i 4) (1- n))
                                        (subseq text (1+ i) (+ i 5)))))
                          (if (and hex (every (lambda (c) (digit-char-p c 16)) hex))
                              (progn
                                (write-char (code-char (parse-integer hex :radix 16)) out)
                                (incf i 4))
                              (return-from done nil))))
                   (t (return-from done nil))))
               (incf i))
              (t (write-char char out) (incf i)))))))))

(defun qwen-summary-parse-response (body)
  "从 Ollama 的回答 BODY（一个 JSON 对象）里抠出 `response` 那个字符串字段。

只找**顶层**那个 `\"response\"`（后面紧跟冒号）—— 提示词里即使正好出现 response 这个词，
它在请求体里是转义过的（前面有反斜杠），而且我们找的是**回答**这一份，不是请求体。"
  (when (and (stringp body) (plusp (length body)))
    (let ((key "\"response\"")
          (key-length (length "\"response\""))
          (from 0)
          (n (length body)))
      (block found
        (loop
          (let ((at (search key body :start2 from)))
            (when (null at) (return-from found nil))
            (let ((i (+ at key-length)))
              (loop while (and (< i n)
                               (member (char body i)
                                       '(#\Space #\Tab #\Newline #\Return)))
                    do (incf i))
              (if (and (< i n) (char= #\: (char body i)))
                  ;; 冒号之后是空白，再之后应当是开引号。
                  (let ((quote (position #\" body :start (1+ i))))
                    (when quote
                      (let ((decoded (qwen-json-decode-string body quote)))
                        (return-from found (and decoded (car decoded))))))
                  (setf from (1+ at))))))))))

;;; ---------------------------------------------------------------------------
;;; 提示词与请求体
;;; ---------------------------------------------------------------------------

(defun qwen-summary-system-prompt ()
  "系统提示词：把模型钉成「只说一句摘要」的摘要器。"
  (format nil
          "你在给一个编程助手面板写折叠行的摘要。用户会给你一段工作过程内容（思考、工具调用、~@
工具结果或报错）。请把它概括成**一句**不超过 ~d 个字的中文，直接输出这句话本身：~@
不要引号、不要换行、不要解释、不要句末句号，也不要复述原文。"
          *qwen-summary-answer-limit*))

(defun qwen-summary-kind-label (message)
  "这条消息在提示词里怎么称它的类型（让模型知道自己在概括什么）。"
  (case (chat:chat-message-kind message)
    (:reasoning "思考")
    (:tool-call (format nil "工具调用（~a）" (chat:chat-message-display-title message)))
    (:tool-result (if (chat:chat-message-error-p message) "工具报错" "工具结果"))
    (:error "出错说明")
    (:interrupt "打断说明")
    (t (chat:chat-message-fold-label message))))

(defun qwen-summary-prompt (message)
  "喂给模型的那段**内容**（系统提示词在外，见 QWEN-SUMMARY-SYSTEM-PROMPT）。"
  (let* ((text (or (chat:chat-message-text message) ""))
         (content (if (> (length text) *qwen-summary-input-limit*)
                      (subseq text 0 *qwen-summary-input-limit*)
                      text)))
    (format nil "类型：~a~%内容：~%~a"
            (qwen-summary-kind-label message)
            content)))

(defun qwen-summary-request-body (message)
  "`POST /api/generate` 的请求体（一个 JSON 对象字符串）。"
  (with-output-to-string (out)
    (format out "{\"model\":\"~a\",\"system\":\"~a\","
            (qwen-json-escape *qwen-summary-model*)
            (qwen-json-escape (qwen-summary-system-prompt)))
    (format out "\"prompt\":\"~a\",\"stream\":false,\"think\":false,"
            (qwen-json-escape (qwen-summary-prompt message)))
    (format out "\"keep_alive\":\"10m\",\"options\":{\"temperature\":0.2,\"num_predict\":~d}}"
            +qwen-summary-max-tokens+)))

;;; ---------------------------------------------------------------------------
;;; 清理模型那句
;;; ---------------------------------------------------------------------------

(defparameter +qwen-summary-open-quotes+ '(#\" #\' #\“ #\” #\「 #\『))
(defparameter +qwen-summary-close-quotes+ '(#\" #\' #\“ #\” #\」 #\』))
(defparameter +qwen-summary-trailing-periods+ '(#\。 #\． #\.))

(defun qwen-summary-clean (text)
  "把模型那句整理成能上屏的一行：去首尾空白、剥掉偶尔带上的成对引号、去掉句末句号。

不是串就返回 NIL。全部剥完是空串也返回 NIL（调用方按「这次没生成出来」处理）。"
  (when (stringp text)
    (let ((string (string-trim '(#\Space #\Tab #\Newline #\Return) text)))
      ;; 模型常把整句话包在引号里，成对才剥（单个引号可能是有意的）。
      (when (and (>= (length string) 2)
                 (member (char string 0) +qwen-summary-open-quotes+)
                 (member (char string (1- (length string))) +qwen-summary-close-quotes+))
        (setf string (string-trim '(#\Space #\Tab #\Newline #\Return)
                                  (subseq string 1 (1- (length string))))))
      (loop while (and (plusp (length string))
                       (member (char string (1- (length string)))
                               +qwen-summary-trailing-periods+))
            do (setf string (string-trim '(#\Space #\Tab)
                                         (subseq string 0 (1- (length string))))))
      (let ((string (string-trim '(#\Space #\Tab #\Newline #\Return) string)))
        (if (zerop (length string)) nil string)))))

;;; ---------------------------------------------------------------------------
;;; 打模型
;;; ---------------------------------------------------------------------------

(defun qwen-summary-generate (message)
  "生成 MESSAGE 的一句总结；连不上 / 超时 / 解析不出都返回 NIL（绝不抛错）。

这是登记进 EIKONAL.CHAT 的提供方（见 CHAT-REGISTER-SUMMARY-PROVIDER），由那条后台线程
串行调用，所以这里可以放心阻塞。"
  (when (and *qwen-summary-enabled* message)
    (ignore-errors
      (let* ((body (qwen-summary-request-body message))
             (output (uiop:run-program
                      (list *qwen-summary-curl*
                            "-s" "--max-time" (princ-to-string *qwen-summary-timeout-seconds*)
                            "-H" "Content-Type: application/json"
                            "--data-binary" body
                            *qwen-summary-endpoint*)
                      :output :string
                      :error-output nil
                      ;; 连不上时 curl 也退非零；这里自己判空，不要 UIOP 抛错。
                      :ignore-error-status t)))
        (qwen-summary-clean (qwen-summary-parse-response output))))))

;;; ---------------------------------------------------------------------------
;;; 开关与加载时登记
;;; ---------------------------------------------------------------------------

(defun qwen-summary-enable ()
  "登记提供方（开机默认走这条，除非 EIKONAL_SUMMARY=0）。返回 T。"
  (setf *qwen-summary-enabled* t)
  (chat:chat-register-summary-provider #'qwen-summary-generate)
  t)

(defun qwen-summary-disable ()
  "撤掉提供方：折叠行退回本机预览。返回 NIL。"
  (setf *qwen-summary-enabled* nil)
  (chat:chat-register-summary-provider nil)
  nil)

(when *qwen-summary-enabled*
  (qwen-summary-enable))
