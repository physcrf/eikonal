# eikonal.file-io（PB1 Phase C 过渡）

文件/页面 codec 的公开边界面：document 类、格式注册表、读写入口、tree document。
定义暂时仍在 `eikonal.base`（它与 page/document 类的加载顺序缠在一起）；新代码可以
先从这里导入，后续再把定义搬过来。见 `documentation/archive/2026-11-archive-batch3.tar.gz` 的 `2026-11-PB1-package-boundary.md`。
