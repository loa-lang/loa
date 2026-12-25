import Foundation
import TestFlows

@main
enum LoaTestCLI {
    static func main() async {
        await TestFlowCLI.run(LoaTestSuite.suite)
    }
}
