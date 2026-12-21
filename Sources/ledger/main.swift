import DecisionLedger
import Foundation

// Thin wrapper: all behaviour lives in LedgerCommand so it can be tested in-process.
// "-" means standard input (for example `git show HEAD:./DECISIONS.md | ledger digest --file -`).
let result = LedgerCommand.run(Array(CommandLine.arguments.dropFirst())) { path in
    if path == "-" {
        return String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    }
    return try String(contentsOfFile: path, encoding: .utf8)
}
FileHandle.standardOutput.write(Data(result.stdout.utf8))
FileHandle.standardError.write(Data(result.stderr.utf8))
exit(result.exitCode)
