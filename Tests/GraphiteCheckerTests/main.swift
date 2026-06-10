import Foundation
import GraphiteCheckerCore

runModelTests()
runStackBuilderTests()
runGitHubClientTests()
await runStacksStoreTests()

finishAndExit()
