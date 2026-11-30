import Darwin
import Dispatch
import Foundation
import os
import OverdriveCore

private struct EntrypointSignalState: Sendable {
    var task: Task<Int32, Never>? = nil
    var cancelledEarly: Bool = false
}

@main
struct OverdriveEntrypoint {
    static func main() async {
        signal(SIGPIPE, SIG_IGN)

        let args = CommandLine.arguments
        let command: ParsedCommand
        do {
            command = try CLIArgumentParser.parse(args)
        } catch let e as OverdriveError {
            CLIWriter.writeStderrLine("Error [\(e.category)]: \(e.description)")
            exit(e.exitCode.rawValue)
        } catch {
            CLIWriter.writeStderrLine("Error: \(error.localizedDescription)")
            exit(OverdriveExitCode.invalidArgument.rawValue)
        }

        let signalState = OSAllocatedUnfairLock(initialState: EntrypointSignalState())

        signal(SIGINT, SIG_IGN)
        signal(SIGTERM, SIG_IGN)
        let sigintSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
        let sigtermSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
        let handleSignal: @Sendable () -> Void = {
            let taskToCancel = signalState.withLock { state -> Task<Int32, Never>? in
                state.cancelledEarly = true
                return state.task
            }
            taskToCancel?.cancel()
        }
        sigintSource.setEventHandler(handler: handleSignal)
        sigtermSource.setEventHandler(handler: handleSignal)
        sigintSource.resume()
        sigtermSource.resume()

        let task = Task {
            do {
                if Task.isCancelled {
                    return OverdriveExitCode.interrupted.rawValue
                }
                try await CLIRunner.execute(command)
                if Task.isCancelled {
                    return OverdriveExitCode.interrupted.rawValue
                }
                return OverdriveExitCode.success.rawValue
            } catch is CancellationError {
                return OverdriveExitCode.interrupted.rawValue
            } catch let e as OverdriveError {
                CLIWriter.writeStderrLine("Error [\(e.category)]: \(e.description)")
                return e.exitCode.rawValue
            } catch {
                CLIWriter.writeStderrLine("Error: \(error.localizedDescription)")
                return OverdriveExitCode.runtimeProviderFailure.rawValue
            }
        }
        let alreadyCancelled = signalState.withLock { state -> Bool in
            state.task = task
            return state.cancelledEarly
        }
        if alreadyCancelled {
            task.cancel()
        }

        let exitCode = await task.value
        sigintSource.cancel()
        sigtermSource.cancel()
        exit(exitCode)
    }
}
