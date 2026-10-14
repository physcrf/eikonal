(defsystem "eikonal.chat.qwen"
  ;; 把 ~/.qwen 的本地模型（Ollama）接成折叠行的总结提供方：加载时自己登记进
  ;; EIKONAL.CHAT 的提供方表（见 CHAT-REGISTER-SUMMARY-PROVIDER），聊天面板随即可用。
  ;; 它**不在 EIKONAL.CLIM 的依赖里**：本地模型是可选的（没装 / 没开时折叠行照旧显示本机
  ;; 预览），由 RUN.LISP 按 EIKONAL_SUMMARY 决定要不要加载（默认加载）。
  :depends-on ("eikonal.chat"
               ;; 打 Ollama 用 CURL（参数表直接 exec）；HTTP 收发与路径工具都在 UIOP 里。
               "uiop")
  :serial t
  :components ((:file "packages")
               (:file "qwen")))
