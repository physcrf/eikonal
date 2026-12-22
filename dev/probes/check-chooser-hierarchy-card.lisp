;;; check-chooser-hierarchy-card.lisp --- MC1.1: 层级条目的纯层模型/几何。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chooser-hierarchy-card.lisp
;;;
;;; 不建 frame：验证 :children 访问、分支判定、面包屑行高与提示文案；单层卡片
;;; 的高度和提示保持原有结果。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defparameter +base+ "EIKONAL.EDITOR.BASE")
(defun base-call (name &rest args)
  (apply (symbol-function (intern (string-upcase name) (find-package +base+))) args))

(let* ((leaf (list :label "退出" :value :quit))
       (empty-branch (list :label "空" :value :empty :children nil))
       (branch (list :label "主题" :value :themes
                     :children (list (list :label "浅色" :value :light)
                                     (list :label "深色" :value :dark))))
       (lazy (list :label "懒" :value :lazy
                   :children-function (lambda (item)
                                        (declare (ignore item))
                                        (error "首版不能调用 :children-function"))))
       (items (list leaf empty-branch branch lazy))
       (plain-height (base-call "chooser-card-height" items))
       (crumb-height (base-call "chooser-card-height" items :breadcrumb-p t)))
  (check "叶子没有 children，分支有非空 children"
         (and (null (base-call "chooser-item-children" leaf))
              (null (base-call "chooser-item-branch-p" leaf))
              (null (base-call "chooser-item-branch-p" empty-branch))
              (equal (length (base-call "chooser-item-children" branch)) 2)
              (base-call "chooser-item-branch-p" branch)))
  (check ":children-function 不算分支，也不在首版调用"
         (and (null (base-call "chooser-item-branch-p" lazy))
              (eq :lazy (base-call "chooser-item-value" lazy))))
  (check "面包屑只给卡片加一行高度"
         (= (+ (symbol-value
                'eikonal.editor.base::+chooser-card-breadcrumb-height+)
               plain-height)
            crumb-height)
         (format nil "plain=~d crumb=~d" plain-height crumb-height))
  (check "默认单层提示保持原样"
         (and (string= "↑/↓ 选择   Enter 确认   Esc 取消"
                       (base-call "chooser-card-default-hint" nil))
              (search "空格 勾选"
                      (base-call "chooser-card-default-hint" t))))
  (check "分支/返回提示只在层级态改变"
         (let ((branch-hint (base-call "chooser-card-default-hint" nil
                                      :branch-p t))
               (child-hint (base-call "chooser-card-default-hint" nil
                                     :branch-p t :can-return-p t)))
           (and (search "Enter 进入" branch-hint)
                (not (search "← 返回" branch-hint))
                (search "← 返回" child-hint))))
  (check "带说明/普通条目的行高不受面包屑影响"
         (= 34 (base-call "chooser-item-row-height" branch))
         (format nil "~d" (base-call "chooser-item-row-height" branch))))

(format t "~&@@@ 层级卡片纯层探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
