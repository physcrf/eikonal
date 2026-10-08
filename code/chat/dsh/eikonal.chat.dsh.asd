(defsystem "eikonal.chat.dsh"
  ;; 把 dsh 接成聊天后端（回合那一套用 minimal driver，装哪棵树可选 minimal / standard
  ;; 两档，见 DSH.LISP 文件头）。它**不在默认构建里**：装 dsh 那棵树要拉进它的一大批依赖，
  ;; 只有要真连模型时才加载（(asdf:load-system "eikonal.chat.dsh")）；加载时它自己登记进
  ;; EIKONAL.CHAT 的后端表，聊天框随即可用。
  :depends-on ("eikonal.chat"
               "eikonal.base"
               "uiop"
               ;; 直接引用的东西写全（不能指望伞的传递）：CORDIS 的 CONTEXT-ON 用来挂问题
               ;; answerer，USER-QUESTIONS 是那个模块的失败类（见 DSH.LISP 的问答一节）。
               "cordis"
               ;; 实时投影要另起一个轮询线程（BORDEAUX-THREADS，与 dsh 自己用的是同一个）。
               "bordeaux-threads"
               "dsh.interaction.user-questions"
               ;; 依赖写成整个 dsh：「dsh」是那棵检出的一把**伞**（它自己的 dsh.asd，
               ;; 只把系统名列一遍，自己没有组件）。代码直接引用的
               ;; dsh.boot.minimal-driver、dsh.boot.standard-driver、dsh.core.agent、
               ;; dsh.core.session 都在其中，所以这里不再逐个点名 —— 点名等于把树里的
               ;; 分组抄一份过来，抄了会漂。
               "dsh")
  :serial t
  :components ((:file "packages")
               (:file "dsh")))