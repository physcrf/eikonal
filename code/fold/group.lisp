;;; 把**相邻的**可折叠项并成一项。机制层只认谓词，不知道「为什么」可折：聊天层传
;;; CHAT-MESSAGE-FOLDABLE-P，别的视图可以传自己的谓词。
;;;
;;; 返回形状与聊天原来的 CHAT-TRANSCRIPT-ITEMS 一致：
;;;   - 不可折项各自一项；
;;;   - 连续的可折项并成一个列表；
;;;   - **只有一个**可折项时不包成单元素列表，仍旧是那个对象本身；
;;;   - 输入顺序不变，不修改输入，也不复制项（只新建结果列表与分组列表）。
(cl:in-package #:eikonal.fold)

(defun fold-group-adjacent (items &key (foldable-p #'identity))
  "把 ITEMS 中相邻的可折项并成一组。

FOLDABLE-P 是单参数谓词：真表示这一项该并进折叠组。默认 IDENTITY（真值即可折）。

返回列表的元素有两种：不可折项本身，或一个按原顺序排列的可折项列表。连续的可折项只有
一条时返回那条本身（不造单元素列表），这样调用方不必区分「一条过程消息」与「一组过程
消息」的旧形状。"
  (let ((result '())
        (run '()))
    (labels ((flush ()
               (when run
                 (push (if (null (rest run))
                           (first run)
                           (nreverse run))
                       result)
                 (setf run '()))))
      (dolist (item items)
        (if (funcall foldable-p item)
            (push item run)
            (progn
              (flush)
              (push item result))))
      (flush))
    (nreverse result)))
