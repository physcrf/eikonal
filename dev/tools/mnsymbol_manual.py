"""Manual source-command additions for the MF1 MnSymbol mapping.

The inventory lists the MnSymbol package's glyph commands.  A few commands in
main_v1.tex are spelled differently or are components of a LaTeX macro whose
name is not a glyph command.  These are real eikonal representations of the
source constructs, so they are added explicitly and recorded in the mapping
metadata.  Keys are `family:slot:glyph` as in MF1-mnsymbol-usage.json.
"""
MANUAL_SOURCE_COMMANDS = {
    # MnSymbol.sty implements \cdots through \@cdots/\hdots.
    "MnSymbolC:5:uni22EF": ["\\cdots"],
    # main_v1.tex uses \{ and \}, not \lbrace/\rbrace.
    "MnSymbolE:152:braceleft": ["\\{"],
    "MnSymbolE:157:braceright": ["\\}"],
    # main_v1.tex uses \|, not \Vert.
    "MnSymbolE:89:parallel.alt1": ["\\|"],
    # main_v1.tex uses \sqrt; MnSymbol.sty names the base \sqrtsign.
    "MnSymbolE:186:radical": ["\\sqrt{}"],
    # main_v1.tex writes apostrophes; their eikonal slot is cmsy 48.
    "MnSymbolC:156:minute": ["\\prime"],
    # \Longleftrightarrow in the source expands to these two components.
    "MnSymbolA:8:arrowdblright": ["\\Rightarrow"],
    "MnSymbolA:10:arrowdblleft": ["\\Leftarrow"],
}
