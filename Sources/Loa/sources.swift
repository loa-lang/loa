import Position

public extension Loa {
    /// A program made of one or more files, such as a goal's pages. The files are joined
    /// into one text so every call site has its own offset; locations map back to the file
    /// and its own line and column.
    struct Sources: Sendable {
        public struct File: Sendable, Hashable {
            /// The name shown in locations (`verify.loa`), nil for a source with no file.
            public let name: String?
            public let text: String

            public init(name: String?, text: String) {
                self.name = name
                self.text = text
            }
        }

        public let files: [File]
        /// The joined text the parser sees.
        public let text: String
        /// The UTF-8 offset where each file starts in `text`.
        private let starts: [Int]
        private let maps: [Position.TextMap]

        public init(_ files: [File]) {
            self.files = files
            var starts: [Int] = []
            var text = ""
            var offset = 0
            for (index, file) in files.enumerated() {
                if index > 0 {
                    text += "\n"
                    offset += 1
                }
                starts.append(offset)
                text += file.text
                offset += file.text.utf8.count
            }
            self.text = text
            self.starts = starts
            self.maps = files.map { Position.TextMap(source: $0.text) }
        }

        public init(_ text: String, name: String? = nil) {
            self.init([.init(name: name, text: text)])
        }

        /// The file, line and column of an offset in `text`.
        public func location(of offset: Int) -> Location? {
            guard let index = starts.lastIndex(where: { $0 <= offset }) else { return nil }
            guard let coordinate = Loa.location(of: offset - starts[index], in: maps[index]) else { return nil }
            return .init(file: files[index].name, line: coordinate.line, column: coordinate.column)
        }
    }

    /// Where something is: the file (when known), 1-based line and character column.
    struct Location: Sendable, Hashable, CustomStringConvertible {
        public let file: String?
        public let line: Int
        public let column: Int

        public var description: String {
            (file.map { "\($0):" } ?? "") + "\(line):\(column)"
        }
    }
}
