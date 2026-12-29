import AAMCore
import AAMPlatform
import Foundation
import Testing

struct GitProjectResolverTests {
  let scratch: TemporaryDirectory
  let resolver = GitProjectResolver()

  init() throws {
    scratch = try TemporaryDirectory()
  }

  @Test func `a directory inside a repository belongs to the repository root`() throws {
    let root = try scratch.directory("alpha")
    try scratch.directory("alpha/.git")
    let nested = try scratch.directory("alpha/packages/web/src")

    #expect(resolver.project(for: nested.path) == Project(root: root.path))
  }

  @Test func `the repository root is its own Project`() throws {
    let root = try scratch.directory("alpha")
    try scratch.directory("alpha/.git")

    #expect(resolver.project(for: root.path) == Project(root: root.path))
  }

  @Test func `a worktree belongs to its main repository's Project`() throws {
    let main = try scratch.directory("alpha")
    try scratch.directory("alpha/.git/worktrees/feature")
    let worktree = try scratch.directory("worktrees/feature")
    try scratch.file(
      "worktrees/feature/.git", "gitdir: \(main.path)/.git/worktrees/feature\n")
    let nested = try scratch.directory("worktrees/feature/src")

    #expect(resolver.project(for: worktree.path) == Project(root: main.path))
    #expect(resolver.project(for: nested.path) == Project(root: main.path))
  }

  @Test func `a directory outside any repository is its own Project`() throws {
    let plain = try scratch.directory("notes/today")

    #expect(resolver.project(for: plain.path) == Project(root: plain.path))
  }

  @Test func `a git file that is not a worktree pointer keeps its directory as the root`() throws {
    let module = try scratch.directory("alpha/vendor/lib")
    try scratch.file("alpha/vendor/lib/.git", "gitdir: ../../.git/modules/lib\n")

    #expect(resolver.project(for: module.path) == Project(root: module.path))
  }

  // MARK: Looking again and again

  /// Every Session of a worktree asks at every look, and to read the file takes the longest.
  @Test func `what a worktree points to is read once`() throws {
    let worktree = try worktree("feature", of: "alpha")
    let project = resolver.project(for: worktree.path)

    // Nobody can read it any more, and still it is the same.
    try FileManager.default.setAttributes(
      [.posixPermissions: 0], ofItemAtPath: worktree.path + "/.git")

    #expect(project.root == scratch.url.path + "/alpha")
    #expect(resolver.project(for: worktree.path) == project)
    #expect(GitProjectResolver().project(for: worktree.path).root == worktree.path)
  }

  @Test func `a worktree goes where it points to by now`() throws {
    let worktree = try worktree("feature", of: "alpha")
    #expect(resolver.project(for: worktree.path).root == scratch.url.path + "/alpha")

    // Its main repository was moved. The new pointer is as long as the old one.
    try self.worktree("feature", of: "gamma")
    #expect(resolver.project(for: worktree.path).root == scratch.url.path + "/gamma")

    try FileManager.default.removeItem(atPath: worktree.path + "/.git")
    #expect(resolver.project(for: worktree.path).root == worktree.path)

    try self.worktree("feature", of: "alpha")
    #expect(resolver.project(for: worktree.path).root == scratch.url.path + "/alpha")

    // It has become a repository of its own.
    try FileManager.default.removeItem(atPath: worktree.path + "/.git")
    try scratch.directory("worktrees/feature/.git")
    #expect(resolver.project(for: worktree.path).root == worktree.path)
  }

  @discardableResult
  private func worktree(_ name: String, of main: String) throws -> URL {
    let main = try scratch.directory("\(main)/.git/worktrees/\(name)")
    try scratch.file("worktrees/\(name)/.git", "gitdir: \(main.path)\n")
    return scratch.url.appendingPathComponent("worktrees/\(name)")
  }
}
