;;;; eikonal-chat-dsh --- dsh web 风格的聊天转录外观。
;;;;
;;;; 这个主题**只管聊天转录的数据**（气泡/代码卡/表格/时间/过程行），不设配色：
;;;; 配色仍由 eikonal-light / eikonal-dark / contrast 或用户主题提供。于是它可以叠在
;;;; 任何配色主题上：
;;;;
;;;;   (load-theme 'eikonal-light)
;;;;   (load-theme 'eikonal-chat-dsh)
;;;;
;;;; 不加载它，聊天就是纯文本（角色行 + 正文）；加载后由 GUI 的绘制层按
;;;; EIKONAL.CHAT:*CHAT-PRESENTATION* 画成老版本/dsh 的样子。
;;;;
;;;; 变量形状见 eikonal/code/chat/presentation.lisp 的文件头。
(cl:in-package #:eikonal.theme)

(deftheme eikonal-chat-dsh
  "dsh web 风格的聊天转录外观：右侧用户气泡、代码卡、表格框、右侧时间。"
  :kind :color)

(let ((symbol (and (find-package "EIKONAL.CHAT")
                   (find-symbol "*CHAT-PRESENTATION*" "EIKONAL.CHAT"))))
  (if symbol
      (custom-theme-set-variables
       'eikonal-chat-dsh
       (list
        symbol
        '(:role-header :process-only
          :time (:position :right)
          :user-bubble (:enabled t
                        :radius 20
                        :padding-x 14
                        :padding-y 5
                        :padding-bottom 18
                        :max-width 0.82
                        :align :right
                        :face chat-user)
          :code-card (:enabled t
                      :radius 8
                      :padding 8
                      :margin-x 8
                      :header t
                      :face chat-code
                      :header-face chat-code-header
                      :border-face chat-code-border)
          :table (:frame t
                  :header t
                  :padding 6
                  :margin-x 8
                  :radius 6
                  :after 12
                  :header-face chat-table-header
                  :accent-face chat-table-accent
                  :border-face chat-table-border)
          ;; 过程行：图标、行距；`:member-indent` 是展开的过程串里成员行的缩进
          ;; （总账那一行是抬头，成员行缩进一档、在它里面）。
          :process (:icon t :row-gap 4 :title-summary t :member-indent 16)
          ;; 消息之间的留白：16 太挤（用户 2026-11-03 反馈气泡和前后内容贴在一起）。
          ;; 气泡自己上下还有 padding，加上这 24 才看得出「一条一条」。
          :gaps (:message 24 :process 4))))
      (format *error-output*
              "~&!!! eikonal-chat-dsh：EIKONAL.CHAT 还没加载，聊天外观没有设置。~%")))

(provide-theme 'eikonal-chat-dsh)
