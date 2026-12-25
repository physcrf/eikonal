;;;; chat-composer-state.lisp --- 输入卡片的收起 / 展开、任务条重画与点击。
;;;;
;;;; 从 CHAT-COMPOSER 拆出（文件大小 ratchet：顶层定义数 26 > 25）。这里全是**状态与
;;;; 交互**：改高度、重排聊天列、按后端状态刷任务条、卡片上的点击分流；卡片本身的
;;;; 类、两档/三档高度与边框装饰仍在 CHAT-COMPOSER。
;;;;
;;;; 加载顺序：CHAT-COMPOSER 之后、CHAT-INPUT 之前（后者发完消息要
;;;; CHAT-COMPOSER-COLLAPSE）。

(cl:in-package #:eikonal.editor.chat)

;; 输入框的聚焦在 CHAT-INPUT 里、对话区聚焦在 CHAT-SURFACE-SUPPORT 里（本文件之后
;; 加载）：点输入框/展开卡片留白时用前者；任务条占住输入框时把焦点交给后者，但点
;; 任务条本身不展开，想打字走 C-M-R。
;; `CHAT-LAYOUT-INTENT` 在 CHAT-LAYOUT-STATE 里（本文件之后）：卡片上的点击与任务条抢
;; 焦点都翻成意图，别在这里自己拼 setter。
(declaim (ftype (function (t) t) eikonal.editor.chat:chat-input-focus)
         (ftype (function (t) t) eikonal.editor.chat:chat-input-start-typing)
         (ftype (function (t) t) eikonal.editor.chat:chat-transcript-buffer-focus)
         (ftype (function (t t) t) eikonal.editor.chat:chat-layout-intent))

;;; ---------------------------------------------------------------------------
;;; 收起 / 展开
;;; ---------------------------------------------------------------------------

(defun chat-composer-repaint (frame)
  "只重画输入卡片（内容变了、高度没变时用）。

卡片是 `OVERLAY-PANE`，没有显示函数：`REDISPLAY-FRAME-PANE` 的默认主方法对它什么都不
做，任务条根本不会落笔（2026-12-21 任务条重影：一秒的定时刷新走这里，旧字一直留在屏幕
上，直到某次局部重画把新字叠上去）。直接 `REPAINT-SHEET` 这张卡片。

`REPAINT-SHEET :AROUND` 在任务条占位时会把任何局部区域升级成整张卡片（见
CHAT-COMPOSER），所以这一次重画落在屏幕上的总是一份完整的内容。"
  (let ((composer (frame-chat-composer frame)))
    (when (and composer (eikonal.clim:sheet-grafted-p composer))
      (eikonal.clim:repaint-sheet composer
                                  (eikonal.clim:sheet-region composer)))))

(defun chat-composer-relayout (frame)
  "卡片高度 / 输入区行数变了：清掉尺寸缓存，让聊天列重新排一次。

`:RESIZE-FRAME` **必须为 NIL**：T 会让 CLIM 一路走到 TOP-LEVEL-SHEET-PANE 的
`LAYOUT-FRAME`（无尺寸），也就是请窗口管理器按空间要求重设**整个窗口**；用户看到
「发消息后窗口突然变高、内容留在下面」。真正重排的是下面那一次 `ALLOCATE-SPACE`：
只排聊天这一列，因为列的高度没变（顶栏/底栏都不动），变的只是列内三块怎么分。
空出来的两行由对话区（转录 scroller 的 max-height 是 `+FILL+`）接走。"
  (let ((composer (frame-chat-composer frame))
        (rack (frame-chat-rack frame)))
    (when (and composer (eikonal.clim:sheet-grafted-p composer))
      (let* ((transcript (frame-chat-transcript-surface-pane frame))
             (transcript-height (and transcript
                                     (eikonal.clim:bounding-rectangle-height
                                      transcript))))
        ;; 先清掉卡片自己的空间要求缓存，再**只重排聊天这一列**。
        ;;
        ;; 不能指望 LAYOUT-FRAME：聊天列外面是 `CLIPPING-SLOT-PANE`，它的 ALLOCATE-SPACE
        ;; 只 RESIZE-SHEET 孩子、不往下 ALLOCATE（槽要能压到 0 宽，见 GUI.LISP），
        ;; 于是整帧重排走不到这里（实测：COMPOSE-SPACE 已经报 38，窗格还在 88 上）。
        ;; 列的**高度**没变（顶栏/底栏都不动），变的只是列内三块怎么分：直接按当前
        ;; 矩形重排这一列，腾出来的两行由对话区接走。
        (with-noted-errors ()
          (eikonal.clim:change-space-requirements composer :resize-frame nil))
        (when rack
          (multiple-value-bind (width height)
              (eikonal.clim:bounding-rectangle-size
               (eikonal.clim:sheet-region rack))
            (when (and (plusp width) (plusp height))
              (with-noted-errors ()
                (eikonal.clim:allocate-space rack width height)
                ;; 卡片自己的矩形得自己给：`ALLOCATE-SPACE` 打到 rack 上时用的是 rack
                ;; **缓存的**子窗格要求，「收起 0 行 → 展开 3 行」这一拍不生效 —— 卡片一直
                ;; 停在 0 高（2026-12-11 实测：COMPOSE-SPACE 报 94，卡片区域 (1120 0)，
                ;; 输入窗格 0×0）。一块 0×0 的窗格收不到键盘事件，用户看到的就是「每次
                ;; 任务做完输入框不能输入」。必须在 rack 排完之后给，否则又被它盖回 0。
                (let ((card-height (eikonal.clim:space-requirement-height
                                    (eikonal.clim:compose-space composer))))
                  (when (plusp card-height)
                    (eikonal.clim:resize-sheet composer width card-height)
                    (eikonal.clim:allocate-space composer width card-height)))))))
        (chat-composer-repaint frame)
        ;; 卡片让出来的高度由转录区接走，RECOMPOSE/ALLOCATE 只改了矩形；新露出来的那一段
        ;; 不重画就会保留上一帧的墨迹或空白（2026-12-15 探针：卡片收起来后用户气泡的字
        ;; 少了半截，整块刷新才回来）。只有转录区高度真的变了才刷新，避免任务条等频繁
        ;; 重排时白刷整块 surface；不切换跟底、不动光标/内容，读者翻在旧消息上时不挪位置。
        (when (and transcript
                   (eikonal.clim:sheet-grafted-p transcript)
                   (not (= transcript-height
                           (eikonal.clim:bounding-rectangle-height transcript))))
          (with-noted-errors ()
            ;; 跟底时视口高度一变，滚动上限也跟着变；先把滚动摆到新的底部，再整块重画，
            ;; 否则末条消息会悬在中间、底下留一条空白，等下一次流式刷新才被拽回去。
            (when (chat-transcript-surface-follow-p transcript)
              (chat-transcript-surface-scroll-bottom transcript))
            (eikonal.editor.surface:document-surface-refresh transcript)))))))

(defun chat-composer-set-expanded (frame expanded)
  "把输入卡片设成展开（三行）/ 收起（一行或任务条）；真的变了返回 T。"
  (when (typep frame 'eikonal)
    (let ((old (frame-chat-composer-expanded-p frame))
          (new (and expanded t)))
      (unless (eq old new)
        (setf (frame-chat-composer-expanded-p frame) new)
        (chat-composer-relayout frame)
        ;; DL1 D2：composer 收起/展开是 hover/焦点类 bug 的常见现场，记一条迁移。
        (when (fboundp 'eikonal.editor.surface:note-input-trace-transition)
          (eikonal.editor.surface:note-input-trace-transition frame :composer
                                       :detail (list :from old :to new)))
        t))))

(defun refresh-chat-task-bar (frame)
  "后端状态里的目标 / 计划 / 待办变了就重画任务条（AI 顶栏那口一秒的钟顺带叫）。

没变就什么都不做：这些任务是静态的，不该每秒重画一次输入卡片。**显示状态**变了
（任务出现/消失，单行输入框 ⇄ 任务条）才重排 —— 卡片高度不变，但输入区从 1 行变 0 行。
"
  (when (typep frame 'eikonal)
    (let* ((model (eikonal.editor.chat:chat-task-bar-model frame))
           (signature (eikonal.editor.chat:chat-task-bar-signature-of model))
           (shown (and (not (null model))
                       (not (frame-chat-composer-expanded-p frame))
                       ;; 有草稿时任务条不占位（见 CHAT-TASK-BAR-VISIBLE-P），
                       ;; 指纹里也要按「没显示」算，不然一有草稿就白排一次版。
                       (eikonal.editor.chat:chat-composer-input-empty-p frame)))
           (old (frame-chat-task-bar-signature frame))
           (old-shown (and old (getf old :shown))))
      (setf (frame-chat-task-bar-signature frame)
            (list :signature signature :shown shown))
      (unless (and (equal signature (getf old :signature))
                   (eq shown old-shown))
        (if (eq shown old-shown)
            (chat-composer-repaint frame)
            (progn
              (chat-composer-relayout frame)
              ;; 任务条刚出现时**不把焦点推去对话区**（用户 2026-12-17）：思考中光标在
              ;; 输入框就留在输入框，打一个字草稿会让那一行卡片回来。
              t))))))

;;; ---------------------------------------------------------------------------
;;; 点卡片：动作按钮 / 输入框留白
;;; ---------------------------------------------------------------------------

(defmethod eikonal.clim:handle-event ((pane chat-composer-pane)
                                      (event eikonal.clim:pointer-button-press-event))
  "点输入卡片：动作按钮由子窗格执行目标动作；空白处展开输入框并聚焦。

任务条占住卡片时输入框是零行的（见 CHAT-COMPOSER-INPUT-LINES），但点任务条本身
只是点了一下状态显示，**不是**「我要打字」：不展开输入框（用户 2026-12-25：
思考中点击待办栏，输入框被自动叫了出来，这是 bug）。想输入仍可走 C-M-R。
"
  (declare (ignore event))
  (let ((frame (eikonal.clim:pane-frame pane)))
    (when (and (typep frame 'eikonal)
               (not (eikonal.editor.chat:chat-task-bar-visible-p frame :peek t)))
      ;; 任务条动作由 composer 的 ICON-BUTTON-PANE 子窗格先接收；落到 composer
      ;; 本身且没有任务条占位时才是「点卡片要打字」。
      (eikonal.editor.chat:chat-layout-intent frame :type))
    nil))
