defmodule Doodlex.ReviewTest do
  use ExUnit.Case, async: true

  @moduletag :tmp_dir
  @skill ".agents/skills/doodlex-review"

  # Exercise real Git hooks and a local bare remote. Keep the tests offline.
  setup %{tmp_dir: dir} do
    File.cp!("review", Path.join(dir, "review"))
    File.mkdir_p!(Path.join(dir, @skill))
    File.cp_r!(@skill, Path.join(dir, @skill))

    File.write!(Path.join(dir, "codex"), ~S"""
    #!/usr/bin/env python3
    import json, sys
    from pathlib import Path
    args = sys.argv
    assert args[1] == "exec" and "--ephemeral" in args
    assert args[args.index("--sandbox") + 1] == "read-only"
    assert "doodlex-review" in sys.stdin.read()
    assert not Path("source/.local-ops").exists()
    assert not Path("source/.git").exists()
    patch = Path("changes.patch").read_text()
    value = Path("source/status").read_text().strip()
    assert "+" + value in patch
    report = Path(args[args.index("--output-last-message") + 1])
    if value == "offline":
        sys.exit(7)
    if value == "broken":
        report.write_text("bad response")
        sys.exit(0)
    findings = []
    if value.startswith("P"):
        findings.append(dict(priority=value, path="status", line=1,
                             impact="A specific regression", fix="Restore the check"))
    report.write_text(json.dumps(dict(complete=value != "incomplete",
                                      summary="Reviewed " + value, findings=findings)))
    """)

    File.chmod!(Path.join(dir, "codex"), 0o755)
    git!(dir, ~w(init -q -b master --template=))
    git!(dir, ~w(init -q --bare -b master --template= remote.git))
    git!(dir, ~w(config user.email test@example.test))
    git!(dir, ~w(config user.name Tester))
    git!(dir, ~w(remote add origin ./remote.git))
    commit(dir, "initial")
    git!(dir, ~w(push -qu origin master))
    assert {_, 0} = install(dir)
    :ok
  end

  @tag priority: :p0
  test "rejects the exact outgoing commit and accepts the corrected range", %{tmp_dir: dir} do
    base = remote_tip(dir)
    commit(dir, "P1")
    commit(dir, "fixed")
    File.write!(Path.join(dir, "status"), "P0")
    File.mkdir!(Path.join(dir, ".local-ops"))

    assert {message, 1} = push(dir, "HEAD~1:refs/heads/master")
    assert message =~ "REJECTED"
    assert message =~ "[P1] status:1"
    assert message =~ "Restore the check"
    assert remote_tip(dir) == base

    assert {message, 0} = push(dir, "master")
    assert message =~ "Reviewed fixed"
    assert remote_tip(dir) == git!(dir, ~w(rev-parse HEAD))
  end

  @tag priority: :p1
  test "an advisory permits a new branch push", %{tmp_dir: dir} do
    commit(dir, "P2")
    assert {message, 0} = push(dir, "HEAD:refs/heads/topic")
    assert message =~ "[P2] status:1"
    assert message =~ "APPROVED"
  end

  @tag priority: :p0
  test "one blocker stops a multi-branch push", %{tmp_dir: dir} do
    base = remote_tip(dir)
    commit(dir, "P3")
    commit(dir, "P0")
    assert {message, 1} = run(dir, "git", ~w(push origin HEAD~1:refs/heads/topic master))
    assert message =~ "REJECTED"
    assert remote_tip(dir) == base
    assert git!(dir, ~w(--git-dir=remote.git branch --list topic)) == ""
  end

  @tag priority: :p1
  test "review failures and invalid output never grant approval", %{tmp_dir: dir} do
    base = remote_tip(dir)

    for result <- ["offline", "broken", "incomplete", "P9"] do
      commit(dir, result)
      assert {message, 1} = push(dir, "master")
      assert message =~ "No approval"
      assert remote_tip(dir) == base
    end
  end

  @tag priority: :p0
  test "a tracked database stops the push before invoking the reviewer", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "doodlex.db"), "fixture")
    git!(dir, ~w(add -f doodlex.db))
    commit(dir, "P4")
    assert {message, 1} = push(dir, "master")
    assert message =~ "Private files"
  end

  @tag priority: :p0
  test "deleting a secret does not remove it from outgoing history", %{tmp_dir: dir} do
    base = remote_tip(dir)
    File.write!(Path.join(dir, ".secret"), "fixture")
    git!(dir, ~w(add -f .secret))
    commit(dir, "accidental")
    git!(dir, ~w(rm .secret))
    commit(dir, "corrected")
    assert {message, 1} = push(dir, "master")
    assert message =~ "Private files"
    assert remote_tip(dir) == base
  end

  @tag priority: :p0
  test "a rewrite cannot send private lines from the previous tip", %{tmp_dir: dir} do
    clean = remote_tip(dir)
    File.write!(Path.join(dir, ".secret"), "fixture")
    git!(dir, ~w(add -f .secret))
    commit(dir, "accidental")
    old = git!(dir, ~w(rev-parse HEAD))

    # Simulate Git's input for a rewind without force-pushing anything.
    File.write!(Path.join(dir, "update"), "HEAD #{clean} refs/heads/master #{old}\n")
    assert {message, 1} = run(dir, "sh", ["-c", ".git/hooks/pre-push < update"])
    assert message =~ "Private files"
  end

  @tag priority: :p0
  test "SQLite rollback journals stay out of the review", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "doodlex.db-journal"), "fixture")
    git!(dir, ~w(add -f doodlex.db-journal))
    commit(dir, "journal")
    assert {message, 1} = push(dir, "master")
    assert message =~ "Private files"
  end

  @tag priority: :p1
  test "the installed reviewer works when the branch lacks the review files", %{tmp_dir: dir} do
    File.rename!(Path.join(dir, "review"), Path.join(dir, "old-review"))
    File.rename!(Path.join(dir, @skill), Path.join(dir, "old-skill"))
    commit(dir, "P1")
    assert {message, 1} = push(dir, "master")
    assert message =~ "REJECTED"
  end

  @tag priority: :p2
  test "install is repeatable and preserves other hooks", %{tmp_dir: dir} do
    assert {_, 0} = install(dir)
    path = Path.join(dir, ".git/hooks/pre-push")
    File.write!(path, "other hook")
    assert {message, 1} = install(dir)
    assert message =~ "preserved"
    assert File.read!(path) == "other hook"
  end

  defp install(dir), do: run(dir, Path.join(dir, "review"), ["--install"])
  defp push(dir, ref), do: run(dir, "git", ["push", "origin", ref])
  defp remote_tip(dir), do: git!(dir, ~w(--git-dir=remote.git rev-parse master))

  defp commit(dir, value) do
    File.write!(Path.join(dir, "status"), value <> "\n")
    git!(dir, ~w(add status))
    git!(dir, ["commit", "-qm", value])
  end

  defp git!(dir, args) do
    {output, 0} = run(dir, "git", args)
    String.trim(output)
  end

  defp run(dir, command, args) do
    System.cmd(command, args,
      cd: dir,
      env: [
        {"PATH", dir <> ":" <> System.fetch_env!("PATH")},
        {"GIT_CONFIG_GLOBAL", "/dev/null"},
        {"GIT_CONFIG_NOSYSTEM", "1"}
      ],
      stderr_to_stdout: true
    )
  end
end
