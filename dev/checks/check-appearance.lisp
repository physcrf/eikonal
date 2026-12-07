(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.appearance"))
(load (merge-pathnames "support.lisp" *load-truename*))

(eikonal.appearance:defsetting :tm1-height 32
  :type (integer 8 80) :scope :layout :doc "底栏高度")

(eikonal.appearance:defsetting :tm1-leading 1.4
  :type (real 0.8 3.0) :scope :layout :doc "行距")

(check "defsetting 注册元数据"
       (let ((meta (eikonal.appearance:find-setting :tm1-height)))
         (and meta
              (eql 32 (eikonal.appearance:setting-default meta))
              (eq :layout (eikonal.appearance:setting-scope meta)))))

(check "默认层取值"
       (= 32 (eikonal.appearance:app-value-resolved
              :tm1-height nil :phase :layout)))

;; 无限定符方法 = 用户/数据层
(defmethod eikonal.appearance:app-value ((setting (eql :tm1-height))
                                         context &key phase)
  (declare (ignore context phase))
  40)
(check "用户方法覆盖默认"
       (= 40 (eikonal.appearance:app-value-resolved
              :tm1-height nil :phase :layout)))

;; :theme 层低于用户方法
(defmethod eikonal.appearance:app-value :theme ((setting (eql :tm1-height))
                                                context &key phase)
  (declare (ignore context phase))
  24)
(check "用户层高于主题层"
       (= 40 (eikonal.appearance:app-value-resolved
              :tm1-height nil :phase :layout)))

;; set-setting 写数据层，但更具体的用户方法先返回
(eikonal.appearance:set-setting :tm1-leading 1.6)
(check "set-setting 的数据层生效"
       (= 1.6 (eikonal.appearance:app-value-resolved
               :tm1-leading nil :phase :layout)))

;; 函数档
(eikonal.appearance:set-setting :tm1-leading
                                (lambda (context &key phase)
                                  (declare (ignore context phase))
                                  1.8))
(check "函数档在解析协议里调用"
       (= 1.8 (eikonal.appearance:app-value-resolved
               :tm1-leading nil :phase :layout)))

;; 动态覆盖最高
(check "with-appearance 动态覆盖"
       (eikonal.appearance:with-appearance '(:tm1-height 28)
         (= 28 (eikonal.appearance:app-value-resolved
                :tm1-height nil :phase :layout))))
(check "with-appearance 退出后恢复"
       (= 40 (eikonal.appearance:app-value-resolved
              :tm1-height nil :phase :layout)))

;; 快照/摘要幂等
(eikonal.appearance:apply-appearance)
(let ((stamp (eikonal.appearance:appearance-stamp))
      (snapshot (copy-tree (eikonal.appearance:appearance-snapshot))))
  (eikonal.appearance:apply-appearance)
  (check "同一快照重复 apply 幂等"
         (and (= stamp (eikonal.appearance:appearance-stamp))
              (equal snapshot (eikonal.appearance:appearance-snapshot))))
  (check "动态覆盖改变摘要"
         (eikonal.appearance:with-appearance '(:tm1-height 20)
           (/= stamp (eikonal.appearance:appearance-stamp)))))

;; 坏值聚合，不中断第一个错误
(eikonal.appearance:set-setting :tm1-leading "bad")
(eikonal.appearance:apply-appearance)
(check "坏值收进问题表并用默认值"
       (and eikonal.appearance:*appearance-problems*
            (= 1.4 (cdr (assoc :tm1-leading
                               (eikonal.appearance:appearance-snapshot))))))
(eikonal.appearance:set-setting :tm1-leading 1.6)
(eikonal.appearance:apply-appearance)

(check "describe-appearance 带来源"
       (let ((text (string-downcase (eikonal.appearance:describe-appearance))))
         (and (search ":tm1-height" text)
              (search "scope=:layout" text)
              (search "source=:user" text))))

(report-audit :label "外观设置")
