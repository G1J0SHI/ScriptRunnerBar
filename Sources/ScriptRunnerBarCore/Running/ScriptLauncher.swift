import Foundation

/// How a script is started, shared by the app's runs and the `srb` command line so they can never differ.
/// It runs through a login shell, so the script's shebang is honoured.
public enum ScriptLauncher {
    /// The process, set up but not started, and without touching the disk.
    /// The caller decides what its input and output are connected to.
    static func configuredProcess(
        for script: Script, arguments: String, trace: Bool = false, environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ShellCommand.shellPath)
        let command = trace ? ShellCommand.traceCommand(for: script, arguments: arguments) : nil
        process.arguments = ShellCommand.arguments(for: command ?? ShellCommand.command(for: script, arguments: arguments))
        process.environment = ShellCommand.environment(from: environment)
        process.currentDirectoryURL = script.workingDirectory
        return process
    }

    /// Like `configuredProcess`, after writing out a built-in or request script so there is a file to run.
    public static func process(
        for script: Script, arguments: String, trace: Bool = false, environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> Process {
        try script.prepareToRun()
        return configuredProcess(for: script, arguments: arguments, trace: trace, environment: environment)
    }

    /// Whether "Run with trace" applies: shell scripts only.
    public static func canTrace(_ script: Script) -> Bool {
        ShellCommand.traceCommand(for: script, arguments: "") != nil
    }
}

/// The scripts the app lists: your folder plus the built-ins you turned on.
public enum ScriptCatalog {
    public static func load(scriptsDirectory: URL, shownBuiltIns: Set<String>) -> [Script] {
        ScriptDiscovery.discoverScripts(in: scriptsDirectory) + Toolbox.runnableScripts(showing: shownBuiltIns)
    }

    public static func load(preferences: PreferenceStore, scriptsDirectory: URL? = nil) -> [Script] {
        load(scriptsDirectory: scriptsDirectory ?? preferences.scriptsDirectory, shownBuiltIns: preferences.shownBuiltIns)
    }
}
