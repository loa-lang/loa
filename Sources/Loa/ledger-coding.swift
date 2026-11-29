/// Ledgers on disk read as plain JSON with named keys: a value is a one-key object
/// (`{"string":"x"}`, `{"record":{…}}`, `{"null":true}`), an entry kind names itself and its parts
/// (`{"kind":"completed","call":{…},"value":{…}}`). Every value round-trips exactly: an
/// `int` stays an `int`, a record keeps its field order.
extension Loa.Value {
    private enum Key: String, CodingKey {
        case null, bool, int, double, string, array, dictionary, record
        case `case`
        case failure
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        guard let key = container.allKeys.first, container.allKeys.count == 1 else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "A Loa value is one key: null, bool, int, double, string, array, dictionary, record, case or failure.")
            )
        }
        switch key {
        case .null: self = .null
        case .bool: self = .bool(try container.decode(Bool.self, forKey: key))
        case .int: self = .int(try container.decode(Int.self, forKey: key))
        case .double: self = .double(try container.decode(Double.self, forKey: key))
        case .string: self = .string(try container.decode(String.self, forKey: key))
        case .array: self = .array(try container.decode([Loa.Value].self, forKey: key))
        case .dictionary: self = .dictionary(try container.decode([Loa.Entry].self, forKey: key))
        case .record: self = .record(try container.decode(Loa.RecordValue.self, forKey: key))
        case .case: self = .case(try container.decode(Loa.CaseValue.self, forKey: key))
        case .failure: self = .failure(try container.decode(Loa.Failure.self, forKey: key))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        switch self {
        case .null: try container.encode(true, forKey: .null)
        case .bool(let value): try container.encode(value, forKey: .bool)
        case .int(let value): try container.encode(value, forKey: .int)
        case .double(let value): try container.encode(value, forKey: .double)
        case .string(let value): try container.encode(value, forKey: .string)
        case .array(let value): try container.encode(value, forKey: .array)
        case .dictionary(let value): try container.encode(value, forKey: .dictionary)
        case .record(let value): try container.encode(value, forKey: .record)
        case .case(let value): try container.encode(value, forKey: .case)
        case .failure(let value): try container.encode(value, forKey: .failure)
        }
    }
}

extension Loa.LedgerEntry.Kind {
    private enum Name: String, Codable {
        case intended, completed, failed, not_run, unknown, settled, released
        case reused, pending, deferred, asked, answered, bound
    }

    private enum Key: String, CodingKey {
        case kind, call, value, message, done, by, reason, from, reference, question, name
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        func call() throws -> Loa.CallRecord { try c.decode(Loa.CallRecord.self, forKey: .call) }
        func value() throws -> Loa.Value { try c.decode(Loa.Value.self, forKey: .value) }
        func message() throws -> String { try c.decode(String.self, forKey: .message) }
        switch try c.decode(Name.self, forKey: .kind) {
        case .intended: self = .intended(try call())
        case .completed: self = .completed(try call(), try value())
        case .failed: self = .failed(try call(), try message())
        case .not_run: self = .not_run(try call(), try message())
        case .unknown: self = .unknown(try call(), try message())
        case .pending: self = .pending(try call(), try message())
        case .settled:
            self = .settled(
                try call(),
                done: try c.decode(Bool.self, forKey: .done),
                value: try c.decodeIfPresent(Loa.Value.self, forKey: .value),
                by: try c.decode(Loa.SettledBy.self, forKey: .by)
            )
        case .released:
            self = .released(
                try call(),
                by: try c.decode(Loa.SettledBy.self, forKey: .by),
                reason: try c.decodeIfPresent(String.self, forKey: .reason)
            )
        case .reused: self = .reused(try call(), try value(), from: try c.decode(Int.self, forKey: .from))
        case .deferred: self = .deferred(try call(), reference: try c.decode(String.self, forKey: .reference))
        case .asked: self = .asked(try call(), try c.decode(Loa.Question.self, forKey: .question))
        case .answered: self = .answered(try call(), try value())
        case .bound: self = .bound(name: try c.decode(String.self, forKey: .name), value: try value())
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        switch self {
        case .intended(let call):
            try c.encode(Name.intended, forKey: .kind)
            try c.encode(call, forKey: .call)
        case .completed(let call, let value):
            try c.encode(Name.completed, forKey: .kind)
            try c.encode(call, forKey: .call)
            try c.encode(value, forKey: .value)
        case .failed(let call, let message):
            try c.encode(Name.failed, forKey: .kind)
            try c.encode(call, forKey: .call)
            try c.encode(message, forKey: .message)
        case .not_run(let call, let message):
            try c.encode(Name.not_run, forKey: .kind)
            try c.encode(call, forKey: .call)
            try c.encode(message, forKey: .message)
        case .unknown(let call, let message):
            try c.encode(Name.unknown, forKey: .kind)
            try c.encode(call, forKey: .call)
            try c.encode(message, forKey: .message)
        case .pending(let call, let message):
            try c.encode(Name.pending, forKey: .kind)
            try c.encode(call, forKey: .call)
            try c.encode(message, forKey: .message)
        case .settled(let call, let done, let value, let by):
            try c.encode(Name.settled, forKey: .kind)
            try c.encode(call, forKey: .call)
            try c.encode(done, forKey: .done)
            try c.encodeIfPresent(value, forKey: .value)
            try c.encode(by, forKey: .by)
        case .released(let call, let by, let reason):
            try c.encode(Name.released, forKey: .kind)
            try c.encode(call, forKey: .call)
            try c.encode(by, forKey: .by)
            try c.encodeIfPresent(reason, forKey: .reason)
        case .reused(let call, let value, let from):
            try c.encode(Name.reused, forKey: .kind)
            try c.encode(call, forKey: .call)
            try c.encode(value, forKey: .value)
            try c.encode(from, forKey: .from)
        case .deferred(let call, let reference):
            try c.encode(Name.deferred, forKey: .kind)
            try c.encode(call, forKey: .call)
            try c.encode(reference, forKey: .reference)
        case .asked(let call, let question):
            try c.encode(Name.asked, forKey: .kind)
            try c.encode(call, forKey: .call)
            try c.encode(question, forKey: .question)
        case .answered(let call, let value):
            try c.encode(Name.answered, forKey: .kind)
            try c.encode(call, forKey: .call)
            try c.encode(value, forKey: .value)
        case .bound(let name, let value):
            try c.encode(Name.bound, forKey: .kind)
            try c.encode(name, forKey: .name)
            try c.encode(value, forKey: .value)
        }
    }
}
