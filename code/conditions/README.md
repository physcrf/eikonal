# eikonal.conditions

系统图最底层：条件根与 `noted-error` 策略，**不依赖任何其他 eikonal 系统**。

- `eikonal.error`：项目所有“有意抛出”的条件的根。
  `eikonal-bug` / `eikonal-user-error` / `eikonal-environment-error` 是给新代码的
  分类词汇；旧条件不必迁移。
- `with-noted-errors` / `note-error-once`：同一位置第一次失败写一行到
  `*error-output*`，然后返回 NIL；`EIKONAL_NOTED_ERRORS=all|quiet|backtrace`
  控制策略；strict 模式下改成 `cerror`，让测试能看见。`eikonal-bug` 例外：
  它永远重抛，不会被降级成 NIL。
- `strict-mode-p` 用包名在运行时查 `eikonal.document:*eikonal-strict*`，所以本系统
  不用依赖 document。

为什么单独一个系统：document / page / base 都从 `eikonal.error` 继承，但它们在
base 之下；根条件放进其中任何一个都会造成反向依赖。这也是它不再叫
`eikonal.core` 的原因——原来那个名字只有 11 行代码，却和“编辑器内核”
（`eikonal.base`）混淆。

历史：`with-noted-errors` 原住在 `eikonal.typesetting.clim`（渲染后端），
2026-12-01 下沉到这里；`eikonal.core` 同日改名为 `eikonal.conditions`。
