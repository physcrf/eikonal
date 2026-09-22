# eikonal 改名映射表

由 `tools/make-migration.py` 依据 `inventory.txt` 生成。**这份表是改名脚本的唯一依据** ✓。

## 1. 目录

| 现在 | 去处 |
| --- | --- |
| `Second-Climacs` | `eikonal/（就是项目根，代码直接铺在下面）` |
| `McCLIM` | `eikonal/mcclim/` |
| `cl-sdl2` | `eikonal/sdl2/` |
| `esclados` | `eikonal/esclados/` |
| `cluffer` | `eikonal/cluffer/` |
| `cluffer-emacs-compatibility` | `eikonal/cluffer-emacs-compatibility/` |
| `concrete-syntax-tree` | `eikonal/concrete-syntax-tree/` |
| `eclector` | `eikonal/eclector/` |
| `incrementalist` | `eikonal/incrementalist/` |
| `spell` | `eikonal/spell/` |
| `stealth-mixin` | `eikonal/stealth-mixin/` |
| `text.editing` | `eikonal/text-editing/` |
| `trucler` | `eikonal/trucler/` |
| `typesetting` | `eikonal/typesetting/` |
| `utilities.print-items` | `eikonal/utilities-print-items/` |
| `utilities.print-tree` | `eikonal/utilities-print-tree/` |
| `bitfield-20211230-git` | `eikonal/bitfield/` |
| `clouseau-stub` | `eikonal/clouseau-stub/` |
| `TeXmacs` | `eikonal/TeXmacs/（只作参考实现，不改名）` |

## 2. 系统名

| 现在 | 改成 |
| --- | --- |
| `CLIM-spec` | `CLIM-spec` |
| `eikonal.base` | `eikonal.base` |
| `eikonal.bitfield` | `eikonal.bitfield` |
| `eikonal.buffer.compilation` | `eikonal.buffer.compilation` |
| `eikonal.clim` | `eikonal.clim` |
| `eikonal.clim.base` | `eikonal.clim.base` |
| `eikonal.clim.common.lisp.view` | `eikonal.clim.common.lisp.view` |
| `eikonal.clim.core` | `eikonal.clim.core` |
| `eikonal.clim.core/frames` | `eikonal.clim.core/frames` |
| `eikonal.clim.core/silex` | `eikonal.clim.core/silex` |
| `eikonal.clim.core/streams` | `eikonal.clim.core/streams` |
| `eikonal.clim.core/system` | `eikonal.clim.core/system` |
| `eikonal.clim.examples` | `eikonal.clim.examples` |
| `eikonal.clim.examples/superapp` | `eikonal.clim.examples/superapp` |
| `eikonal.clim.fundamental.view` | `eikonal.clim.fundamental.view` |
| `eikonal.clim.lisp` | `eikonal.clim.lisp` |
| `eikonal.clouseau` | `eikonal.clouseau` |
| `eikonal.cluffer` | `eikonal.cluffer` |
| `eikonal.cluffer-emacs-compatibility` | `eikonal.cluffer-emacs-compatibility` |
| `eikonal.cluffer.base` | `eikonal.cluffer.base` |
| `eikonal.cluffer.simple.buffer` | `eikonal.cluffer.simple.buffer` |
| `eikonal.cluffer.simple.line` | `eikonal.cluffer.simple.line` |
| `eikonal.cluffer.standard.buffer` | `eikonal.cluffer.standard.buffer` |
| `eikonal.cluffer.standard.line` | `eikonal.cluffer.standard.line` |
| `eikonal.cluffer.test` | `eikonal.cluffer.test` |
| `eikonal.command` | `eikonal.command` |
| `eikonal.concrete-syntax-tree` | `eikonal.concrete-syntax-tree` |
| `eikonal.concrete-syntax-tree.destructuring` | `eikonal.concrete-syntax-tree.destructuring` |
| `eikonal.concrete-syntax-tree.lambda.list` | `eikonal.concrete-syntax-tree.lambda.list` |
| `eikonal.concrete-syntax-tree.lambda.list/test` | `eikonal.concrete-syntax-tree.lambda.list/test` |
| `eikonal.concrete-syntax-tree.source.info` | `eikonal.concrete-syntax-tree.source.info` |
| `eikonal.concrete-syntax-tree/test` | `eikonal.concrete-syntax-tree/test` |
| `eikonal.eclector` | `eikonal.eclector` |
| `eikonal.eclector.concrete.syntax.tree` | `eikonal.eclector.concrete.syntax.tree` |
| `eikonal.eclector.concrete.syntax.tree/test` | `eikonal.eclector.concrete.syntax.tree/test` |
| `eikonal.eclector.syntax.extensions` | `eikonal.eclector.syntax.extensions` |
| `eikonal.eclector.syntax.extensions/test` | `eikonal.eclector.syntax.extensions/test` |
| `eikonal.eclector/test` | `eikonal.eclector/test` |
| `eikonal.esclados` | `eikonal.esclados` |
| `eikonal.esclados.buffer` | `eikonal.esclados.buffer` |
| `eikonal.esclados.command.parser` | `eikonal.esclados.command.parser` |
| `eikonal.esclados.command.processing` | `eikonal.esclados.command.processing` |
| `eikonal.esclados.command.table.manipulation` | `eikonal.esclados.command.table.manipulation` |
| `eikonal.esclados.event.handling` | `eikonal.esclados.event.handling` |
| `eikonal.esclados.example` | `eikonal.esclados.example` |
| `eikonal.esclados.frame` | `eikonal.esclados.frame` |
| `eikonal.esclados.help` | `eikonal.esclados.help` |
| `eikonal.esclados.info.pane` | `eikonal.esclados.info.pane` |
| `eikonal.esclados.io` | `eikonal.esclados.io` |
| `eikonal.esclados.keyboard.macros` | `eikonal.esclados.keyboard.macros` |
| `eikonal.esclados.minibuffer` | `eikonal.esclados.minibuffer` |
| `eikonal.esclados.pane` | `eikonal.esclados.pane` |
| `eikonal.esclados.standard.key.bindings` | `eikonal.esclados.standard.key.bindings` |
| `eikonal.esclados.top.level` | `eikonal.esclados.top.level` |
| `eikonal.esclados.utilities` | `eikonal.esclados.utilities` |
| `eikonal.extensions` | `eikonal.extensions` |
| `eikonal.incrementalist` | `eikonal.incrementalist` |
| `eikonal.incrementalist/test` | `eikonal.incrementalist/test` |
| `eikonal.math` | `eikonal.math` |
| `eikonal.mcclim` | `eikonal.mcclim` |
| `eikonal.mcclim.bitmaps` | `eikonal.mcclim.bitmaps` |
| `eikonal.mcclim.fonts` | `eikonal.mcclim.fonts` |
| `eikonal.mcclim.fonts/truetype` | `eikonal.mcclim.fonts/truetype` |
| `eikonal.mcclim.layouts` | `eikonal.mcclim.layouts` |
| `eikonal.mcclim.layouts/tab` | `eikonal.mcclim.layouts/tab` |
| `eikonal.mcclim.null` | `eikonal.mcclim.null` |
| `eikonal.mcclim.raster.image` | `eikonal.mcclim.raster.image` |
| `eikonal.mcclim.raster.image/test` | `eikonal.mcclim.raster.image/test` |
| `eikonal.mcclim.render` | `eikonal.mcclim.render` |
| `eikonal.mcclim.sdl2` | `eikonal.mcclim.sdl2` |
| `eikonal.mcclim.sdl2/base` | `eikonal.mcclim.sdl2/base` |
| `eikonal.mcclim.sdl2/fast` | `eikonal.mcclim.sdl2/fast` |
| `eikonal.mcclim.sdl2/full` | `eikonal.mcclim.sdl2/full` |
| `eikonal.mcclim.sdl2/slow` | `eikonal.mcclim.sdl2/slow` |
| `eikonal.mcclim.sdl2/staging` | `eikonal.mcclim.sdl2/staging` |
| `eikonal.mcclim.sdl2/test` | `eikonal.mcclim.sdl2/test` |
| `eikonal.mcclim/extensions` | `eikonal.mcclim/extensions` |
| `eikonal.mcclim/looks` | `eikonal.mcclim/looks` |
| `eikonal.mcclim/test` | `eikonal.mcclim/test` |
| `eikonal.mcclim/test.util` | `eikonal.mcclim/test.util` |
| `eikonal.rich.text` | `eikonal.rich.text` |
| `eikonal.sdl2` | `eikonal.sdl2` |
| `eikonal.sdl2/examples` | `eikonal.sdl2/examples` |
| `eikonal.silex` | `eikonal.silex` |
| `eikonal.silex/geometry` | `eikonal.silex/geometry` |
| `eikonal.silex/graphics` | `eikonal.silex/graphics` |
| `eikonal.silex/system` | `eikonal.silex/system` |
| `eikonal.silex/tests` | `eikonal.silex/tests` |
| `eikonal.silex/windowing` | `eikonal.silex/windowing` |
| `eikonal.spell` | `eikonal.spell` |
| `eikonal.spell/simple` | `eikonal.spell/simple` |
| `eikonal.spell/test` | `eikonal.spell/test` |
| `eikonal.stealth-mixin` | `eikonal.stealth-mixin` |
| `eikonal.syntax.common.lisp` | `eikonal.syntax.common.lisp` |
| `eikonal.syntax.common.lisp.indentation` | `eikonal.syntax.common.lisp.indentation` |
| `eikonal.syntax.fundamental` | `eikonal.syntax.fundamental` |
| `eikonal.text.editing` | `eikonal.text.editing` |
| `eikonal.text.editing/test` | `eikonal.text.editing/test` |
| `eikonal.trucler` | `eikonal.trucler` |
| `eikonal.trucler.base` | `eikonal.trucler.base` |
| `eikonal.trucler.native` | `eikonal.trucler.native` |
| `eikonal.trucler.native.test` | `eikonal.trucler.native.test` |
| `eikonal.trucler.reference` | `eikonal.trucler.reference` |
| `eikonal.typesetting` | `eikonal.typesetting` |
| `eikonal.typesetting/tests` | `eikonal.typesetting/tests` |
| `eikonal.utilities.print-items` | `eikonal.utilities.print-items` |
| `eikonal.utilities.print-items/test` | `eikonal.utilities.print-items/test` |
| `eikonal.utilities.print-tree` | `eikonal.utilities.print-tree` |
| `eikonal.utilities.print-tree/test` | `eikonal.utilities.print-tree/test` |

## 3. 包名

| 现在 | 处置 |
| --- | --- |
| `EIKONAL.APP` | `eikonal.app` | 已是新名 |
| `EIKONAL.CLIM.DEMO.ACCEPTING.VALUES` | `eikonal.clim.demo.accepting.values` | 已是新名 |
| `EIKONAL.CLIM.DEMO.ANIMATION.PULSE` | `eikonal.clim.demo.animation.pulse` | 已是新名 |
| `EIKONAL.CLIM.DEMO.AV.TEST` | `eikonal.clim.demo.av.test` | 已是新名 |
| `EIKONAL.CLIM.DEMO.BORDERS.AND.OUTLINES` | `eikonal.clim.demo.borders.and.outlines` | 已是新名 |
| `EIKONAL.CLIM.DEMO.CONCURRENT.DRAW` | `eikonal.clim.demo.concurrent.draw` | 已是新名 |
| `EIKONAL.CLIM.DEMO.CONCURRENT.GRID` | `eikonal.clim.demo.concurrent.grid` | 已是新名 |
| `EIKONAL.CLIM.DEMO.CONCURRENT.TEXT` | `eikonal.clim.demo.concurrent.text` | 已是新名 |
| `EIKONAL.CLIM.DEMO.DINGUS` | `eikonal.clim.demo.dingus` | 已是新名 |
| `EIKONAL.CLIM.DEMO.DRAW.TEXT.TEST` | `eikonal.clim.demo.draw.text.test` | 已是新名 |
| `EIKONAL.CLIM.DEMO.DRAWING.TESTS` | `eikonal.clim.demo.drawing.tests` | 已是新名 |
| `EIKONAL.CLIM.DEMO.INDIRECT.GESTURES` | `eikonal.clim.demo.indirect.gestures` | 已是新名 |
| `EIKONAL.CLIM.DEMO.SEOS.BASELINE` | `eikonal.clim.demo.seos.baseline` | 已是新名 |
| `EIKONAL.CLIM.DEMO.SEOS.WRFG` | `eikonal.clim.demo.seos.wrfg` | 已是新名 |
| `EIKONAL.CLIM.DEMO.TABLES.WITH.BORDERS` | `eikonal.clim.demo.tables.with.borders` | 已是新名 |
| `EIKONAL.CLIM.DEMO.TIMER.GESTURES` | `eikonal.clim.demo.timer.gestures` | 已是新名 |
| `EIKONAL.CLIM.DEMO.TWO.PROMPTS` | `eikonal.clim.demo.two.prompts` | 已是新名 |
| `EIKONAL.CLIM.DEMO.UNIQUE.ID.TEST` | `eikonal.clim.demo.unique.id.test` | 已是新名 |
| `EIKONAL.CLIM.SYS` | `eikonal.clim.sys` | 已是新名 |
| `EIKONAL.CLIM.SYS/DYNAMIC.VARS` | `eikonal.clim.sys/dynamic.vars` | 已是新名 |
| `EIKONAL.CLIM.TESTS` | `eikonal.clim.tests` | 已是新名 |
| `EIKONAL.CLUFFER.CLIM` | `eikonal.cluffer.clim` | 已是新名 |
| `EIKONAL.MCCLIM.NULL` | `eikonal.mcclim.null` | 已是新名 |
| `EIKONAL.SILEX/TESTS` | `eikonal.silex/tests` | 已是新名 |
| `eikonal.app` | `eikonal.app` | 已是新名 |
| `eikonal.base` | `eikonal.base` | 已是新名 |
| `eikonal.bitfield` | `eikonal.bitfield` | 已是新名 |
| `eikonal.buffer.compilation` | `eikonal.buffer.compilation` | 已是新名 |
| `eikonal.clim` | `eikonal.clim` | 已是新名 |
| `eikonal.clim.backend` | `eikonal.clim.backend` | 已是新名 |
| `eikonal.clim.base` | `eikonal.clim.base` | 已是新名 |
| `eikonal.clim.demo` | `eikonal.clim.demo` | 已是新名 |
| `eikonal.clim.demo.address.book` | `eikonal.clim.demo.address.book` | 已是新名 |
| `eikonal.clim.demo.app` | `eikonal.clim.demo.app` | 已是新名 |
| `eikonal.clim.demo.calculator` | `eikonal.clim.demo.calculator` | 已是新名 |
| `eikonal.clim.demo.checkers` | `eikonal.clim.demo.checkers` | 已是新名 |
| `eikonal.clim.demo.clim.fig` | `eikonal.clim.demo.clim.fig` | 已是新名 |
| `eikonal.clim.demo.colorslider` | `eikonal.clim.demo.colorslider` | 已是新名 |
| `eikonal.clim.demo.coord.swizzling` | `eikonal.clim.demo.coord.swizzling` | 已是新名 |
| `eikonal.clim.demo.drag.and.drop.example` | `eikonal.clim.demo.drag.and.drop.example` | 已是新名 |
| `eikonal.clim.demo.execute.frame.command` | `eikonal.clim.demo.execute.frame.command` | 已是新名 |
| `eikonal.clim.demo.file.manager` | `eikonal.clim.demo.file.manager` | 已是新名 |
| `eikonal.clim.demo.graph.formatting.test` | `eikonal.clim.demo.graph.formatting.test` | 已是新名 |
| `eikonal.clim.demo.hierarchy` | `eikonal.clim.demo.hierarchy` | 已是新名 |
| `eikonal.clim.demo.image.transform.demo` | `eikonal.clim.demo.image.transform.demo` | 已是新名 |
| `eikonal.clim.demo.menu.test` | `eikonal.clim.demo.menu.test` | 已是新名 |
| `eikonal.clim.demo.misc` | `eikonal.clim.demo.misc` | 已是新名 |
| `eikonal.clim.demo.modifier.demo` | `eikonal.clim.demo.modifier.demo` | 已是新名 |
| `eikonal.clim.demo.names.and.icons` | `eikonal.clim.demo.names.and.icons` | 已是新名 |
| `eikonal.clim.demo.nested.clipping` | `eikonal.clim.demo.nested.clipping` | 已是新名 |
| `eikonal.clim.demo.output.record.example.1` | `eikonal.clim.demo.output.record.example.1` | 已是新名 |
| `eikonal.clim.demo.patterns` | `eikonal.clim.demo.patterns` | 已是新名 |
| `eikonal.clim.demo.pixmaps` | `eikonal.clim.demo.pixmaps` | 已是新名 |
| `eikonal.clim.demo.presentation.translators.test` | `eikonal.clim.demo.presentation.translators.test` | 已是新名 |
| `eikonal.clim.demo.reinitialize.frame` | `eikonal.clim.demo.reinitialize.frame` | 已是新名 |
| `eikonal.clim.demo.sheet.geometry` | `eikonal.clim.demo.sheet.geometry` | 已是新名 |
| `eikonal.clim.demo.slider.test` | `eikonal.clim.demo.slider.test` | 已是新名 |
| `eikonal.clim.demo.stopwatch` | `eikonal.clim.demo.stopwatch` | 已是新名 |
| `eikonal.clim.demo.tabdemo` | `eikonal.clim.demo.tabdemo` | 已是新名 |
| `eikonal.clim.demo.text.gadgets` | `eikonal.clim.demo.text.gadgets` | 已是新名 |
| `eikonal.clim.demo.town.example` | `eikonal.clim.demo.town.example` | 已是新名 |
| `eikonal.clim.demo.transformations.test` | `eikonal.clim.demo.transformations.test` | 已是新名 |
| `eikonal.clim.demo.views.example` | `eikonal.clim.demo.views.example` | 已是新名 |
| `eikonal.clim.extensions` | `eikonal.clim.extensions` | 已是新名 |
| `eikonal.clim.internals` | `eikonal.clim.internals` | 已是新名 |
| `eikonal.clim.lisp` | `eikonal.clim.lisp` | 已是新名 |
| `eikonal.clim.lisp.patch` | `eikonal.clim.lisp.patch` | 已是新名 |
| `eikonal.clim.simple.editor.record` | `eikonal.clim.simple.editor.record` | 已是新名 |
| `eikonal.clim.simple.editor.record.test` | `eikonal.clim.simple.editor.record.test` | 已是新名 |
| `eikonal.clim.sys` | `eikonal.clim.sys` | 已是新名 |
| `eikonal.clim.tab.layout` | `eikonal.clim.tab.layout` | 已是新名 |
| `eikonal.clim.test.util` | `eikonal.clim.test.util` | 已是新名 |
| `eikonal.clim.user` | `eikonal.clim.user` | 已是新名 |
| `eikonal.clim.view.common.lisp` | `eikonal.clim.view.common.lisp` | 已是新名 |
| `eikonal.clim.view.fundamental` | `eikonal.clim.view.fundamental` | 已是新名 |
| `eikonal.clouseau` | `eikonal.clouseau` | 已是新名 |
| `eikonal.cluffer` | `eikonal.cluffer` | 已是新名 |
| `eikonal.cluffer.base` | `eikonal.cluffer.base` | 已是新名 |
| `eikonal.cluffer.emacs` | `eikonal.cluffer.emacs` | 已是新名 |
| `eikonal.cluffer.internal` | `eikonal.cluffer.internal` | 已是新名 |
| `eikonal.cluffer.simple.buffer` | `eikonal.cluffer.simple.buffer` | 已是新名 |
| `eikonal.cluffer.simple.line` | `eikonal.cluffer.simple.line` | 已是新名 |
| `eikonal.cluffer.standard.buffer` | `eikonal.cluffer.standard.buffer` | 已是新名 |
| `eikonal.cluffer.standard.line` | `eikonal.cluffer.standard.line` | 已是新名 |
| `eikonal.cluffer.test` | `eikonal.cluffer.test` | 已是新名 |
| `eikonal.command` | `eikonal.command` | 已是新名 |
| `eikonal.concrete-syntax-tree` | `eikonal.concrete-syntax-tree` | 已是新名 |
| `eikonal.concrete-syntax-tree.lambda.list.test` | `eikonal.concrete-syntax-tree.lambda.list.test` | 已是新名 |
| `eikonal.concrete-syntax-tree.source.info` | `eikonal.concrete-syntax-tree.source.info` | 已是新名 |
| `eikonal.concrete-syntax-tree.test` | `eikonal.concrete-syntax-tree.test` | 已是新名 |
| `eikonal.concrete-syntax-tree.tools.read.changes` | `eikonal.concrete-syntax-tree.tools.read.changes` | 已是新名 |
| `eikonal.concrete-syntax-tree.tools.release` | `eikonal.concrete-syntax-tree.tools.release` | 已是新名 |
| `eikonal.concrete-syntax-tree.tools.texinfo` | `eikonal.concrete-syntax-tree.tools.texinfo` | 已是新名 |
| `eikonal.concrete-syntax-tree.tools.write.changelog` | `eikonal.concrete-syntax-tree.tools.write.changelog` | 已是新名 |
| `eikonal.concrete-syntax-tree.tools.write.news` | `eikonal.concrete-syntax-tree.tools.write.news` | 已是新名 |
| `eikonal.eclector.base` | `eikonal.eclector.base` | 已是新名 |
| `eikonal.eclector.concrete.syntax.tree` | `eikonal.eclector.concrete.syntax.tree` | 已是新名 |
| `eikonal.eclector.concrete.syntax.tree.test` | `eikonal.eclector.concrete.syntax.tree.test` | 已是新名 |
| `eikonal.eclector.parse.result` | `eikonal.eclector.parse.result` | 已是新名 |
| `eikonal.eclector.parse.result.test` | `eikonal.eclector.parse.result.test` | 已是新名 |
| `eikonal.eclector.reader` | `eikonal.eclector.reader` | 已是新名 |
| `eikonal.eclector.reader.test` | `eikonal.eclector.reader.test` | 已是新名 |
| `eikonal.eclector.readtable` | `eikonal.eclector.readtable` | 已是新名 |
| `eikonal.eclector.readtable.simple` | `eikonal.eclector.readtable.simple` | 已是新名 |
| `eikonal.eclector.readtable.simple.test` | `eikonal.eclector.readtable.simple.test` | 已是新名 |
| `eikonal.eclector.readtable.test` | `eikonal.eclector.readtable.test` | 已是新名 |
| `eikonal.eclector.syntax.extensions.extended.package.prefix` | `eikonal.eclector.syntax.extensions.extended.package.prefix` | 已是新名 |
| `eikonal.eclector.syntax.extensions.extended.package.prefix.test` | `eikonal.eclector.syntax.extensions.extended.package.prefix.test` | 已是新名 |
| `eikonal.eclector.syntax.extensions.s.expression.comment` | `eikonal.eclector.syntax.extensions.s.expression.comment` | 已是新名 |
| `eikonal.eclector.syntax.extensions.s.expression.comment.test` | `eikonal.eclector.syntax.extensions.s.expression.comment.test` | 已是新名 |
| `eikonal.eclector.syntax.extensions.test` | `eikonal.eclector.syntax.extensions.test` | 已是新名 |
| `eikonal.eclector.test` | `eikonal.eclector.test` | 已是新名 |
| `eikonal.eclector.tools.read.changes` | `eikonal.eclector.tools.read.changes` | 已是新名 |
| `eikonal.eclector.tools.release` | `eikonal.eclector.tools.release` | 已是新名 |
| `eikonal.eclector.tools.write.changelog` | `eikonal.eclector.tools.write.changelog` | 已是新名 |
| `eikonal.eclector.tools.write.news` | `eikonal.eclector.tools.write.news` | 已是新名 |
| `eikonal.esclados.buffer` | `eikonal.esclados.buffer` | 已是新名 |
| `eikonal.esclados.command.parser` | `eikonal.esclados.command.parser` | 已是新名 |
| `eikonal.esclados.command.processor` | `eikonal.esclados.command.processor` | 已是新名 |
| `eikonal.esclados.command.table.manipulation` | `eikonal.esclados.command.table.manipulation` | 已是新名 |
| `eikonal.esclados.event.handling` | `eikonal.esclados.event.handling` | 已是新名 |
| `eikonal.esclados.example` | `eikonal.esclados.example` | 已是新名 |
| `eikonal.esclados.frame` | `eikonal.esclados.frame` | 已是新名 |
| `eikonal.esclados.help` | `eikonal.esclados.help` | 已是新名 |
| `eikonal.esclados.info.pane` | `eikonal.esclados.info.pane` | 已是新名 |
| `eikonal.esclados.io` | `eikonal.esclados.io` | 已是新名 |
| `eikonal.esclados.keyboard.macros` | `eikonal.esclados.keyboard.macros` | 已是新名 |
| `eikonal.esclados.minibuffer` | `eikonal.esclados.minibuffer` | 已是新名 |
| `eikonal.esclados.pane` | `eikonal.esclados.pane` | 已是新名 |
| `eikonal.esclados.standard.key.bindings` | `eikonal.esclados.standard.key.bindings` | 已是新名 |
| `eikonal.esclados.top.level` | `eikonal.esclados.top.level` | 已是新名 |
| `eikonal.esclados.utils` | `eikonal.esclados.utils` | 已是新名 |
| `eikonal.incrementalist` | `eikonal.incrementalist` | 已是新名 |
| `eikonal.incrementalist.debug` | `eikonal.incrementalist.debug` | 已是新名 |
| `eikonal.incrementalist.dependencies` | `eikonal.incrementalist.dependencies` | 已是新名 |
| `eikonal.incrementalist.test` | `eikonal.incrementalist.test` | 已是新名 |
| `eikonal.incrementalist.test.test.package` | `eikonal.incrementalist.test.test.package` | 已是新名 |
| `eikonal.incrementalist.tools.read.changes` | `eikonal.incrementalist.tools.read.changes` | 已是新名 |
| `eikonal.incrementalist.tools.release` | `eikonal.incrementalist.tools.release` | 已是新名 |
| `eikonal.incrementalist.tools.texinfo` | `eikonal.incrementalist.tools.texinfo` | 已是新名 |
| `eikonal.incrementalist.tools.write.changelog` | `eikonal.incrementalist.tools.write.changelog` | 已是新名 |
| `eikonal.incrementalist.tools.write.news` | `eikonal.incrementalist.tools.write.news` | 已是新名 |
| `eikonal.math` | `eikonal.math` | 已是新名 |
| `eikonal.mcclim.font` | `eikonal.mcclim.font` | 已是新名 |
| `eikonal.mcclim.raster.image` | `eikonal.mcclim.raster.image` | 已是新名 |
| `eikonal.mcclim.raster.image.test` | `eikonal.mcclim.raster.image.test` | 已是新名 |
| `eikonal.mcclim.render` | `eikonal.mcclim.render` | 已是新名 |
| `eikonal.mcclim.sdl2` | `eikonal.mcclim.sdl2` | 已是新名 |
| `eikonal.mcclim.truetype` | `eikonal.mcclim.truetype` | 已是新名 |
| `eikonal.my.first.app` | `eikonal.my.first.app` | 已是新名 |
| `eikonal.print.tree.examples.asdf` | `eikonal.print.tree.examples.asdf` | 已是新名 |
| `eikonal.print.tree.examples.minimal` | `eikonal.print.tree.examples.minimal` | 已是新名 |
| `eikonal.rich.text` | `eikonal.rich.text` | 已是新名 |
| `eikonal.sdl2` | `eikonal.sdl2` | 已是新名 |
| `eikonal.sdl2.examples` | `eikonal.sdl2.examples` | 已是新名 |
| `eikonal.sdl2.ffi` | `eikonal.sdl2.ffi` | 已是新名 |
| `eikonal.sdl2.ffi.accessors` | `eikonal.sdl2.ffi.accessors` | 已是新名 |
| `eikonal.sdl2.ffi.functions` | `eikonal.sdl2.ffi.functions` | 已是新名 |
| `eikonal.spell` | `eikonal.spell` | 已是新名 |
| `eikonal.spell.test` | `eikonal.spell.test` | 已是新名 |
| `eikonal.spell.tools.generate.documentation` | `eikonal.spell.tools.generate.documentation` | 已是新名 |
| `eikonal.spell.tools.read.changes` | `eikonal.spell.tools.read.changes` | 已是新名 |
| `eikonal.spell.tools.texinfo` | `eikonal.spell.tools.texinfo` | 已是新名 |
| `eikonal.spell.tools.write.changelog` | `eikonal.spell.tools.write.changelog` | 已是新名 |
| `eikonal.spell.tools.write.news` | `eikonal.spell.tools.write.news` | 已是新名 |
| `eikonal.stealth-mixin` | `eikonal.stealth-mixin` | 已是新名 |
| `eikonal.syntax.common.lisp` | `eikonal.syntax.common.lisp` | 已是新名 |
| `eikonal.syntax.fundamental` | `eikonal.syntax.fundamental` | 已是新名 |
| `eikonal.text.editing` | `eikonal.text.editing` | 已是新名 |
| `eikonal.text.editing.expression` | `eikonal.text.editing.expression` | 已是新名 |
| `eikonal.text.editing.expression.test` | `eikonal.text.editing.expression.test` | 已是新名 |
| `eikonal.text.editing.generate.documentation` | `eikonal.text.editing.generate.documentation` | 已是新名 |
| `eikonal.text.editing.search` | `eikonal.text.editing.search` | 已是新名 |
| `eikonal.text.editing.search.test` | `eikonal.text.editing.search.test` | 已是新名 |
| `eikonal.text.editing.test` | `eikonal.text.editing.test` | 已是新名 |
| `eikonal.trucler` | `eikonal.trucler` | 已是新名 |
| `eikonal.trucler.native` | `eikonal.trucler.native` | 已是新名 |
| `eikonal.trucler.native.ccl` | `eikonal.trucler.native.ccl` | 已是新名 |
| `eikonal.trucler.native.sbcl` | `eikonal.trucler.native.sbcl` | 已是新名 |
| `eikonal.trucler.native.test` | `eikonal.trucler.native.test` | 已是新名 |
| `eikonal.trucler.reference` | `eikonal.trucler.reference` | 已是新名 |
| `eikonal.typesetting` | `eikonal.typesetting` | 已是新名 |
| `eikonal.typesetting.tests` | `eikonal.typesetting.tests` | 已是新名 |
| `eikonal.utilities.print-items` | `eikonal.utilities.print-items` | 已是新名 |
| `eikonal.utilities.print-items.test` | `eikonal.utilities.print-items.test` | 已是新名 |
| `eikonal.utilities.print-tree` | `eikonal.utilities.print-tree` | 已是新名 |
| `eikonal.utilities.print-tree.test` | `eikonal.utilities.print-tree.test` | 已是新名 |

## 4. 执行顺序（每一步都单独可验证）

1. 建目录、搬文件、合并 git（一个 eikonal 仓库）。
2. 改**系统名**（.asd 里的 defsystem + 所有 :depends-on），验证 `(asdf:load-system "eikonal")`。
3. 改**我们自己的包名**（second-climacs-* → eikonal.*），验证整个构建。
4. 视确认结果决定是否改第三方/标准包名。
5. 统一代码风格（书面规范 + 检查脚本）。
6. 修文档、run.lisp、dev 工具链里的路径，跑一遍应用与审计。

> 每一步做完都提交一次，任何一步出问题都能单独回退 ✓。
