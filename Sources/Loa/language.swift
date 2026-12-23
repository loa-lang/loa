import Frame
import enum Grammar.Grammar
import GrammarPrimitives

public extension Loa {
    /// Keywords. Each lexes only as a whole word (`word: "identifier"`), so `index`, `format`
    /// and `types` stay identifiers; after `.` and as argument labels they are plain names
    /// (`hits.where(…)`, `.type`).
    static let keywords = [
        "import", "let", "var", "type", "page", "step",
        "for", "in", "if", "else", "return", "break", "continue", "try", "again",
    ]

    /// The Loa grammar: statements and expressions around Frame's lexical layer.
    ///
    /// From Frame it takes strings, block strings, numbers, booleans, `null`, comments and
    /// whitespace, and every Frame value form is also a Loa expression (`.{ .a = 1 }`, `.case`,
    /// `.case(value)`, arrays, references). Loa's object fields, array items and call
    /// arguments hold expressions rather than values, and calls take labels, so the
    /// expression productions are Loa's own. Identifiers do not contain `-` and numbers have
    /// no sign (subtraction).
    ///
    /// Operator precedence, loosest first: `|>`, `??`, `||`, `&&`, comparison, range
    /// (`...`, `..<`), `+ -`, `* / %`, prefix `! - try again`, then postfix `.name`, `(…)`, `[…]`.
    static func language() throws -> Grammar.Language {
        let values = Frame.ValueSyntax.self
        let own = [Syntax.identifier.name, Syntax.number.name]
        return try Grammar.Language(
            name: "loa",
            start: Syntax.document,
            terminals: values.terminals.filter { !own.contains($0.name) }
                + [Syntax.identifier, Syntax.number]
                + keywords.map { .keyword($0) },
            extras: values.extras,
            word: Syntax.identifier,
            highlights: [
                .symbol(.terminal(Syntax.identifier.name), within: Syntax.namedType.name, role: "type")
            ] + Grammar.Highlight.operators("|", "=", "+=", "-=", "|>", "??", "==", "!=", "...", ".")
                + Grammar.Highlight.delimiters(":", ";", ",")
                + Grammar.Highlight.enclosures(.braces, .brackets, .parentheses)
        )
    }
}

private extension Loa {
    /// The rules. Those that refer to each other have their type written out.
    enum Syntax {
        typealias Rule = Grammar.Rule
        typealias List = Grammar.List
        typealias Infix = Grammar.Infix
        typealias Either = Grammar.Either
        typealias Group = Grammar.Group

        static let identifier = Grammar.Terminal.identifier()
        /// Without Frame's sign: `n-1` is a subtraction, and `-1` the prefix operator.
        static let number = Grammar.Terminal.number()

        static func keyword(_ word: String) -> Grammar.Terminal { .keyword(word) }

        /// A member or label: any identifier, keywords included.
        static let name = Rule("name") {
            Either {
                identifier
                for word in keywords { keyword(word) }
            }
        }

        // MARK: Top level

        /// Imports, type declarations, pages, and bare statements (one-liners).
        static let document = Rule("document") {
            Either { importing; typeDeclaration; page; statement }.many()
        }

        static let importing = Rule("import") {
            keyword("import")
            identifier.field("module", role: "namespace")
        }.terminated(by: ";")

        static let typeDeclaration = Rule("type_declaration") {
            keyword("type")
            identifier.field("name", role: "type")
            "="
            type.field("type")
        }.terminated(by: ";")

        static let page = Rule("page") {
            keyword("page")
            identifier.field("name", role: "namespace")
            block.field("body")
        }

        static let block: Rule = .init("block") {
            Grammar.braces { statement.many() }
        }

        // MARK: Statements

        static let statement: Rule = .init("statement") {
            Either {
                binding; step; forLoop; ifElse; returning; breaking
                continuing; assignment; expressionStatement
            }
        }

        static let binding: Rule = .init("binding") {
            Either { keyword("let"); keyword("var") }.field("mutability")
            identifier.field("name", role: "variable")
            Group { ":"; type.field("type") }.optional()
            "="
            expression.field("value")
            ";"
        }

        static let step: Rule = .init("step") {
            keyword("step")
            identifier.field("name", role: "label")
            block.field("body")
        }

        static let forLoop: Rule = .init("for") {
            keyword("for")
            identifier.field("element", role: "variable")
            keyword("in")
            expression.field("sequence")
            block.field("body")
        }

        static let ifElse: Rule = .init("if") {
            keyword("if")
            expression.field("condition")
            block.field("then")
            Group { keyword("else"); Either { ifElse; block }.field("else") }.optional()
        }

        static let returning: Rule = .init("return") {
            keyword("return")
            expression.field("value").optional()
            ";"
        }

        static let breaking = Rule("break") { keyword("break") }.terminated(by: ";")
        static let continuing = Rule("continue") { keyword("continue") }.terminated(by: ";")

        static let assignment: Rule = .init("assignment") {
            postfix.field("target")
            Either { "="; "+="; "-=" }.field("operator")
            expression.field("value")
            ";"
        }

        static let expressionStatement: Rule = .init("expression_statement") {
            expression.field("value")
            ";"
        }

        // MARK: Types

        /// `Message`, `Message?`, `[String]`, `[String: Int]`, `.{ .name: Type = default }`,
        /// and case unions `.low | .high`, `.text(string)`, `.replace(old: string, new: string)`.
        static let type: Rule = .init("type") {
            Either { collectionType; objectType; caseUnion; namedType }
            Grammar.literal("?").field("optional").optional()
        }

        static let caseUnion: Rule = .init("case_union") { caseType.separated(by: "|") }

        static let caseType: Rule = .init("case_type") {
            "."
            name.field("name", role: "constant")
            Grammar.parentheses { caseParameters.optional() }.optional()
        }

        static let caseParameters: List = .init("case_parameters", of: caseParameter)

        static let caseParameter: Rule = .init("case_parameter") {
            Group { name.field("label", role: "property"); ":" }.optional()
            type.field("type")
        }

        static let collectionType: Rule = .init("collection_type") {
            Grammar.brackets {
                type.field("element")
                Group { ":"; type.field("value") }.optional()
            }
        }

        static let objectType: Rule = .init("object_type") {
            "."
            Grammar.braces { typeFields.optional() }
        }

        static let typeFields: List = .init("type_fields", of: typeField)

        static let typeField: Rule = .init("type_field") {
            "."
            name.field("name", role: "property")
            ":"
            type.field("type")
            Group { "="; expression.field("default") }.optional()
        }

        static let namedType = Rule("named_type") { identifier.separated(by: ".") }

        // MARK: Expressions, loosest binding first

        static let expression: Rule = .init("expression") { pipe }

        static let pipe: Infix = .init("pipe", of: coalesce, operators: ["|>"])
        static let coalesce: Infix = .init("coalesce", of: or, operators: ["??"])
        static let or: Infix = .init("or", of: and, operators: ["||"])
        static let and: Infix = .init("and", of: comparison, operators: ["&&"])

        /// Once: `a < b < c` is refused.
        static let comparison: Rule = .init("comparison") {
            range
            Group { Either { "=="; "!="; "<="; ">="; "<"; ">" }.field("operator"); range }.optional()
        }

        static let range: Rule = .init("range") {
            additive
            Group { Either { "..."; "..<" }.field("operator"); additive }.optional()
        }

        static let additive: Infix = .init("additive", of: multiplicative, operators: ["+", "-"])
        static let multiplicative: Infix = .init("multiplicative", of: prefix, operators: ["*", "/", "%"])

        static let prefix: Rule = .init("prefix") {
            Either {
                Group {
                    Either { "!"; "-"; keyword("try"); keyword("again") }.field("operator")
                    prefix
                }
                postfix
            }
        }

        static let postfix: Rule = .init("postfix") {
            primary
            Either { memberSuffix; callSuffix; subscriptSuffix }.many()
        }

        static let memberSuffix = Rule("member_suffix") {
            "."
            name.field("name", role: "property")
        }

        static let callSuffix: Rule = .init("call_suffix") {
            Grammar.parentheses { arguments.optional() }
        }

        static let subscriptSuffix: Rule = .init("subscript_suffix") {
            Grammar.brackets { arguments.optional() }
        }

        static let arguments: List = .init("arguments", of: argument)

        static let argument: Rule = .init("argument") {
            Group { name.field("label", role: "property"); ":" }.optional()
            expression.field("value")
        }

        // MARK: Values

        static let primary: Rule = .init("primary") {
            Either {
                object; implicitMember; emptyDictionary; array
                parenthesized
                Grammar.Terminal.blockQuoted
                Grammar.Terminal.quoted
                number
                Grammar.Terminal.boolean
                Grammar.Terminal.null
                identifier
            }
        }

        /// `.{ .name = expression, }`: Frame's object literal, holding expressions.
        static let object: Rule = .init("object") {
            "."
            Grammar.braces { objectFields.optional() }
        }

        static let objectFields: List = .init("object_fields", of: objectField)

        static let objectField: Rule = .init("object_field") {
            "."
            name.field("name", role: "property")
            "="
            expression.field("value")
        }

        /// `.review`, `.minutes(30)` (with a call suffix), `.subject.contains("x")`.
        static let implicitMember = Rule("implicit_member") {
            "."
            name.field("name", role: "constant")
        }

        static let emptyDictionary = Rule("empty_dictionary") {
            Grammar.brackets { ":" }
        }

        static let array: Rule = .init("array") {
            Grammar.brackets { arrayItems.optional() }
        }

        static let arrayItems: List = .init("array_items", of: expression.field("element"))

        static let parenthesized: Rule = .init("parenthesized") {
            Grammar.parentheses { expression }
        }
    }
}
