import ArgumentParser

public struct ThoughtsCommand: AsyncParsableCommand {
  public static let configuration = CommandConfiguration(
    commandName: "thoughts",
    abstract: "Add and read thoughts.",
    version: CommandEnvironment.appVersion(forExecutable: CommandEnvironment.executable),
    subcommands: [
      ListCommand.self, AddCommand.self, ShowCommand.self, PathCommand.self, DoneCommand.self,
      EditCommand.self, DeleteCommand.self, ClearDoneCommand.self, SearchCommand.self,
      MCPCommand.self,
    ]
  )

  public init() {}
}
