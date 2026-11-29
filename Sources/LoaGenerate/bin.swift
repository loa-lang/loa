import Foundation
import GrammarTreeSitter
import Loa
import Writers

/// Writes Loa's tree-sitter grammar from the same `Loa.language()` the parser uses:
/// `src/grammar.json`, `queries/*.scm`, `package.json` and `tree-sitter.json`. Then
/// `tree-sitter generate` in that directory makes `src/parser.c`.
///
///     loa_generate --output ~/main/programming/bundles/grammars/tree-sitter-grammars/loa
@main
enum LoaGenerateCLI {
    static func main() throws {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let directory: URL
        if arguments.count == 2, arguments[0] == "--output" {
            directory = URL(fileURLWithPath: arguments[1], isDirectory: true)
        } else if arguments.isEmpty {
            directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        } else {
            throw InvocationFailure.invalid_arguments
        }

        let artifacts = try GrammarTreeSitter.emit(Loa.language())
        try write(artifacts.grammarJSON, to: directory.appendingPathComponent("src/grammar.json"))
        for (filename, query) in artifacts.queries {
            try write(query, to: directory.appendingPathComponent("queries/\(filename)"))
        }
        try write(#"{"name":"tree-sitter-loa","version":"0.1.0"}"#, to: directory.appendingPathComponent("package.json"))
        try write(
            #"""
            {
                "grammars": [{
                    "name": "loa",
                    "scope": "source.loa",
                    "path": ".",
                    "file-types": ["loa"]
                }],
                "metadata": {
                    "version": "0.1.0",
                    "authors": [{"name": "Loa Contributors"}]
                }
            }
            """#,
            to: directory.appendingPathComponent("tree-sitter.json")
        )
    }

    static func write(_ text: String, to url: URL) throws {
        try FileWriter(url).write(text, options: .overwriteWithoutBackup)
    }

    enum InvocationFailure: Error { case invalid_arguments }
}
