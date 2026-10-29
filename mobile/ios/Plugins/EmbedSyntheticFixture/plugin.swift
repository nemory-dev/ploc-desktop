import PackagePlugin

@main
struct EmbedSyntheticFixture: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: any Target) async throws -> [Command] {
        let input = context.package.directoryURL.appending(path: "Sources/\(target.name)/Fixtures/client-state.json")
        let output = context.pluginWorkDirectoryURL.appending(path: "SyntheticFixtureData.swift")
        return [.buildCommand(displayName: "공유 합성 fixture를 Swift Data로 포함",
                              executable: try context.tool(named: "SyntheticFixtureCompiler").url,
                              arguments: [input.path, output.path], inputFiles: [input], outputFiles: [output])]
    }
}
