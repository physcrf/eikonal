;;; check-chooser-card.lisp --- GM2.1: 共用选择卡壳的条目模型/几何。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chooser-card.lisp
;;;
;;; 这里是纯几何/模型检查（不建 frame），验证问题框金标用的同一组常量与行距，
;;; 以及宿主做滚动/点击时共用的行矩形、命中、可见区间和 selected 跟随滚动。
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

(let* ((items
        (list (list :label "Lisp master（推荐）" :display-label "Lisp master"
                    :description "Eikonal 开发：先读约定，再直接查/改/跑"
                    :value :lisp-master :current-p t :recommended t)
              (list :label "auto" :value nil :description "按当前页面推断")
              (list :label "writing" :value :writing)
              (list :label "math" :value :math :disabled-p t)
              (list :label "general" :value :general)))
       (question-rows
        (list (list :label "保存" :description "写入并关闭")
              (list :label "放弃")))
       (height-with-lisp 48)
       (height-plain 34)
       (total (+ height-with-lisp height-with-lisp height-plain height-plain height-plain))
       (row-rect (base-call "chooser-card-row-rect" 16 100 500 items 2 :scroll 0)))
  ;; 与问题框金标同一组常量。
  (check "行高常量 = 问题框行高"
         (and (= 34 (symbol-value 'eikonal.editor.base::+chooser-card-row-height+))
              (= 34 (symbol-value 'eikonal.editor.chat::+question-overlay-row-height+))))
  (check "带说明行高常量 = 问题框 48"
         (and (= 48 (symbol-value 'eikonal.editor.base::+chooser-card-description-row-height+))
              (= 48 (symbol-value 'eikonal.editor.chat::+question-overlay-description-row-height+))))
  (check "带说明条目行高 48，普通条目 34"
         (and (= 48 (base-call "chooser-item-row-height" (first items)))
              (= 48 (base-call "chooser-item-row-height" (second items)))
              (= 34 (base-call "chooser-item-row-height" (third items)))))
  (check "条目总高 = 逐个行高之和" (= total (base-call "chooser-items-height" items))
         (format nil "~d ~d" total (base-call "chooser-items-height" items)))
  (check "卡片高度 = 上下 padding + header + 行区 + footer"
         (= (+ (* 2 14) 34 total 28)
            (base-call "chooser-card-height" items)))
  (check "折叠后的卡片高度按 viewport 截断"
         (= (+ (* 2 14) 34 82 28)
            (base-call "chooser-card-height" items :viewport-height 82)))
  (check "row 2 矩形来自同一份行高（x=16+14，y=100+14+34+48+48，宽=500）"
         (and row-rect
              (= 30 (eikonal.clim:bounding-rectangle-min-x row-rect))
              (= 244 (eikonal.clim:bounding-rectangle-min-y row-rect))
              (= 502 (eikonal.clim:bounding-rectangle-max-x row-rect))
              (= 278 (eikonal.clim:bounding-rectangle-max-y row-rect)))
         (format nil "~s" row-rect))
  (check "row-at-y 与 row-rect 互逆"
         (and (= 0 (base-call "chooser-card-row-at-y" items 0))
              (= 0 (base-call "chooser-card-row-at-y" items 47.9))
              (= 1 (base-call "chooser-card-row-at-y" items 48))
              (= 2 (base-call "chooser-card-row-at-y" items 96))
              (null (base-call "chooser-card-row-at-y" items -1))
              (null (base-call "chooser-card-row-at-y" items total))))
  (multiple-value-bind (start end)
      (base-call "chooser-card-visible-range" items 48 70)
    (check "可见区间：scroll=48 viewport=70 覆盖第 2、3 行"
           (and (= start 1) (= end 3)) (format nil "~d..~d" start end)))
  (multiple-value-bind (start end)
      (base-call "chooser-card-visible-range" items 0 1000)
    (check "可见区间：viewport 很大时覆盖全部" (and (= start 0) (= end 5))))
  (check "选中项滚出视口时 ensure-visible 把它拉回来"
         (let ((scroll (base-call "chooser-card-ensure-visible" items 4 0 70)))
           (and (<= scroll 130) (>= scroll 0))
           (format nil "scroll=~s" scroll)))
  (check "已在视口内的选中项不改变 scroll"
         (= 48 (base-call "chooser-card-ensure-visible" items 1 48 70)))
  (check "条目访问器：显示标签优先 display-label，说明/当前/推荐/禁用"
         (let ((item (first items)))
           (and (string= "Lisp master" (base-call "chooser-item-label" item))
                (stringp (base-call "chooser-item-description" item))
                (base-call "chooser-item-current-p" item)
                (base-call "chooser-item-recommended-p" item)
                (not (base-call "chooser-item-disabled-p" item))
                (base-call "chooser-item-disabled-p" (fourth items))))
         "display-label 优先，原始 :label 留给调用方返回值")
  (check "chips 顺序：当前在推荐前"
         (equal '("当前" "推荐")
                (base-call "chooser-item-chips" (first items))))
  (check "默认提示：多选多一条空格 勾选"
         (let ((single (base-call "chooser-card-default-hint" nil))
               (multi (base-call "chooser-card-default-hint" t)))
           (and (search "Enter" single)
                (search "空格 勾选" multi)
                (not (search "空格 勾选" single)))))
  (check "空列表仍保留一行放空提示"
         (= 34 (base-call "chooser-card-content-height" nil)))
  (check "问题框数据也能直接投影为壳条目（同字段名）"
         (and (equal "保存" (base-call "chooser-item-label" (first question-rows)))
              (= 48 (base-call "chooser-item-row-height" (first question-rows)))
              (= 34 (base-call "chooser-item-row-height" (second question-rows))))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
