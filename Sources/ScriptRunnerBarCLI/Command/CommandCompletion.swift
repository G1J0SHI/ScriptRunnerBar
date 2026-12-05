import Foundation
import ScriptRunnerBarCore

/// What the shell's Tab key offers, worked out from the command specs, and the scripts that ask for it.
enum CommandCompletion {
    enum Shell: String {
        case zsh, bash, fish
    }

    static let filesMarker = "@files"

    /// `finished` are the words before the one being completed. The shell script only needs to ask `srb __complete`.
    static func candidates(current: String, finished: [String], root: any Command.Type, scripts: () -> [Script]) -> [String] {
        var command = root
        var rest = finished[...]
        while command.spec.isGroup {
            if let word = rest.first, let next = command.spec.subcommands.first(where: { $0.spec.answers(to: word) }) {
                command = next
                rest = rest.dropFirst()
            } else if rest.isEmpty {
                return groupCandidates(command.spec, current: current)
            } else if let fallback = command.spec.defaultSubcommand {
                command = fallback
            } else {
                return []
            }
        }
        return leafCandidates(command.spec, current: current, finished: Array(rest), scripts: scripts)
    }

    private static func groupCandidates(_ spec: CommandSpec, current: String) -> [String] {
        let words = current.hasPrefix("-")
            ? ["--help"] + (spec.version == nil ? [] : ["--version"])
            : spec.subcommands.map { $0.spec }.filter { !$0.isHidden }.flatMap { [$0.name] + $0.aliases }
        return words.filter { $0.hasPrefix(current) }.sorted()
    }

    private static func leafCandidates(_ spec: CommandSpec, current: String, finished: [String], scripts: () -> [Script]) -> [String] {
        var positional: [String] = []
        var wantsValue = false
        for word in finished {
            if wantsValue {
                wantsValue = false
            } else if word.hasPrefix("-"), !(spec.passesEverythingAfterTheFirstArgument && !positional.isEmpty) {
                wantsValue = spec.options.contains { $0.takesValue && "--\($0.long)" == word }
            } else {
                positional.append(word)
            }
        }
        let passingOn = spec.passesEverythingAfterTheFirstArgument && !positional.isEmpty
        if wantsValue { return [] }
        if current.hasPrefix("-"), !passingOn {
            return (spec.options.map { "--\($0.long)" } + ["--help"]).filter { $0.hasPrefix(current) }.sorted()
        }
        let slot = spec.positionals.indices.contains(positional.count) ? spec.positionals[positional.count] : spec.positionals.last { $0.isVariadic }
        switch slot?.completion ?? .none {
        case .none: return []
        case .files: return [filesMarker]
        case .choices(let choices): return choices.filter { $0.hasPrefix(current) }
        case .scripts: return ScriptCompletion.names(in: scripts()).filter { $0.lowercased().hasPrefix(current.lowercased()) }
        case .scriptAndItsArguments: return ScriptCompletion.suggestions(scripts: scripts(), words: positional + [current])
        }
    }

    static func script(for shell: Shell) -> String {
        switch shell {
        case .zsh: zsh
        case .bash: bash
        case .fish: fish
        }
    }

    private static let zsh = """
    #compdef srb
    local -a candidates
    candidates=("${(@f)$(command srb __complete -- "${words[CURRENT]}" "${(@)words[2,CURRENT-1]}" 2>/dev/null)}")
    candidates=(${candidates:#})
    if [[ $candidates[1] == \(filesMarker) ]]; then
      _files
    elif (( $#candidates )); then
      compadd -a candidates
    fi
    """

    private static let bash = """
    _srb() {
      local current="${COMP_WORDS[COMP_CWORD]}" answer
      answer=$(command srb __complete -- "$current" "${COMP_WORDS[@]:1:COMP_CWORD-1}" 2>/dev/null)
      if [[ "${answer%%$'\\n'*}" == \(filesMarker) ]]; then
        COMPREPLY=($(compgen -f -- "$current"))
      else
        local IFS=$'\\n'
        COMPREPLY=($(compgen -W "$answer" -- "$current"))
      fi
    }
    complete -F _srb srb
    """

    private static let fish = """
    function __srb_complete
        set -l current (commandline -ct)
        set -l finished (commandline -opc)[2..-1]
        set -l answer (srb __complete -- "$current" $finished 2>/dev/null)
        if test "$answer[1]" = "\(filesMarker)"
            __fish_complete_path "$current"
        else
            printf '%s\\n' $answer
        end
    end
    complete -c srb -f -a '(__srb_complete)'
    """
}
