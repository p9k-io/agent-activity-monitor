import AAMCore
import Testing

/// Jupyter runs the code of a notebook in a program of its own, and there is one for every language.
/// What has been worked out in there is nowhere else, whatever that program is called.
extension ProgramCatalogTests {
  private static let connection =
    "/Users/me/Library/Jupyter/runtime/kernel-00000000-0000-4000-8000-000000000001.json"
  /// VS Code gives it a name of another kind.
  private static let connectionOfEditor =
    "/Users/me/Library/Jupyter/runtime/kernel-v30123456789abcdef0123456789abcdef01234567.json"

  static let kernels: [(path: String, arguments: [String])] = [
    ("/opt/bin/python3", ["python3", "-m", "ipykernel_launcher", "-f", connection]),
    ("/opt/bin/python3", ["python3", "-m", "bash_kernel", "-f", connection]),
    ("/opt/bin/deno", ["deno", "jupyter", "--kernel", "--conn", connection]),
    (
      "/Library/Frameworks/R.framework/Resources/bin/exec/R",
      ["R", "--slave", "-e", "IRkernel::main()", "--args", connection]
    ),
    (
      "/opt/julia/bin/julia",
      ["julia", "-i", "-e", "import IJulia; IJulia.run_kernel()", connectionOfEditor]
    ),
    ("/opt/jdk/bin/java", ["java", "-jar", "/opt/share/ijava-1.3.0.jar", connection]),
    ("/opt/bin/evcxr_jupyter", ["evcxr_jupyter", "--control_file=\(connection)"]),
  ]

  @Test(arguments: kernels)
  func `what runs the code of a notebook is known in every language`(
    path: String, arguments: [String]
  ) {
    #expect(program(path, arguments).label == "Jupyter · notebook")
    #expect(note(path, arguments)?.lost == "Everything the notebook has in memory is gone.")
  }

  static let others: [(path: String, arguments: [String])] = [
    // It connects to one that runs already.
    ("/opt/bin/python3", ["python3", "/opt/bin/jupyter-console", "--existing", connection]),
    ("/opt/bin/python3", ["python3", "/opt/bin/jupyter-run", "--existing=\(connection)", "a.py"]),
    ("/opt/bin/node", ["node", "build.js", "/work/storefront/kernel-options.json"]),
    ("/opt/bin/node", ["node", "build.js", "/work/storefront/kernel-6.12.json"]),
    // That is what it is called itself, and nothing stands in front of it.
    ("/work/kernel-1.json", ["/work/kernel-1.json", "600"]),
    // What it runs is another process, and that one is known by itself.
    ("/bin/zsh", ["zsh", "-c", "cd /work && julia -i \(connection)"]),
    ("/opt/bin/bash", ["bash", "-c", "/opt/julia/bin/julia -i \(connection)"]),
    ("/bin/sh", ["sh", "-c", "julia -i ~/Library/Jupyter/runtime/kernel-1.json"]),
    // Whoever runs it in a container has to be told of the container.
    ("/opt/bin/docker", ["docker", "run", "example/julia", "julia", connection]),
  ]

  @Test(arguments: others)
  func `nothing else is taken for one`(path: String, arguments: [String]) {
    #expect(program(path, arguments).label != "Jupyter · notebook")
  }
}
