;;; 字体作用域探针（R-font-scopes P0–P3）：profile 注册、视图/buffer 解析、
;;; 视图 span 样式钩子。需要离屏 frame，手动跑：
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-font-scopes.lisp
;;;
;;; 不进 make test；探针只证明「链路通」，外观仍要在真窗口看。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defparameter *dir* (merge-pathnames "eikonal-font-scopes/" (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)
(defparameter *path* (merge-pathnames "scope.txt" *dir*))
(with-open-file (out *path* :direction :output :if-exists :supersede
                          :external-format :utf-8)
  (write-string "alpha beta" out))

(defparameter *frame* nil)
(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal font scopes"))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
       (sleep 0.3)
       (let ((eikonal.clim:*application-frame* *frame*))
         (eikonal.editor.api:open-path (namestring *path*)))
       (sleep 0.3)
       (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
              (session (and surface (eikonal.editor.api:document-surface-session surface)))
              (document (and session (eikonal.editor.api:session-document session))))
         (check "拿到主 surface / session" (and surface session document))
         (check "内置 profile 已注册"
                (and (eikonal.editor.base::font-profile :fix)
                     (eikonal.editor.base::font-profile :chat)
                     (eikonal.editor.base::font-profile :ui)))
         (let ((epoch eikonal.editor.base::*font-epoch*))
           (eikonal.editor.base:define-font-profile :probe-serif :as :serif)
           (check "define-font-profile 递增 *font-epoch*"
                  (> eikonal.editor.base::*font-epoch* epoch)))
         (eikonal.editor.base:set-window-font-profile :probe-serif surface)
         (check "视图 profile 生效"
                (eq :probe-serif
                    (eikonal.editor.surface:document-surface-font-profile-name
                     surface session)))
         (check "基准 text-style 用 profile 的 family"
                (eq :serif
                    (eikonal.clim:text-style-family
                     (eikonal.editor.surface:document-surface-base-text-style
                      surface session))))
         ;; 清掉视图覆盖，buffer-local 应当接手。
         (eikonal.editor.base:set-window-font-profile nil surface)
         (when (typep document 'eikonal.base:buffer)
           (setf (eikonal.base:editor-variable document :font-profile) :probe-serif)
           (check "buffer-local :font-profile 生效"
                  (eq :probe-serif
                      (eikonal.editor.surface:document-surface-font-profile-name
                       surface session)))
           (setf (eikonal.base:editor-variable document :font-profile) nil))
         ;; 视图 span 样式：强制排一次版，确认钩子真的被调用。
         (let ((calls 0))
           (eikonal.editor.base:set-window-view-style-function
            (lambda (node start end attributes)
              (declare (ignore node start end))
              (incf calls)
              attributes)
            surface)
           (eikonal.editor.surface:document-surface-layout surface)
           (check "视图 span 样式钩子被排版调用" (plusp calls) calls))
         (eikonal.editor.base:set-window-view-style-function nil surface)
         (check "清除视图样式钩子"
                (null (eikonal.base:view-style-function
                       (eikonal.base:session-view-state session))))
         ;; 版面盒也必须跟着 profile 走：typeset 的全局缓存若只看 document/宽度，
         ;; 会把上一版 :CHAT 的盒复用给 :FIX 的窗格（2026-12-06 现场）。
         (let ((families nil))
           (eikonal.typesetting:map-box-tree
            (eikonal.editor.surface:document-surface-layout surface)
            (lambda (box x y line)
              (declare (ignore x y line))
              (when (and (eikonal.typesetting:text-box-p box)
                         (eikonal.typesetting:text-box-style box))
                (pushnew (eikonal.clim:text-style-family
                          (eikonal.typesetting:text-box-style box))
                         families))))
           (check "版面文字盒用窗格族（不是缓存的 :CHAT）"
                  (and families (every (lambda (family) (eq family :fix))
                                       families))
                  (format nil "~s" families)))
         ;; 布局以 pane-text-style 为准：即使 medium 被外部改脏，文字盒仍用窗格族。
         (let* ((medium (eikonal.clim:sheet-medium surface))
                (saved (eikonal.clim:medium-text-style medium))
                (family nil))
           (setf (eikonal.clim:medium-text-style medium)
                 (eikonal.clim:make-text-style :chat :roman 18))
           (eikonal.editor.surface:document-surface-invalidate-layout surface)
           (eikonal.typesetting:map-box-tree
            (eikonal.editor.surface:document-surface-layout surface)
            (lambda (box x y line)
              (declare (ignore x y line))
              (when (and (eikonal.typesetting:text-box-p box)
                         (eikonal.typesetting:text-box-style box))
                (setf family (eikonal.clim:text-style-family
                              (eikonal.typesetting:text-box-style box))))))
           (check "medium 脱同步不影响布局族" (eq family :fix) (format nil "~s" family))
           (setf (eikonal.clim:medium-text-style medium) saved)
           (eikonal.editor.surface:document-surface-invalidate-layout surface))
         ;; C-+ 不能把编辑器 medium 拉回 CLIM 的 :SANS-SERIF 默认。
         (let ((medium (eikonal.clim:sheet-medium surface))
               (chat-family (eikonal.clim:text-style-family
                             eikonal.editor.base::*chat-text-style*)))
           (eikonal.editor.base::com-set-font-size :larger :window surface)
           (check "字号命令后 medium 仍用窗格族"
                  (eq :fix
                      (eikonal.clim:text-style-family
                       (eikonal.clim:medium-text-style medium))))
           (check "字号命令不改聊天族"
                  (eq chat-family
                      (eikonal.clim:text-style-family
                       eikonal.editor.base::*chat-text-style*))
                  (format nil "~s -> ~s" chat-family
                          (eikonal.clim:text-style-family
                           eikonal.editor.base::*chat-text-style*)))
           (eikonal.editor.base::com-set-font-size :normal :window surface))
         ;; 聊天代码 run：base 族是 :CHAT 时，:code 不再被拉回 :FIX。
         (let ((eikonal.typesetting.clim:*code-font-family* :chat)
               (context (eikonal.typesetting.clim:make-render-context
                         :text-style (eikonal.clim:make-text-style
                                      :chat :roman 18))))
           (check "聊天代码 run 保留 :CHAT 族"
                  (eq :chat
                      (eikonal.clim:text-style-family
                       (eikonal.typesetting.clim:text-attributes-text-style
                        '(:code t) context nil)))))
         ;; 2026-12-08：聊天正文/代码分族。默认（没设族）仍是等宽档、代码跟聊天族。
         (check "聊天 profile 默认等宽档、代码跟 :CHAT"
                (let ((profile (eikonal.editor.base:font-profile :chat)))
                  (and (eq :monospace
                           (eikonal.editor.base:font-profile-metrics profile))
                       (eq :chat
                           (eikonal.editor.base:font-profile-code-family profile)))))
         ;; 没设聊天族时转录沿用只读阅读面的 :PROSE（GM1.1a 的默认，不回归）。
         (check "聊天转录默认 profile 是 :PROSE"
                (eq :prose (eikonal.editor.base:chat-transcript-font-profile)))
         ;; 聊天正文换 Noto Serif：fc-match 必须带回 .ttc 的 SC 脸（index 2）。
         (eikonal.editor.base:set-chat-font-family
          "Noto Serif CJK SC" :metrics :proportional)
         (check "设了聊天族后转录 profile 是 :CHAT"
                (eq :chat (eikonal.editor.base:chat-transcript-font-profile)))
         (let ((face (cdr (assoc '(:chat :roman)
                                 eikonal.clim.truetype:*freetype-families/faces*
                                 :test #'equal)))
               (profile (eikonal.editor.base:font-profile :chat)))
           (check "聊天正文装成 Noto Serif 比例档"
                  (and (eq :proportional
                           (eikonal.editor.base:font-profile-metrics profile))
                       (string= "NotoSerifCJK-Regular.ttc"
                                (file-namestring (getf face :path)))))
           (check "Noto Serif 的 .ttc 取到 SC 脸（index 2）"
                  (eql 2 (getf face :index))
                  (format nil "~s" face)))
         ;; 代码族单独装 JetBrains；聊天 profile 的 code-family 指过去。
         (eikonal.editor.base:set-chat-code-font-family "JetBrains Mono")
         (let* ((profile (eikonal.editor.base:font-profile :chat))
                (code-family (eikonal.editor.base:font-profile-code-family profile))
                (context (eikonal.typesetting.clim:make-render-context
                          :text-style (eikonal.clim:make-text-style
                                       :chat :roman 18))))
           (check "聊天代码 run 换成 :CHAT-CODE 族"
                  (and (eq :chat-code code-family)
                       (eq :chat-code
                           (let ((eikonal.typesetting.clim:*code-font-family*
                                   code-family))
                             (eikonal.clim:text-style-family
                              (eikonal.typesetting.clim:text-attributes-text-style
                               '(:code t) context nil)))))
                  (format nil "code-family=~s" code-family)))
         (check "底栏与迷你缓冲跟代码族"
                (and (eq :chat-code
                         (eikonal.clim:text-style-family
                          (eikonal.editor.base::info-pane-text-style)))
                     (eq :chat-code
                         (eikonal.clim:text-style-family
                          (eikonal.editor.base::minibuffer-text-style)))))
         ;; 2026-12-08：正文也进外观设置。以前 install-body-font 在
         ;; :body-font-family 为 NIL 时会把 :fix 重置回 Noto Sans Mono；
         ;; set-body-font-family 现在同时写 family + metrics，apply-appearance
         ;; 之后必须还是 Noto Sans SC index 2 / :proportional。
         (eikonal.editor.base:set-body-font-family
          "Noto Sans CJK SC" :metrics :proportional)
         (let ((face (cdr (assoc '(:fix :roman)
                                 eikonal.clim.truetype:*freetype-families/faces*
                                 :test #'equal))))
           (check "正文设成 Noto Sans SC 比例档"
                  (and (eq :proportional
                           (eikonal.editor.base:font-profile-metrics
                            (eikonal.editor.base:font-profile :fix)))
                       (string= "NotoSansCJK-Regular.ttc"
                                (file-namestring (getf face :path)))
                       (eql 2 (getf face :index))))
           (eikonal.appearance:apply-appearance)
           (check "apply-appearance 后正文不被重置"
                  (and (eq :proportional
                           (eikonal.editor.base:font-profile-metrics
                            (eikonal.editor.base:font-profile :fix)))
                       (string= "NotoSansCJK-Regular.ttc"
                                (file-namestring
                                 (getf (cdr (assoc '(:fix :roman)
                                                   eikonal.clim.truetype:*freetype-families/faces*
                                                   :test #'equal))
                                       :path))))
                  (format nil "~s" face)))
         ;; P4：同一主字体、不同回退链的两个 profile 必须是不同 font 实例，
         ;; 各自带自己的链；否则 glyph 缓存会串。
         (let* ((path #p"/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf")
                ;; 文档写法是 (PATH INDEX) 的列表；这里就用列表形式，
                ;; 免得再退回只支持 (PATH . INDEX) 点对的 bug（2026-12-06）。
                (face (cons :roman (list path 0)))
                (chain-a (list (cons path 0)))
                (chain-b (list (cons path 0)
                               (cons #p"/nonexistent-fallback-font.ttf" 0))))
           (eikonal.editor.base:define-font-profile
            :probe-a :faces (list face) :fallback chain-a)
           (eikonal.editor.base:define-font-profile
            :probe-b :faces (list face) :fallback chain-b)
           (let* ((port (eikonal.clim:port *frame*))
                  (font-a (eikonal.clim:text-style-mapping
                           port (eikonal.clim:make-text-style :probe-a :roman 20)))
                  (font-b (eikonal.clim:text-style-mapping
                           port (eikonal.clim:make-text-style :probe-b :roman 20))))
             (check "同主字体不同回退得到不同 font 实例"
                    (and font-a font-b (not (eq font-a font-b))))
             (check "font 带 profile 的回退链"
                    (equal chain-a
                           (eikonal.clim.truetype::font-fallback-sources font-a)))
             (check "family 回退注册表可查"
                    (equal chain-a
                           (eikonal.clim.truetype::font-family-fallback-sources
                            :probe-a)))))))
         ;; style key 必须随代数变化；三层缓存才能一起失配。
         (handler-case
             (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
                    (session (eikonal.editor.api:document-surface-session surface))
                    (before (eikonal.editor.surface:document-surface-style-key
                             surface session)))
               (eikonal.editor.base::bump-style-epoch :font-p t)
               (check "style key 随 epoch 变化"
                      (not (equal before
                                  (eikonal.editor.surface:document-surface-style-key
                                   surface session)))))
           (error (c) (format t "~&STYLEKEY-ERROR ~a~%" c)))
         ;; 运行时刷新路径：清 font cache、丢全局 layout、重画，不应报错。
         (check "运行时字体状态刷新"
                (eikonal.editor.base::refresh-font-state-after-change))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))

(format t "~&@@@ 字体作用域检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FONT-SCOPES-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FONT-SCOPES-FAILED~%") (uiop:quit 1)))
