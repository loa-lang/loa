import Foundation
import Loa
import TestFlows

extension LoaTestSuite {
    static let ledgerSuite = TestSuite("ledger", title: "Ledger: identities, entries and reuse") {
        Test("a ledger survives JSON: a run from the decoded ledger reuses and does not resend") {
            let first = try await SendFake.run(FakeExecutor { _ in .value(SendFake.receipt) })
            let data = try JSONEncoder().encode(first.ledger)
            let decoded = try JSONDecoder().decode(Loa.Ledger.self, from: data)
            let text = String(decoding: data, as: UTF8.self)
            try Expect.equal(text.contains("_0"), false, "named keys only: \(text.prefix(300))")
            try Expect.equal(text.contains(#""kind":"completed""#), true, "entries name their kind")

            let values: [Loa.Value] = [
                .null, true, 3, 2.5, "x", ["a", 1],
                .dictionary([.init("k", .null)]),
                record("Receipt", ["id": "m1", "n": .null]),
                .case(.init("minutes", [.init(nil, 30)])),
                .failure(.init("offline", function: "mail.search")),
            ]
            let roundTrip = try JSONDecoder().decode([Loa.Value].self, from: JSONEncoder().encode(values))
            try Expect.equal(roundTrip, values, "every value round-trips exactly")
            let settled: [Loa.LedgerEntry.Kind] = [
                .settled(try Expect.unwrapCall(first.ledger.entries.first?.call), done: true, value: nil, by: .owner),
                .settled(try Expect.unwrapCall(first.ledger.entries.first?.call), done: true, value: .null, by: .check),
            ]
            let settledRoundTrip = try JSONDecoder().decode([Loa.LedgerEntry.Kind].self, from: JSONEncoder().encode(settled))
            try Expect.equal(settledRoundTrip, settled, "no value and a null value stay apart")
            try Expect.equal(decoded.entries, first.ledger.entries, "the same entries")
            try Expect.equal(decoded.runs, first.ledger.runs, "the same run count")
            let executor = FakeExecutor { _ in .value(SendFake.receipt) }
            let second = try await SendFake.run(ledger: decoded, executor)
            let calls = await executor.calls
            try Expect.equal(calls.count, 0, "not sent again")
            try Expect.equal(second.value("sent"), SendFake.receipt, "the recorded value")
        }

        Test("a program of several files: pages share bindings, locations name the file") {
            let survey = Loa.Sources.File(name: "survey.loa", text: """
                page survey {
                    let n = 2;
                }
                """)
            let use = Loa.Sources.File(name: "use.loa", text: """
                page use {
                    let m = survey.n + 1;
                }
                """)
            let result = try await Loa.run(
                Loa.Sources([survey, use]),
                catalog: TestCatalog.catalog,
                executor: FakeExecutor()
            )
            try Expect.equal(result.value("m", page: "use"), 3, "a later file reads an earlier page")

            let broken = Loa.Sources.File(name: "broken.loa", text: """
                page broken {
                    let x = mail.serch(
                        text: "a"
                    );
                }
                """)
            var diagnostics: [String] = []
            do {
                _ = try await Loa.run(Loa.Sources([survey, broken]), catalog: TestCatalog.catalog, executor: FakeExecutor())
            } catch let failure as Loa.CheckFailure {
                diagnostics = failure.diagnostics.map { "\($0.file ?? "-"):\($0.line ?? 0)" }
            }
            try Expect.equal(diagnostics, ["broken.loa:2"], "the file and its own line")

            var syntax = ""
            do {
                _ = try Loa.parse(Loa.Sources([survey, .init(name: "bad.loa", text: "page bad {\n    let = 1;\n}")]))
            } catch let failure as Loa.SyntaxFailure {
                syntax = "\(failure.file ?? "-"):\(failure.line ?? 0)"
            }
            try Expect.equal(syntax, "bad.loa:2", "a syntax failure names its file")
        }

        Test("running one page: earlier pages are not run again, their bindings come from the ledger") {
            let survey = Loa.Sources.File(name: "survey.loa", text: """
                page survey {
                    let n = 2;

                    let found = mail.search(
                        text: "a"
                    );

                    let shown = "\\(found)";
                }
                """)
            let use = Loa.Sources.File(name: "use.loa", text: """
                page use {
                    let m = survey.n + 1;
                }
                """)
            let first = try await Loa.run(
                Loa.Sources([survey]),
                catalog: TestCatalog.catalog,
                executor: FakeExecutor { _ in .failure("offline") }
            )
            try Expect.equal(first.failure?.page, "survey", "the survey stops after binding n")

            let executor = FakeExecutor { _ in .failure("offline") }
            let second = try await Loa.run(
                Loa.Sources([survey, use]),
                catalog: TestCatalog.catalog,
                executor: executor,
                ledger: first.ledger,
                options: .init(pages: ["use"])
            )
            try Expect.equal(second.succeeded, true, "the stopped survey does not block it")
            try Expect.equal(second.value("m", page: "use"), 3, "survey.n from the ledger")
            try Expect.equal(second.completed, ["use"], "only the target ran")
            let calls = await executor.calls
            try Expect.equal(calls.count, 0, "nothing sent again")

            let late = Loa.Sources.File(name: "late.loa", text: """
                page late {
                    let s = survey.shown;
                }
                """)
            let third = try await Loa.run(
                Loa.Sources([survey, late]),
                catalog: TestCatalog.catalog,
                executor: executor,
                ledger: first.ledger,
                options: .init(pages: ["late"])
            )
            try Expect.equal(
                third.failure?.message,
                "Page 'survey' has not bound 'shown': its last run stopped before it",
                "a binding the page never reached"
            )
        }

        Test("calls get identities from their binding, loop element and arguments") {
            let result = try await Loa.run(Fixtures.mail, catalog: TestCatalog.catalog, executor: FakeExecutor(MailFake.answer))
            let places = result.ledger.executed(run: 1).map(\.identity.place)
            try Expect.equal(places, [
                "find:accounts/mail.accounts#0",
                "find:_/mail.request_access#0",
                "find:found/date.days_ago#0[account=levi]",
                "find:found/mail.search#0[account=levi]",
                "find:found/date.days_ago#0[account=team]",
                "find:found/mail.search#0[account=team]",
                "find:found_b/date.days_ago#0",
                "find:found_b/mail.search#0",
                "find:message/mail.read#0",
            ], "places")
            let calls = result.ledger.executed(run: 1)
            try Expect.equal(
                calls[3].identity.arguments == calls[5].identity.arguments,
                false,
                "different arguments, different hash"
            )
        }

        Test("every call writes intended before the executor, then its outcome; bindings are recorded") {
            let result = try await Loa.run(Fixtures.mail, catalog: TestCatalog.catalog, executor: FakeExecutor(MailFake.answer))
            let kinds = result.ledger.entries.compactMap { entry -> String? in
                switch entry.kind {
                case .intended(let call) where call.function == "mail.search": "intended"
                case .completed(let call, _) where call.function == "mail.search": "completed"
                case .failed(let call, let message) where call.function == "mail.search": "failed: \(message)"
                default: nil
                }
            }
            try Expect.equal(kinds, [
                "intended", "completed",
                "intended", "failed: team: authentication failed",
                "intended", "completed",
            ], "search entries in order")
            try Expect.equal(
                result.ledger.lastValue(of: "hits", page: "find")?.description,
                "[\(MailFake.summary)]",
                "the last value bound to a var"
            )
            try Expect.equal(result.ledger.entries.map(\.sequence), Array(result.ledger.entries.indices), "sequence numbers")
            try Expect.equal(result.ledger.entries.allSatisfy { $0.run == 1 }, true, "all from run 1")
        }

        Test("a rerun answers completed reads from the ledger and retries failed ones") {
            let first = try await Loa.run(Fixtures.mail, catalog: TestCatalog.catalog, executor: FakeExecutor(MailFake.answer))
            let executor = FakeExecutor(MailFake.answer)
            let second = try await Loa.run(
                Fixtures.mail,
                catalog: TestCatalog.catalog,
                executor: executor,
                ledger: first.ledger
            )
            try Expect.equal(second.run, 2, "second run")
            try Expect.equal(second.failure?.description, nil, "no failure")
            let calls = await executor.calls
            try Expect.equal(
                calls.map(\.identity.place),
                ["find:found/mail.search#0[account=team]"],
                "only the failed search ran again; the granted access request (guarded) was not repeated"
            )
            let reused = second.ledger.entries(run: 2).filter { if case .reused = $0.kind { true } else { false } }
            try Expect.equal(reused.count, 8, "the other eight calls were answered from the ledger")
            try Expect.equal(second.value("message", page: "find"), first.value("message", page: "find"), "same result")
            try Expect.equal(second.ledger.entries.count > first.ledger.entries.count, true, "appended, not rewritten")
            try Expect.equal(Array(second.ledger.entries.prefix(first.ledger.entries.count)), first.ledger.entries, "earlier entries unchanged")
        }

        Test("edits elsewhere keep identities; changed arguments make a new call") {
            let source = """
                page survey {
                    let accounts = mail.accounts();
                    let found = mail.search(
                        text: "pakwerk"
                    );
                }
                """
            let first = try await Loa.run(source, catalog: TestCatalog.catalog, executor: FakeExecutor(MailFake.answer))

            let edited = """
                page survey {
                    let note = "checking again";
                    let boxes = mail.mailboxes(
                        account: "levi"
                    );
                    let accounts = mail.accounts();
                    let found = mail.search(
                        text: "factuur"
                    );
                }
                """
            let executor = FakeExecutor(MailFake.answer)
            _ = try await Loa.run(edited, catalog: TestCatalog.catalog, executor: executor, ledger: first.ledger)
            let calls = await executor.calls
            try Expect.equal(calls.map(\.qualifiedName), ["mail.mailboxes", "mail.search"], "accounts reused; the new call and the changed search ran")
        }

        Test("a completed mutation is not repeated; turning off reuse only affects reads") {
            let source = """
                io.mutate(
                    path: "notes.md",
                    edits: []
                );
                let accounts = mail.accounts();
                """
            let answer: FakeExecutor.Handler = { call in
                call.qualifiedName == "io.mutate" ? .value(.null) : MailFake.answer(call)
            }
            let first = try await Loa.run(source, catalog: TestCatalog.catalog, executor: FakeExecutor(answer))
            let executor = FakeExecutor(answer)
            _ = try await Loa.run(source, catalog: TestCatalog.catalog, executor: executor, ledger: first.ledger)
            let secondNames = await executor.names
            try Expect.equal(secondNames, [], "the mutation (guarded) and the read were both answered from the ledger")

            let fresh = FakeExecutor(answer)
            _ = try await Loa.run(
                source,
                catalog: TestCatalog.catalog,
                executor: fresh,
                ledger: first.ledger,
                options: .init(reuse: .none)
            )
            let freshNames = await fresh.names
            try Expect.equal(freshNames, ["mail.accounts"], "the read ran again; the mutation stayed guarded")
        }
    }
}
