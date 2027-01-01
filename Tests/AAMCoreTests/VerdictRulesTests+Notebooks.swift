import AAMCore
import Foundation

/// The cases for what a notebook remembers. The file of a notebook has only what somebody saved, and
/// whatever took an hour to work out is nowhere but in the process that runs its code.
extension VerdictRulesTests {
  static let notebook =
    "Its Session ended 5h 2m ago, but it remembers the results of a notebook, and nobody can tell "
    + "whether somebody still needs them."

  static func jupyter(_ pid: Int32, marker: String = "gone") -> ProcessRecord {
    .make(
      pid, path: python, arguments: ["python3.13", "/opt/bin/jupyter-lab", "--no-browser"],
      cwd: Scene.storefront, markers: ["ID": marker])
  }

  /// What runs the code of one notebook.
  static func kernel(_ pid: Int32, parent: Int32 = 1, marker: String = "gone") -> ProcessRecord {
    .make(
      pid, parent: parent, path: python,
      arguments: ["python3.13", "-m", "ipykernel_launcher", "-f", "/tmp/kernel.json"],
      cwd: Scene.storefront, markers: ["ID": marker])
  }

  private static let python = "/opt/bin/python3.13"

  static let rememberingResults: [Case] = [
    Case("what runs a notebook", .yourCall, notebook, in: .leftBehind(kernel(200))),
    Case(
      "what runs one in another language", .yourCall, notebook,
      in: .leftBehind(
        .make(
          200, path: "/opt/bin/R",
          arguments: ["R", "-e", "IRkernel::main()", "--args", "/work/kernel-1.json"],
          cwd: Scene.storefront, markers: ["ID": "gone"]))),
    Case(
      "Jupyter with a notebook in it", .yourCall, notebook, of: 60,
      in: .leftBehind(jupyter(60), kernel(200, parent: 60))),
    Case(
      "the notebook in there", .yourCall, notebook,
      in: .leftBehind(jupyter(60), kernel(200, parent: 60))),
    Case(
      "a Session nobody touched for a day that runs one", .yourCall,
      "No activity for 1d 6h, but it remembers the results of a notebook, and nobody can tell "
        + "whether somebody still needs them.", of: 100,
      in: .session(.idle, active: 30, kernel(200, marker: "a"))),

    // What it shows is saved in files.
    Case(
      "Jupyter that runs no notebook", .canGo, "Its Session ended 5h 2m ago.", of: 60,
      in: .leftBehind(jupyter(60))),
  ]
}
