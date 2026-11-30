# eikonal.page（PB1 Phase C）

页面对象（`document` 类）、页头、操作符白名单/解释器、缺包空壳。系统只依赖
`eikonal.conditions` / `eikonal.document`，在 `eikonal.base` 之前加载；base 依赖它并
re-export 旧符号。
