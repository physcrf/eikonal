# eikonal 改名映射表

由 `tools/make-migration.py` 依据 `inventory.txt` 生成。**这份表是改名脚本的唯一依据** ✓。

## 1. 目录

| 现在 | 去处 |
| --- | --- |
| `Second-Climacs` | `eikonal/（就是项目根，代码直接铺在下面）` |
| `McCLIM` | `eikonal/eikonal.mcclim/` |
| `cl-sdl2` | `eikonal/eikonal.sdl2/` |
| `esclados` | `eikonal/eikonal.esclados/` |
| `cluffer` | `eikonal/eikonal.cluffer/` |
| `cluffer-emacs-compatibility` | `eikonal/eikonal.cluffer-emacs-compatibility/` |
| `concrete-syntax-tree` | `eikonal/eikonal.concrete-syntax-tree/` |
| `eclector` | `eikonal/eikonal.eclector/` |
| `incrementalist` | `eikonal/eikonal.incrementalist/` |
| `spell` | `eikonal/eikonal.spell/` |
| `stealth-mixin` | `eikonal/eikonal.stealth-mixin/` |
| `text.editing` | `eikonal/eikonal.text.editing/` |
| `trucler` | `eikonal/eikonal.trucler/` |
| `typesetting` | `eikonal/eikonal.typesetting/` |
| `utilities.print-items` | `eikonal/eikonal.utilities.print-items/` |
| `utilities.print-tree` | `eikonal/eikonal.utilities.print-tree/` |
| `bitfield-20211230-git` | `eikonal/eikonal.bitfield/` |
| `clouseau-stub` | `eikonal/eikonal.clouseau-stub/` |
| `TeXmacs` | `eikonal/TeXmacs/（只作参考实现，不改名）` |

## 2. 系统名

| 现在 | 改成 |
| --- | --- |
| `CLIM-spec` | `CLIM-spec` |
| `bitfield` | `eikonal.bitfield` |
| `clim` | `eikonal.clim` |
| `clim-core` | `eikonal.clim.core` |
| `clim-core/frames` | `eikonal.clim.core/frames` |
| `clim-core/silex` | `eikonal.clim.core/silex` |
| `clim-core/streams` | `eikonal.clim.core/streams` |
| `clim-core/system` | `eikonal.clim.core/system` |
| `clim-examples` | `eikonal.clim.examples` |
| `clim-examples/superapp` | `eikonal.clim.examples/superapp` |
| `clim-lisp` | `eikonal.clim.lisp` |
| `clouseau` | `eikonal.clouseau` |
| `cluffer` | `eikonal.cluffer` |
| `cluffer-base` | `eikonal.cluffer.base` |
| `cluffer-emacs-compatibility` | `eikonal.cluffer-emacs-compatibility` |
| `cluffer-simple-buffer` | `eikonal.cluffer.simple.buffer` |
| `cluffer-simple-line` | `eikonal.cluffer.simple.line` |
| `cluffer-standard-buffer` | `eikonal.cluffer.standard.buffer` |
| `cluffer-standard-line` | `eikonal.cluffer.standard.line` |
| `cluffer-test` | `eikonal.cluffer.test` |
| `concrete-syntax-tree` | `eikonal.concrete-syntax-tree` |
| `concrete-syntax-tree-destructuring` | `eikonal.concrete-syntax-tree.destructuring` |
| `concrete-syntax-tree-lambda-list` | `eikonal.concrete-syntax-tree.lambda.list` |
| `concrete-syntax-tree-lambda-list/test` | `eikonal.concrete-syntax-tree.lambda.list/test` |
| `concrete-syntax-tree-source-info` | `eikonal.concrete-syntax-tree.source.info` |
| `concrete-syntax-tree/test` | `eikonal.concrete-syntax-tree/test` |
| `eclector` | `eikonal.eclector` |
| `eclector-concrete-syntax-tree` | `eikonal.eclector.concrete.syntax.tree` |
| `eclector-concrete-syntax-tree/test` | `eikonal.eclector.concrete.syntax.tree/test` |
| `eclector.syntax-extensions` | `eikonal.eclector.syntax.extensions` |
| `eclector.syntax-extensions/test` | `eikonal.eclector.syntax.extensions/test` |
| `eclector/test` | `eikonal.eclector/test` |
| `esclados` | `eikonal.esclados` |
| `esclados-buffer` | `eikonal.esclados.buffer` |
| `esclados-command-parser` | `eikonal.esclados.command.parser` |
| `esclados-command-processing` | `eikonal.esclados.command.processing` |
| `esclados-command-table-manipulation` | `eikonal.esclados.command.table.manipulation` |
| `esclados-event-handling` | `eikonal.esclados.event.handling` |
| `esclados-example` | `eikonal.esclados.example` |
| `esclados-frame` | `eikonal.esclados.frame` |
| `esclados-help` | `eikonal.esclados.help` |
| `esclados-info-pane` | `eikonal.esclados.info.pane` |
| `esclados-io` | `eikonal.esclados.io` |
| `esclados-keyboard-macros` | `eikonal.esclados.keyboard.macros` |
| `esclados-minibuffer` | `eikonal.esclados.minibuffer` |
| `esclados-pane` | `eikonal.esclados.pane` |
| `esclados-standard-key-bindings` | `eikonal.esclados.standard.key.bindings` |
| `esclados-top-level` | `eikonal.esclados.top.level` |
| `esclados-utilities` | `eikonal.esclados.utilities` |
| `incrementalist` | `eikonal.incrementalist` |
| `incrementalist/test` | `eikonal.incrementalist/test` |
| `mcclim` | `eikonal.mcclim` |
| `mcclim-bitmaps` | `eikonal.mcclim.bitmaps` |
| `mcclim-fonts` | `eikonal.mcclim.fonts` |
| `mcclim-fonts/truetype` | `eikonal.mcclim.fonts/truetype` |
| `mcclim-layouts` | `eikonal.mcclim.layouts` |
| `mcclim-layouts/tab` | `eikonal.mcclim.layouts/tab` |
| `mcclim-null` | `eikonal.mcclim.null` |
| `mcclim-raster-image` | `eikonal.mcclim.raster.image` |
| `mcclim-raster-image/test` | `eikonal.mcclim.raster.image/test` |
| `mcclim-render` | `eikonal.mcclim.render` |
| `mcclim-sdl2` | `eikonal.mcclim.sdl2` |
| `mcclim-sdl2/base` | `eikonal.mcclim.sdl2/base` |
| `mcclim-sdl2/fast` | `eikonal.mcclim.sdl2/fast` |
| `mcclim-sdl2/full` | `eikonal.mcclim.sdl2/full` |
| `mcclim-sdl2/slow` | `eikonal.mcclim.sdl2/slow` |
| `mcclim-sdl2/staging` | `eikonal.mcclim.sdl2/staging` |
| `mcclim-sdl2/test` | `eikonal.mcclim.sdl2/test` |
| `mcclim/extensions` | `eikonal.mcclim/extensions` |
| `mcclim/looks` | `eikonal.mcclim/looks` |
| `mcclim/test` | `eikonal.mcclim/test` |
| `mcclim/test-util` | `eikonal.mcclim/test.util` |
| `sdl2` | `eikonal.sdl2` |
| `sdl2/examples` | `eikonal.sdl2/examples` |
| `second-climacs-base` | `eikonal.base` |
| `second-climacs-buffer-compilation` | `eikonal.buffer.compilation` |
| `second-climacs-clim` | `eikonal.clim` |
| `second-climacs-clim-base` | `eikonal.clim.base` |
| `second-climacs-clim-common-lisp-view` | `eikonal.clim.common.lisp.view` |
| `second-climacs-clim-fundamental-view` | `eikonal.clim.fundamental.view` |
| `second-climacs-command` | `eikonal.command` |
| `second-climacs-extensions` | `eikonal.extensions` |
| `second-climacs-math` | `eikonal.math` |
| `second-climacs-rich-text` | `eikonal.rich.text` |
| `second-climacs-syntax-common-lisp` | `eikonal.syntax.common.lisp` |
| `second-climacs-syntax-common-lisp-indentation` | `eikonal.syntax.common.lisp.indentation` |
| `second-climacs-syntax-fundamental` | `eikonal.syntax.fundamental` |
| `silex` | `eikonal.silex` |
| `silex/geometry` | `eikonal.silex/geometry` |
| `silex/graphics` | `eikonal.silex/graphics` |
| `silex/system` | `eikonal.silex/system` |
| `silex/tests` | `eikonal.silex/tests` |
| `silex/windowing` | `eikonal.silex/windowing` |
| `spell` | `eikonal.spell` |
| `spell/simple` | `eikonal.spell/simple` |
| `spell/test` | `eikonal.spell/test` |
| `stealth-mixin` | `eikonal.stealth-mixin` |
| `text.editing` | `eikonal.text.editing` |
| `text.editing/test` | `eikonal.text.editing/test` |
| `trucler` | `eikonal.trucler` |
| `trucler-base` | `eikonal.trucler.base` |
| `trucler-native` | `eikonal.trucler.native` |
| `trucler-native-test` | `eikonal.trucler.native.test` |
| `trucler-reference` | `eikonal.trucler.reference` |
| `typesetting` | `eikonal.typesetting` |
| `typesetting/tests` | `eikonal.typesetting/tests` |
| `utilities.print-items` | `eikonal.utilities.print-items` |
| `utilities.print-items/test` | `eikonal.utilities.print-items/test` |
| `utilities.print-tree` | `eikonal.utilities.print-tree` |
| `utilities.print-tree/test` | `eikonal.utilities.print-tree/test` |

## 3. 包名

| 现在 | 处置 |
| --- | --- |
| `APP` | `eikonal.app` | 改（加前缀） |
| `CLIM-DEMO.ACCEPTING-VALUES` | `eikonal.clim.demo.accepting.values` | 改 |
| `CLIM-DEMO.ANIMATION-PULSE` | `eikonal.clim.demo.animation.pulse` | 改 |
| `CLIM-DEMO.AV-TEST` | `eikonal.clim.demo.av.test` | 改 |
| `CLIM-DEMO.BORDERS-AND-OUTLINES` | `eikonal.clim.demo.borders.and.outlines` | 改 |
| `CLIM-DEMO.CONCURRENT-DRAW` | `eikonal.clim.demo.concurrent.draw` | 改 |
| `CLIM-DEMO.CONCURRENT-GRID` | `eikonal.clim.demo.concurrent.grid` | 改 |
| `CLIM-DEMO.CONCURRENT-TEXT` | `eikonal.clim.demo.concurrent.text` | 改 |
| `CLIM-DEMO.DINGUS` | `eikonal.clim.demo.dingus` | 改 |
| `CLIM-DEMO.DRAW-TEXT-TEST` | `eikonal.clim.demo.draw.text.test` | 改 |
| `CLIM-DEMO.DRAWING-TESTS` | `eikonal.clim.demo.drawing.tests` | 改 |
| `CLIM-DEMO.INDIRECT-GESTURES` | `eikonal.clim.demo.indirect.gestures` | 改 |
| `CLIM-DEMO.SEOS-BASELINE` | `eikonal.clim.demo.seos.baseline` | 改 |
| `CLIM-DEMO.SEOS-WRFG` | `eikonal.clim.demo.seos.wrfg` | 改 |
| `CLIM-DEMO.TABLES-WITH-BORDERS` | `eikonal.clim.demo.tables.with.borders` | 改 |
| `CLIM-DEMO.TIMER-GESTURES` | `eikonal.clim.demo.timer.gestures` | 改 |
| `CLIM-DEMO.TWO-PROMPTS` | `eikonal.clim.demo.two.prompts` | 改 |
| `CLIM-DEMO.UNIQUE-ID-TEST` | `eikonal.clim.demo.unique.id.test` | 改 |
| `CLIM-SYS` | `eikonal.clim.sys` | 改 |
| `CLIM-SYS/DYNAMIC-VARS` | `eikonal.clim.sys/dynamic.vars` | 改 |
| `CLIM-TESTS` | `eikonal.clim.tests` | 改 |
| `CLUFFER-CLIM` | `eikonal.cluffer.clim` | 改 |
| `MCCLIM-NULL` | `eikonal.mcclim.null` | 改 |
| `SILEX/TESTS` | `eikonal.silex/tests` | 改 |
| `app` | `eikonal.app` | 改（加前缀） |
| `bitfield` | `eikonal.bitfield` | 改（跟随同名系统） |
| `clim` | `eikonal.clim` | 改（跟随同名系统） |
| `clim-backend` | `eikonal.clim.backend` | 改（跟随同名系统） |
| `clim-demo` | `eikonal.clim.demo` | 改（跟随同名系统） |
| `clim-demo.address-book` | `eikonal.clim.demo.address.book` | 改（跟随同名系统） |
| `clim-demo.app` | `eikonal.clim.demo.app` | 改（跟随同名系统） |
| `clim-demo.calculator` | `eikonal.clim.demo.calculator` | 改（跟随同名系统） |
| `clim-demo.checkers` | `eikonal.clim.demo.checkers` | 改（跟随同名系统） |
| `clim-demo.clim-fig` | `eikonal.clim.demo.clim.fig` | 改（跟随同名系统） |
| `clim-demo.colorslider` | `eikonal.clim.demo.colorslider` | 改（跟随同名系统） |
| `clim-demo.coord-swizzling` | `eikonal.clim.demo.coord.swizzling` | 改（跟随同名系统） |
| `clim-demo.drag-and-drop-example` | `eikonal.clim.demo.drag.and.drop.example` | 改（跟随同名系统） |
| `clim-demo.execute-frame-command` | `eikonal.clim.demo.execute.frame.command` | 改（跟随同名系统） |
| `clim-demo.file-manager` | `eikonal.clim.demo.file.manager` | 改（跟随同名系统） |
| `clim-demo.graph-formatting-test` | `eikonal.clim.demo.graph.formatting.test` | 改（跟随同名系统） |
| `clim-demo.hierarchy` | `eikonal.clim.demo.hierarchy` | 改（跟随同名系统） |
| `clim-demo.image-transform-demo` | `eikonal.clim.demo.image.transform.demo` | 改（跟随同名系统） |
| `clim-demo.menu-test` | `eikonal.clim.demo.menu.test` | 改（跟随同名系统） |
| `clim-demo.misc` | `eikonal.clim.demo.misc` | 改（跟随同名系统） |
| `clim-demo.modifier-demo` | `eikonal.clim.demo.modifier.demo` | 改（跟随同名系统） |
| `clim-demo.names-and-icons` | `eikonal.clim.demo.names.and.icons` | 改（跟随同名系统） |
| `clim-demo.nested-clipping` | `eikonal.clim.demo.nested.clipping` | 改（跟随同名系统） |
| `clim-demo.output-record-example-1` | `eikonal.clim.demo.output.record.example.1` | 改（跟随同名系统） |
| `clim-demo.patterns` | `eikonal.clim.demo.patterns` | 改（跟随同名系统） |
| `clim-demo.pixmaps` | `eikonal.clim.demo.pixmaps` | 改（跟随同名系统） |
| `clim-demo.presentation-translators-test` | `eikonal.clim.demo.presentation.translators.test` | 改（跟随同名系统） |
| `clim-demo.reinitialize-frame` | `eikonal.clim.demo.reinitialize.frame` | 改（跟随同名系统） |
| `clim-demo.sheet-geometry` | `eikonal.clim.demo.sheet.geometry` | 改（跟随同名系统） |
| `clim-demo.slider-test` | `eikonal.clim.demo.slider.test` | 改（跟随同名系统） |
| `clim-demo.stopwatch` | `eikonal.clim.demo.stopwatch` | 改（跟随同名系统） |
| `clim-demo.tabdemo` | `eikonal.clim.demo.tabdemo` | 改（跟随同名系统） |
| `clim-demo.text-gadgets` | `eikonal.clim.demo.text.gadgets` | 改（跟随同名系统） |
| `clim-demo.town-example` | `eikonal.clim.demo.town.example` | 改（跟随同名系统） |
| `clim-demo.transformations-test` | `eikonal.clim.demo.transformations.test` | 改（跟随同名系统） |
| `clim-demo.views-example` | `eikonal.clim.demo.views.example` | 改（跟随同名系统） |
| `clim-extensions` | `eikonal.clim.extensions` | 改（跟随同名系统） |
| `clim-internals` | `eikonal.clim.internals` | 改（跟随同名系统） |
| `clim-lisp` | `eikonal.clim.lisp` | 改（跟随同名系统） |
| `clim-lisp-patch` | `eikonal.clim.lisp.patch` | 改（跟随同名系统） |
| `clim-simple-editor-record` | `eikonal.clim.simple.editor.record` | 改（跟随同名系统） |
| `clim-simple-editor-record-test` | `eikonal.clim.simple.editor.record.test` | 改（跟随同名系统） |
| `clim-sys` | `eikonal.clim.sys` | 改（跟随同名系统） |
| `clim-tab-layout` | `eikonal.clim.tab.layout` | 改（跟随同名系统） |
| `clim-test-util` | `eikonal.clim.test.util` | 改（跟随同名系统） |
| `clim-user` | `eikonal.clim.user` | 改（跟随同名系统） |
| `clouseau` | `eikonal.clouseau` | 改（跟随同名系统） |
| `cluffer` | `eikonal.cluffer` | 改（跟随同名系统） |
| `cluffer-base` | `eikonal.cluffer.base` | 改（跟随同名系统） |
| `cluffer-emacs` | `eikonal.cluffer.emacs` | 改（跟随同名系统） |
| `cluffer-internal` | `eikonal.cluffer.internal` | 改（跟随同名系统） |
| `cluffer-simple-buffer` | `eikonal.cluffer.simple.buffer` | 改（跟随同名系统） |
| `cluffer-simple-line` | `eikonal.cluffer.simple.line` | 改（跟随同名系统） |
| `cluffer-standard-buffer` | `eikonal.cluffer.standard.buffer` | 改（跟随同名系统） |
| `cluffer-standard-line` | `eikonal.cluffer.standard.line` | 改（跟随同名系统） |
| `cluffer-test` | `eikonal.cluffer.test` | 改（跟随同名系统） |
| `concrete-syntax-tree` | `eikonal.concrete-syntax-tree` | 改（跟随同名系统） |
| `concrete-syntax-tree-lambda-list-test` | `eikonal.concrete-syntax-tree.lambda.list.test` | 改（跟随同名系统） |
| `concrete-syntax-tree-source-info` | `eikonal.concrete-syntax-tree.source.info` | 改（跟随同名系统） |
| `concrete-syntax-tree-test` | `eikonal.concrete-syntax-tree.test` | 改（跟随同名系统） |
| `concrete-syntax-tree.tools.read-changes` | `eikonal.concrete-syntax-tree.tools.read.changes` | 改（跟随同名系统） |
| `concrete-syntax-tree.tools.release` | `eikonal.concrete-syntax-tree.tools.release` | 改（跟随同名系统） |
| `concrete-syntax-tree.tools.texinfo` | `eikonal.concrete-syntax-tree.tools.texinfo` | 改（跟随同名系统） |
| `concrete-syntax-tree.tools.write-changelog` | `eikonal.concrete-syntax-tree.tools.write.changelog` | 改（跟随同名系统） |
| `concrete-syntax-tree.tools.write-news` | `eikonal.concrete-syntax-tree.tools.write.news` | 改（跟随同名系统） |
| `eclector.base` | `eikonal.eclector.base` | 改（跟随同名系统） |
| `eclector.concrete-syntax-tree` | `eikonal.eclector.concrete.syntax.tree` | 改（跟随同名系统） |
| `eclector.concrete-syntax-tree.test` | `eikonal.eclector.concrete.syntax.tree.test` | 改（跟随同名系统） |
| `eclector.parse-result` | `eikonal.eclector.parse.result` | 改（跟随同名系统） |
| `eclector.parse-result.test` | `eikonal.eclector.parse.result.test` | 改（跟随同名系统） |
| `eclector.reader` | `eikonal.eclector.reader` | 改（跟随同名系统） |
| `eclector.reader.test` | `eikonal.eclector.reader.test` | 改（跟随同名系统） |
| `eclector.readtable` | `eikonal.eclector.readtable` | 改（跟随同名系统） |
| `eclector.readtable.simple` | `eikonal.eclector.readtable.simple` | 改（跟随同名系统） |
| `eclector.readtable.simple.test` | `eikonal.eclector.readtable.simple.test` | 改（跟随同名系统） |
| `eclector.readtable.test` | `eikonal.eclector.readtable.test` | 改（跟随同名系统） |
| `eclector.syntax-extensions.extended-package-prefix` | `eikonal.eclector.syntax.extensions.extended.package.prefix` | 改（跟随同名系统） |
| `eclector.syntax-extensions.extended-package-prefix.test` | `eikonal.eclector.syntax.extensions.extended.package.prefix.test` | 改（跟随同名系统） |
| `eclector.syntax-extensions.s-expression-comment` | `eikonal.eclector.syntax.extensions.s.expression.comment` | 改（跟随同名系统） |
| `eclector.syntax-extensions.s-expression-comment.test` | `eikonal.eclector.syntax.extensions.s.expression.comment.test` | 改（跟随同名系统） |
| `eclector.syntax-extensions.test` | `eikonal.eclector.syntax.extensions.test` | 改（跟随同名系统） |
| `eclector.test` | `eikonal.eclector.test` | 改（跟随同名系统） |
| `eclector.tools.read-changes` | `eikonal.eclector.tools.read.changes` | 改（跟随同名系统） |
| `eclector.tools.release` | `eikonal.eclector.tools.release` | 改（跟随同名系统） |
| `eclector.tools.write-changelog` | `eikonal.eclector.tools.write.changelog` | 改（跟随同名系统） |
| `eclector.tools.write-news` | `eikonal.eclector.tools.write.news` | 改（跟随同名系统） |
| `esclados-buffer` | `eikonal.esclados.buffer` | 改（跟随同名系统） |
| `esclados-command-parser` | `eikonal.esclados.command.parser` | 改（跟随同名系统） |
| `esclados-command-processor` | `eikonal.esclados.command.processor` | 改（跟随同名系统） |
| `esclados-command-table-manipulation` | `eikonal.esclados.command.table.manipulation` | 改（跟随同名系统） |
| `esclados-event-handling` | `eikonal.esclados.event.handling` | 改（跟随同名系统） |
| `esclados-example` | `eikonal.esclados.example` | 改（跟随同名系统） |
| `esclados-frame` | `eikonal.esclados.frame` | 改（跟随同名系统） |
| `esclados-help` | `eikonal.esclados.help` | 改（跟随同名系统） |
| `esclados-info-pane` | `eikonal.esclados.info.pane` | 改（跟随同名系统） |
| `esclados-io` | `eikonal.esclados.io` | 改（跟随同名系统） |
| `esclados-keyboard-macros` | `eikonal.esclados.keyboard.macros` | 改（跟随同名系统） |
| `esclados-minibuffer` | `eikonal.esclados.minibuffer` | 改（跟随同名系统） |
| `esclados-pane` | `eikonal.esclados.pane` | 改（跟随同名系统） |
| `esclados-standard-key-bindings` | `eikonal.esclados.standard.key.bindings` | 改（跟随同名系统） |
| `esclados-top-level` | `eikonal.esclados.top.level` | 改（跟随同名系统） |
| `esclados-utils` | `eikonal.esclados.utils` | 改（跟随同名系统） |
| `incrementalist` | `eikonal.incrementalist` | 改（跟随同名系统） |
| `incrementalist.debug` | `eikonal.incrementalist.debug` | 改（跟随同名系统） |
| `incrementalist.dependencies` | `eikonal.incrementalist.dependencies` | 改（跟随同名系统） |
| `incrementalist.test` | `eikonal.incrementalist.test` | 改（跟随同名系统） |
| `incrementalist.test.test-package` | `eikonal.incrementalist.test.test.package` | 改（跟随同名系统） |
| `incrementalist.tools.read-changes` | `eikonal.incrementalist.tools.read.changes` | 改（跟随同名系统） |
| `incrementalist.tools.release` | `eikonal.incrementalist.tools.release` | 改（跟随同名系统） |
| `incrementalist.tools.texinfo` | `eikonal.incrementalist.tools.texinfo` | 改（跟随同名系统） |
| `incrementalist.tools.write-changelog` | `eikonal.incrementalist.tools.write.changelog` | 改（跟随同名系统） |
| `incrementalist.tools.write-news` | `eikonal.incrementalist.tools.write.news` | 改（跟随同名系统） |
| `mcclim-font` | `eikonal.mcclim.font` | 改（跟随同名系统） |
| `mcclim-raster-image` | `eikonal.mcclim.raster.image` | 改（跟随同名系统） |
| `mcclim-raster-image.test` | `eikonal.mcclim.raster.image.test` | 改（跟随同名系统） |
| `mcclim-render` | `eikonal.mcclim.render` | 改（跟随同名系统） |
| `mcclim-sdl2` | `eikonal.mcclim.sdl2` | 改（跟随同名系统） |
| `mcclim-truetype` | `eikonal.mcclim.truetype` | 改（跟随同名系统） |
| `my-first-app` | `eikonal.my.first.app` | 改（加前缀） |
| `print-tree.examples.asdf` | `eikonal.print.tree.examples.asdf` | 改（加前缀） |
| `print-tree.examples.minimal` | `eikonal.print.tree.examples.minimal` | 改（加前缀） |
| `sdl2` | `eikonal.sdl2` | 改（跟随同名系统） |
| `sdl2-examples` | `eikonal.sdl2.examples` | 改（跟随同名系统） |
| `sdl2-ffi` | `eikonal.sdl2.ffi` | 改（跟随同名系统） |
| `sdl2-ffi.accessors` | `eikonal.sdl2.ffi.accessors` | 改（跟随同名系统） |
| `sdl2-ffi.functions` | `eikonal.sdl2.ffi.functions` | 改（跟随同名系统） |
| `second-climacs-base` | `eikonal.base` | 改（跟随同名系统） |
| `second-climacs-buffer-compilation` | `eikonal.buffer.compilation` | 改（跟随同名系统） |
| `second-climacs-clim-base` | `eikonal.clim.base` | 改（跟随同名系统） |
| `second-climacs-clim-view-common-lisp` | `eikonal.clim.view.common.lisp` | 改（跟随同名系统） |
| `second-climacs-clim-view-fundamental` | `eikonal.clim.view.fundamental` | 改（跟随同名系统） |
| `second-climacs-command` | `eikonal.command` | 改（跟随同名系统） |
| `second-climacs-math` | `eikonal.math` | 改（跟随同名系统） |
| `second-climacs-rich-text` | `eikonal.rich.text` | 改（跟随同名系统） |
| `second-climacs-syntax-common-lisp` | `eikonal.syntax.common.lisp` | 改（跟随同名系统） |
| `second-climacs-syntax-fundamental` | `eikonal.syntax.fundamental` | 改（跟随同名系统） |
| `spell` | `eikonal.spell` | 改（跟随同名系统） |
| `spell.test` | `eikonal.spell.test` | 改（跟随同名系统） |
| `spell.tools.generate-documentation` | `eikonal.spell.tools.generate.documentation` | 改（跟随同名系统） |
| `spell.tools.read-changes` | `eikonal.spell.tools.read.changes` | 改（跟随同名系统） |
| `spell.tools.texinfo` | `eikonal.spell.tools.texinfo` | 改（跟随同名系统） |
| `spell.tools.write-changelog` | `eikonal.spell.tools.write.changelog` | 改（跟随同名系统） |
| `spell.tools.write-news` | `eikonal.spell.tools.write.news` | 改（跟随同名系统） |
| `stealth-mixin` | `eikonal.stealth-mixin` | 改（跟随同名系统） |
| `text.editing` | `eikonal.text.editing` | 改（跟随同名系统） |
| `text.editing.expression` | `eikonal.text.editing.expression` | 改（跟随同名系统） |
| `text.editing.expression.test` | `eikonal.text.editing.expression.test` | 改（跟随同名系统） |
| `text.editing.generate-documentation` | `eikonal.text.editing.generate.documentation` | 改（跟随同名系统） |
| `text.editing.search` | `eikonal.text.editing.search` | 改（跟随同名系统） |
| `text.editing.search.test` | `eikonal.text.editing.search.test` | 改（跟随同名系统） |
| `text.editing.test` | `eikonal.text.editing.test` | 改（跟随同名系统） |
| `trucler` | `eikonal.trucler` | 改（跟随同名系统） |
| `trucler-native` | `eikonal.trucler.native` | 改（跟随同名系统） |
| `trucler-native-ccl` | `eikonal.trucler.native.ccl` | 改（跟随同名系统） |
| `trucler-native-sbcl` | `eikonal.trucler.native.sbcl` | 改（跟随同名系统） |
| `trucler-native-test` | `eikonal.trucler.native.test` | 改（跟随同名系统） |
| `trucler-reference` | `eikonal.trucler.reference` | 改（跟随同名系统） |
| `typesetting` | `eikonal.typesetting` | 改（跟随同名系统） |
| `typesetting-tests` | `eikonal.typesetting.tests` | 改（跟随同名系统） |
| `utilities.print-items` | `eikonal.utilities.print-items` | 改（跟随同名系统） |
| `utilities.print-items.test` | `eikonal.utilities.print-items.test` | 改（跟随同名系统） |
| `utilities.print-tree` | `eikonal.utilities.print-tree` | 改（跟随同名系统） |
| `utilities.print-tree.test` | `eikonal.utilities.print-tree.test` | 改（跟随同名系统） |

## 4. 执行顺序（每一步都单独可验证）

1. 建目录、搬文件、合并 git（一个 eikonal 仓库）。
2. 改**系统名**（.asd 里的 defsystem + 所有 :depends-on），验证 `(asdf:load-system "eikonal")`。
3. 改**我们自己的包名**（second-climacs-* → eikonal.*），验证整个构建。
4. 视确认结果决定是否改第三方/标准包名。
5. 统一代码风格（书面规范 + 检查脚本）。
6. 修文档、run.lisp、dev 工具链里的路径，跑一遍应用与审计。

> 每一步做完都提交一次，任何一步出问题都能单独回退 ✓。
