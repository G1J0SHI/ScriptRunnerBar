import Foundation

/// The per-language data for the lexer.
enum LanguageSpecs {
    static func spec(for language: SyntaxChecker.Language) -> LanguageSpec {
        switch language {
        case .zsh, .bash, .sh: shell
        case .python: python
        case .javascript: javascript
        case .swift: swift
        case .ruby: ruby
        case .perl: perl
        case .appleScript: appleScript
        }
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.split(whereSeparator: \.isWhitespace).map(String.init))
    }

    private static func marks(_ text: String) -> [[Unit]] { text.split(separator: " ").map { Array($0.utf16) } }

    private static let shell = LanguageSpec(
        lineComments: marks("#"),
        commentNeedsWordStart: true,
        strings: [
            StringRule("'", escapes: false, multiline: true), StringRule("\"", multiline: true), StringRule("`", multiline: true),
        ],
        keywords: words("""
        if then else elif fi for while until do done case esac in function select time return exit break continue local export
        readonly declare typeset unset shift source alias set trap eval exec cd echo printf read test let
        """),
        sigils: [Unit(UInt8(ascii: "$"))],
        heredocs: true
    )

    private static let python = LanguageSpec(
        lineComments: marks("#"),
        strings: [
            StringRule("\"\"\"", multiline: true), StringRule("'''", multiline: true), StringRule("\""), StringRule("'"),
        ],
        keywords: words("""
        and as assert async await break class continue def del elif else except finally for from global if import in is lambda None
        nonlocal not or pass raise return try while with yield True False self
        """)
    )

    private static let javascript = LanguageSpec(
        lineComments: marks("//"),
        blockOpen: Array("/*".utf16), blockClose: Array("*/".utf16),
        strings: [StringRule("\""), StringRule("'"), StringRule("`", multiline: true)],
        keywords: words("""
        async await break case catch class const continue debugger default delete do else export extends finally for function if import
        in instanceof let new of return static super switch this throw try typeof var void while with yield null undefined true false
        """)
    )

    private static let swift = LanguageSpec(
        lineComments: marks("//"),
        blockOpen: Array("/*".utf16), blockClose: Array("*/".utf16), blocksNest: true,
        strings: [StringRule("\"\"\"", multiline: true), StringRule("\"")],
        keywords: words("""
        actor as associatedtype async await break case catch class continue default defer deinit do else enum extension fallthrough
        false fileprivate final for func guard if import in indirect init inout internal is let nil nonisolated open operator override
        private protocol public repeat rethrows return self Self static struct subscript super switch throw throws true try typealias
        var where while
        """)
    )

    private static let ruby = LanguageSpec(
        lineComments: marks("#"),
        commentNeedsWordStart: true,
        strings: [StringRule("'", multiline: true), StringRule("\"", multiline: true), StringRule("`", multiline: true)],
        keywords: words("""
        alias and begin break case class def defined do else elsif end ensure false for if in module next nil not or redo rescue retry
        return self super then true undef unless until when while yield require puts
        """),
        sigils: [Unit(UInt8(ascii: "$")), Unit(UInt8(ascii: "@"))]
    )

    private static let perl = LanguageSpec(
        lineComments: marks("#"),
        commentNeedsWordStart: true,
        strings: [StringRule("'", multiline: true), StringRule("\"", multiline: true), StringRule("`", multiline: true)],
        keywords: words("""
        and cmp continue do else elsif eq exists for foreach ge gt if last le local lt my ne next no not or our package print
        redo require return sub unless until use while xor
        """),
        sigils: [Unit(UInt8(ascii: "$")), Unit(UInt8(ascii: "@"))]
    )

    private static let appleScript = LanguageSpec(
        lineComments: marks("-- #"),
        blockOpen: Array("(*".utf16), blockClose: Array("*)".utf16), blocksNest: true,
        strings: [StringRule("\"")],
        keywords: words("""
        about above after against and around as at back before beginning behind below beneath beside between but by contains copy
        count div does eighth else end equal equals error every exit false fifth first for fourth from front get given global if
        ignoring in into is it its last local me middle mod my ninth not of on or out over prop property put repeat return returning
        second set seventh sixth tell tenth that the then third through thru timeout times to transaction true try until where while
        whose with without
        """)
    )
}
