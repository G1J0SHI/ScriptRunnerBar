import ScriptRunnerBarCore

extension AppModel {
    /// Runs a past run's script again with the input it had. A secret was never saved, so that script asks again.
    func rerun(_ log: RunLog) {
        guard let script = script(id: log.scriptPath), !isRunning(script) else { return }
        let typed = log.arguments == RunLogStore.hiddenArguments ? arguments(for: script) : log.arguments
        let piped = log.input.map { PipedOutput(text: $0, source: log.inputSource ?? "History") }
        requestRun(script, arguments: typed, piped: piped)
    }
}
