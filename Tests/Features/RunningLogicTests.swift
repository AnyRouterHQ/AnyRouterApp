import Testing
@testable import AnyRouter

struct RunningLogicTests {
    @Test func onlyInstalledModelsOfThisDeviceAreReady() {
        let models = [
            localModel("gguf/o/r/ready.gguf"), localModel("gguf/o/r/waiting.gguf", installed: false),
            testModel(id: ApplePCCLogic.modelID), cloudModel("anyrouter/auto"),
        ]
        #expect(RunningLogic.readyHere(models) == 1)
    }

    @Test func theRowSaysWhatIsReady() {
        #expect([0, 1, 2].map(RunningLogic.modelsTitle) == ["No models yet", "1 model ready", "2 models ready"])
        #expect(RunningLogic.modelsLine(ready: 1) == "Free and private")
        #expect(RunningLogic.modelsLine(ready: 0) != RunningLogic.modelsLine(ready: 1))
    }
}
